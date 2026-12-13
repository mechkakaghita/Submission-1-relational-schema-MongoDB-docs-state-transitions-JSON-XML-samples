import os
from pathlib import Path
import psycopg
from psycopg.rows import dict_row

BASE_DIR = Path(__file__).resolve().parent.parent


def get_connection():
    """Return a new PostgreSQL connection using environment variables or defaults."""
    return psycopg.connect(
        host=os.getenv("PGHOST", "localhost"),
        port=int(os.getenv("PGPORT", "5432")),
        dbname=os.getenv("PGDATABASE", "maintenance_db"),
        user=os.getenv("PGUSER", "postgres"),
        password=os.getenv("PGPASSWORD", "2016"),
        row_factory=dict_row,
    )


def init_db(seed_if_empty: bool = True) -> dict:
    """Initialize PostgreSQL schema and optionally seed sample data if sites is empty."""
    schema_sql = (BASE_DIR / "sql" / "01_schema.sql").read_text(encoding="utf-8")
    seed_sql = (BASE_DIR / "sql" / "02_seed_sample_data.sql").read_text(encoding="utf-8")

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT to_regclass('public.sites') AS tbl;"
            )
            exists = cur.fetchone()["tbl"] is not None
            if not exists:
                cur.execute(schema_sql)

            seeded = False
            if seed_if_empty:
                cur.execute("SELECT COUNT(*) AS cnt FROM sites;")
                if cur.fetchone()["cnt"] == 0:
                    cur.execute(seed_sql)
                    seeded = True
        conn.commit()
    return {"schema_created": not exists, "seeded": seeded}
