import json
import os
import unittest
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import psycopg

from raceops.app import create_app


class EquipmentAPITest(unittest.TestCase):
    def setUp(self):
        with patch.dict(os.environ, {"RACEOPS_DATABASE_URL": "dbname=raceops_unit_test"}):
            self.app = create_app()
        self.app.testing = True
        self.client = self.app.test_client()
        self.connect = self.enterContext(patch("raceops.app.psycopg.connect"))
        self.connection = self.connect.return_value.__enter__.return_value
        self.result = self.connection.execute.return_value
        self.row = {
            "id": 1,
            "name": "Casque",
            "category": "Protection",
            "status": "available",
            "created_at": datetime(2026, 12, 3, 10, tzinfo=timezone.utc),
        }

    def test_health_is_independent_of_postgres(self):
        response = self.client.get("/healthz")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {"status": "ok"})
        self.connect.assert_not_called()

    def test_version_without_build_metadata_returns_null_git_sha(self):
        with TemporaryDirectory() as directory:
            metadata = Path(directory) / "build-info.json"
            with patch("raceops.app.BUILD_INFO_PATH", metadata):
                response = create_app().test_client().get("/version")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {"application": "raceops", "version": "0.1.0-dev", "git_sha": None})
        self.connect.assert_not_called()

    def test_version_exposes_only_public_build_fields(self):
        revision = "a" * 40
        with TemporaryDirectory() as directory:
            metadata = Path(directory) / "build-info.json"
            metadata.write_text(json.dumps({
                "version": "0.1.0",
                "git_sha": revision,
                "password": "do-not-return",
            }), encoding="utf-8")
            with patch("raceops.app.BUILD_INFO_PATH", metadata):
                response = create_app().test_client().get("/version")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {"application": "raceops", "version": "0.1.0", "git_sha": revision})
        self.connect.assert_not_called()

    def test_readiness_checks_the_equipment_schema(self):
        response = self.client.get("/readyz")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {"status": "ready"})
        self.assertIn("FROM raceops_equipment", self.connection.execute.call_args.args[0])

    def test_missing_database_configuration(self):
        self.app.config["DATABASE_URL"] = None
        self.assertEqual(self.client.get("/readyz").status_code, 503)
        self.connect.assert_not_called()

    def test_database_errors_return_json_without_connection_details(self):
        self.connect.side_effect = psycopg.OperationalError("private connection details")
        for path in ("/readyz", "/api/equipment"):
            with self.subTest(path=path), self.assertLogs(self.app.logger, level="WARNING"):
                response = self.client.get(path)
                self.assertEqual(response.status_code, 503)
                self.assertNotIn("private", response.json["message"])

    def test_list_equipment(self):
        self.result.fetchall.return_value = [self.row]
        response = self.client.get("/api/equipment")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["equipment"][0]["id"], 1)
        self.assertEqual(response.json["equipment"][0]["created_at"], "2026-12-03T10:00:00+00:00")

    def test_get_equipment(self):
        self.result.fetchone.return_value = self.row
        response = self.client.get("/api/equipment/1")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["name"], "Casque")
        self.assertEqual(self.connection.execute.call_args.args[1], (1,))

    def test_create_equipment_uses_bound_parameters(self):
        name = "Casque d'Olivier"
        self.result.fetchone.return_value = {**self.row, "name": name}
        response = self.client.post(
            "/api/equipment", json={"name": f" {name} ", "category": "Protection", "status": "available"}
        )
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.headers["Location"], "/api/equipment/1")
        self.assertEqual(response.json["name"], name)
        query, parameters = self.connection.execute.call_args.args
        self.assertNotIn(name, query)
        self.assertEqual(parameters, (name, "Protection", "available"))

    def test_patch_equipment_preserves_omitted_fields(self):
        self.result.fetchone.return_value = {**self.row, "status": "maintenance"}
        response = self.client.patch("/api/equipment/1", json={"status": "maintenance"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["status"], "maintenance")
        self.assertEqual(self.connection.execute.call_args.args[1], (None, None, "maintenance", 1))

    def test_delete_equipment(self):
        self.result.rowcount = 1
        response = self.client.delete("/api/equipment/1")
        self.assertEqual(response.status_code, 204)
        self.assertEqual(response.data, b"")
        self.assertEqual(self.connection.execute.call_args.args[1], (1,))

    def test_missing_equipment(self):
        self.result.fetchone.return_value = None
        self.result.rowcount = 0
        responses = (
            self.client.get("/api/equipment/1"),
            self.client.patch("/api/equipment/1", json={"status": "in_use"}),
            self.client.delete("/api/equipment/1"),
        )
        for response in responses:
            self.assertEqual(response.status_code, 404)
            self.assertTrue(response.is_json)

    def test_invalid_payloads_are_rejected_before_connecting(self):
        cases = (
            ("POST", "/api/equipment", {"name": "Casque"}),
            ("POST", "/api/equipment", ["Casque"]),
            ("PATCH", "/api/equipment/1", {}),
            ("PATCH", "/api/equipment/1", {"id": 2}),
            ("PATCH", "/api/equipment/1", {"created_at": "yesterday"}),
            ("PATCH", "/api/equipment/1", {"name": " "}),
            ("PATCH", "/api/equipment/1", {"name": "a" * 121}),
            ("PATCH", "/api/equipment/1", {"name": "a\x00"}),
            ("PATCH", "/api/equipment/1", {"category": 123}),
            ("PATCH", "/api/equipment/1", {"status": "broken"}),
            ("PATCH", "/api/equipment/1", {"status": None}),
        )
        for method, path, payload in cases:
            with self.subTest(method=method, payload=payload):
                response = self.client.open(path, method=method, json=payload)
                self.assertEqual(response.status_code, 400)
                self.assertTrue(response.is_json)
        self.connect.assert_not_called()

    def test_invalid_request_format_and_routing(self):
        cases = (
            (400, self.client.post("/api/equipment", data="{", content_type="application/json")),
            (415, self.client.post("/api/equipment", data="{}")),
            (413, self.client.post("/api/equipment", data=" " * 16385, content_type="application/json")),
            (404, self.client.get("/api/equipment/0")),
            (404, self.client.get("/api/equipment/9223372036854775808")),
            (405, self.client.put("/api/equipment")),
        )
        for expected, response in cases:
            self.assertEqual(response.status_code, expected)
            self.assertTrue(response.is_json)
        self.assertIn("GET", cases[-1][1].headers["Allow"])
        self.connect.assert_not_called()
