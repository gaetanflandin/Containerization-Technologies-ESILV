from flask import jsonify

from app import create_app as healthy_app


def create_app():
    app = healthy_app()

    def unavailable():
        return jsonify(error="Deliberate readiness failure for Phase 5B"), 503

    app.view_functions["ready"] = unavailable
    return app
