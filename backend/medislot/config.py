"""Runtime configuration. Every value can be overridden with a MEDISLOT_* variable or backend/.env."""
from functools import lru_cache
from pathlib import Path

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEV_SECRET = "development-only-secret-change-me-please"
DEV_DATA_KEY = "ZGV2ZWxvcG1lbnQtb25seS1kYXRhLWtleS0wMDAwMDA="


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="MEDISLOT_", env_file=BACKEND_DIR / ".env", extra="ignore")

    environment: str = "development"
    database_url: str = "postgresql+psycopg://postgres:postgres@127.0.0.1:5432/medislot"
    secret_key: str = DEV_SECRET
    data_key: str = DEV_DATA_KEY  # Fernet key used to encrypt clinical free text at rest
    access_token_minutes: int = 20
    refresh_token_days: int = 14
    cors_origins: str = "http://localhost:5405,http://127.0.0.1:5405,http://localhost:5406,http://127.0.0.1:5406"

    timezone: str = "Africa/Tunis"
    emergency_number: str = "190"

    worker_enabled: bool = True
    worker_interval_seconds: int = 20

    firebase_credentials: str = ""  # path to a service-account JSON; empty keeps push delivery off
    llm_provider: str = "off"  # "off" or "anthropic"
    llm_model: str = "claude-opus-5-6"

    model_dir: Path = BACKEND_DIR / "artifacts"
    mlflow_tracking_uri: str = f"sqlite:///{(BACKEND_DIR / 'mlflow.db').as_posix()}"

    @property
    def is_production(self) -> bool:
        return self.environment.lower() == "production"

    @property
    def origins(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @model_validator(mode="after")
    def refuse_development_secrets(self):
        if self.is_production and (self.secret_key == DEV_SECRET or self.data_key == DEV_DATA_KEY):
            raise ValueError("Set MEDISLOT_SECRET_KEY and MEDISLOT_DATA_KEY before running in production")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
