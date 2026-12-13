"""CLI helper: python -m app.init_db"""
from app.db import init_db

if __name__ == "__main__":
    result = init_db(seed_if_empty=True)
    print("Database initialization result:", result)
