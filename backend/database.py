import os
from sqlalchemy import create_engine
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker

DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://user:password@localhost/text_extractor")

# Graceful DB initialization: try PostgreSQL, fallback to SQLite if PostgreSQL is unreachable
try:
    if DATABASE_URL.startswith("sqlite"):
        engine = create_engine(DATABASE_URL, connect_args={"check_same_thread": False})
    else:
        # Test connection with short timeout
        engine = create_engine(DATABASE_URL, connect_args={"connect_timeout": 3})
        with engine.connect() as conn:
            pass
except Exception:
    # Fallback to local SQLite database for effortless local development & testing
    SQLITE_URL = "sqlite:///./pesaflow.db"
    print(f"Warning: Could not connect to PostgreSQL at '{DATABASE_URL}'. Falling back to local SQLite ({SQLITE_URL}).")
    engine = create_engine(SQLITE_URL, connect_args={"check_same_thread": False})

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
