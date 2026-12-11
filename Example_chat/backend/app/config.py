"""Application settings.

Everything can be overridden with environment variables (see .env.example).
Defaults are tuned for local development of this demo.
"""
from __future__ import annotations

from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parent.parent          # .../backend
PROJECT_DIR = BASE_DIR.parent                               # .../Example_chat


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(BASE_DIR / ".env", PROJECT_DIR / ".env"),
        extra="ignore",
    )

    app_name: str = "Cefira Chat"
    debug: bool = True

    # --- security -------------------------------------------------------
    secret_key: str = "dev-secret-key-change-me-in-production-9f3a1c"
    access_token_ttl_hours: int = 12
    subscribe_token_ttl_minutes: int = 55

    # --- database -------------------------------------------------------
    data_dir: Path = BASE_DIR / "data"
    database_url: str = ""

    # --- centrifugo -----------------------------------------------------
    centrifugo_api_url: str = "http://127.0.0.1:3000/api"
    centrifugo_ws_url: str = "ws://127.0.0.1:3000/connection/websocket"
    centrifugo_api_key: str = "dev-centrifugo-api-key"

    # --- web ------------------------------------------------------------
    # NB: 5173 is avoided on this machine (another project's Vite uses it).
    cors_origins: list[str] = [
        "http://localhost:5199",
        "http://127.0.0.1:5199",
        "http://localhost:4173",
        "http://127.0.0.1:4173",
    ]

    # --- demo -----------------------------------------------------------
    seed_demo_data: bool = True

    def model_post_init(self, __context: object) -> None:
        if not self.database_url:
            self.data_dir.mkdir(parents=True, exist_ok=True)
            self.database_url = f"sqlite+aiosqlite:///{self.data_dir / 'chat.db'}"


settings = Settings()
