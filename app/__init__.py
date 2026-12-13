import os
from flask import Flask, flash, redirect, render_template, request, url_for
import psycopg

from app.db import BASE_DIR, init_db
from app.importers import import_json_catalog, import_xml_requests
from app.services import (
    create_intervention,
    get_recent_import_logs,
    get_reference_data,
    search_interventions,
)


def create_app() -> Flask:
    app = Flask(__name__, template_folder="templates")
    app.secret_key = os.getenv("FLASK_SECRET_KEY", "dev-secret-key-submission2")

    @app.route("/")
    def index():
        filters = {
            "q": request.args.get("q", ""),
            "status": request.args.get("status", ""),
            "priority": request.args.get("priority", ""),
            "site_id": request.args.get("site_id", ""),
            "intervention_type": request.args.get("intervention_type", ""),
        }
        try:
            ref = get_reference_data()
            interventions = search_interventions(filters)
        except psycopg.Error as exc:
            flash(f"Database error: {exc}. Click 'Initialize DB' if tables are not created yet.", "error")
            ref = {"sites": [], "equipment": [], "technicians": []}
            interventions = []

        return render_template(
            "interventions.html",
            interventions=interventions,
            sites=ref["sites"],
            filters=filters,
        )

    @app.route("/interventions/new", methods=["GET", "POST"])
    def new_intervention():
        ref = get_reference_data()
        if request.method == "POST":
            try:
                created = create_intervention(request.form)
                flash(
                    f"Created intervention {created['intervention_ref']} ({created['status']}).",
                    "success",
                )
                return redirect(url_for("index"))
            except psycopg.Error as exc:
                flash(f"Could not create intervention: {exc}", "error")

        return render_template(
            "create_intervention.html",
            sites=ref["sites"],
            equipment=ref["equipment"],
            technicians=ref["technicians"],
        )

    @app.route("/imports", methods=["GET", "POST"])
    def imports_page():
        last_report = None
        if request.method == "POST":
            action = request.form.get("action")
            if action == "sample_json":
                raw = (BASE_DIR / "data" / "sample_parts_catalog.json").read_bytes()
                last_report = import_json_catalog(raw, "sample_parts_catalog.json")
            elif action == "sample_xml":
                raw = (BASE_DIR / "data" / "sample_maintenance_requests.xml").read_bytes()
                last_report = import_xml_requests(raw, "sample_maintenance_requests.xml")
            elif "file" in request.files and request.files["file"].filename:
                f = request.files["file"]
                raw = f.read()
                if f.filename.lower().endswith(".json"):
                    last_report = import_json_catalog(raw, f.filename)
                elif f.filename.lower().endswith(".xml"):
                    last_report = import_xml_requests(raw, f.filename)
                else:
                    flash("Please upload a .json or .xml file.", "error")
            else:
                flash("No file selected.", "error")

        logs = get_recent_import_logs()
        return render_template("imports.html", last_report=last_report, logs=logs)

    @app.route("/init-db", methods=["POST"])
    def initialize_database():
        try:
            res = init_db(seed_if_empty=True)
            flash(
                f"PostgreSQL initialized (schema_created={res['schema_created']}, seeded={res['seeded']}).",
                "success",
            )
        except psycopg.Error as exc:
            flash(f"Initialization failed: {exc}", "error")
        return redirect(url_for("index"))

    return app


app = create_app()
