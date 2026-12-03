import json
import os
from datetime import timezone
from pathlib import Path

import psycopg
from flask import Flask, abort, jsonify, request, url_for
from psycopg.rows import dict_row
from werkzeug.exceptions import HTTPException


FIELDS = ("name", "category", "status")
STATUSES = ("available", "in_use", "maintenance")
COLUMNS = "id, name, category, status, created_at"
BUILD_INFO_PATH = Path(__file__).with_name("build-info.json")


def equipment_payload(*, partial):
    payload = request.get_json()
    if not isinstance(payload, dict) or not payload:
        abort(400, description="Expected a non-empty JSON object.")
    if payload.keys() - set(FIELDS):
        abort(400, description="Only name, category and status can be written.")
    if not partial and payload.keys() != set(FIELDS):
        abort(400, description="name, category and status are required.")

    for field in ("name", "category"):
        if field in payload:
            value = payload[field]
            if not isinstance(value, str) or not 1 <= len(value.strip()) <= 120:
                abort(400, description=f"{field} must contain 1 to 120 characters.")
            if "\x00" in value or any(0xD800 <= ord(char) <= 0xDFFF for char in value):
                abort(400, description=f"{field} contains an invalid character.")
            payload[field] = value.strip()
    if "status" in payload and payload["status"] not in STATUSES:
        abort(400, description="status must be available, in_use or maintenance.")
    return payload


def serialize(row):
    return {**row, "created_at": row["created_at"].astimezone(timezone.utc).isoformat()}


def create_app():
    app = Flask(__name__, static_folder=None)
    app.config.update(
        DATABASE_URL=os.environ.get("RACEOPS_DATABASE_URL"),
        MAX_CONTENT_LENGTH=16 * 1024,
    )

    try:
        build_info = json.loads(BUILD_INFO_PATH.read_text(encoding="utf-8"))
    except FileNotFoundError:
        build_info = {"version": "0.1.0-dev", "git_sha": None}

    password_file = os.environ.get("RACEOPS_DATABASE_PASSWORD_FILE")
    database_credentials = {}
    if password_file:
        database_credentials["password"] = Path(password_file).read_text(encoding="utf-8").rstrip("\r\n")

    def connect():
        if not app.config["DATABASE_URL"]:
            abort(503, description="PostgreSQL is not configured.")
        return psycopg.connect(
            app.config["DATABASE_URL"],
            connect_timeout=3,
            row_factory=dict_row,
            **database_credentials,
        )

    @app.cli.command("init-db")
    def init_db():
        schema = Path(__file__).with_name("schema.sql").read_text(encoding="utf-8")
        with connect() as connection:
            connection.execute(schema)

    @app.get("/healthz")
    def health():
        return jsonify(status="ok")

    @app.get("/version")
    def version():
        return jsonify(
            application="raceops",
            version=build_info["version"],
            git_sha=build_info["git_sha"],
        )

    @app.get("/readyz")
    def ready():
        with connect() as connection:
            connection.execute(f"SELECT {COLUMNS} FROM raceops_equipment LIMIT 0")
        return jsonify(status="ready")

    @app.get("/api/equipment")
    def list_equipment():
        with connect() as connection:
            rows = connection.execute(
                f"SELECT {COLUMNS} FROM raceops_equipment ORDER BY id"
            ).fetchall()
        return jsonify(equipment=[serialize(row) for row in rows])

    @app.get("/api/equipment/<int(min=1,max=9223372036854775807):equipment_id>")
    def get_equipment(equipment_id):
        with connect() as connection:
            row = connection.execute(
                f"SELECT {COLUMNS} FROM raceops_equipment WHERE id = %s",
                (equipment_id,),
            ).fetchone()
        if row is None:
            abort(404, description="Equipment not found.")
        return jsonify(serialize(row))

    @app.post("/api/equipment")
    def create_equipment():
        payload = equipment_payload(partial=False)
        with connect() as connection:
            row = connection.execute(
                "INSERT INTO raceops_equipment (name, category, status) "
                f"VALUES (%s, %s, %s) RETURNING {COLUMNS}",
                tuple(payload[field] for field in FIELDS),
            ).fetchone()
        location = url_for("get_equipment", equipment_id=row["id"])
        return jsonify(serialize(row)), 201, {"Location": location}

    @app.patch("/api/equipment/<int(min=1,max=9223372036854775807):equipment_id>")
    def update_equipment(equipment_id):
        payload = equipment_payload(partial=True)
        with connect() as connection:
            row = connection.execute(
                "UPDATE raceops_equipment SET name = COALESCE(%s, name), "
                "category = COALESCE(%s, category), status = COALESCE(%s, status) "
                f"WHERE id = %s RETURNING {COLUMNS}",
                (*(payload.get(field) for field in FIELDS), equipment_id),
            ).fetchone()
        if row is None:
            abort(404, description="Equipment not found.")
        return jsonify(serialize(row))

    @app.delete("/api/equipment/<int(min=1,max=9223372036854775807):equipment_id>")
    def delete_equipment(equipment_id):
        with connect() as connection:
            result = connection.execute(
                "DELETE FROM raceops_equipment WHERE id = %s", (equipment_id,)
            )
        if result.rowcount == 0:
            abort(404, description="Equipment not found.")
        return "", 204

    @app.errorhandler(HTTPException)
    def http_error(error):
        response = error.get_response()
        response.set_data(app.json.dumps({"error": error.name, "message": error.description}))
        response.mimetype = "application/json"
        return response

    @app.errorhandler(psycopg.Error)
    def database_error(error):
        app.logger.warning("PostgreSQL request failed (%s)", type(error).__name__)
        return jsonify(error="Service Unavailable", message="PostgreSQL is unavailable."), 503

    return app
