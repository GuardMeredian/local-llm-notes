"""Password hashing + JWT helpers (access token, Centrifugo tokens)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any

import bcrypt
import jwt

from .config import settings

# ---------------------------------------------------------------- passwords
def hash_password(raw: str) -> str:
    return bcrypt.hashpw(raw.encode(), bcrypt.gensalt(rounds=12)).decode()


def verify_password(raw: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(raw.encode(), hashed.encode())
    except ValueError:
        return False


# ------------------------------------------------------------------- tokens
def _jwt(payload: dict[str, Any], ttl: timedelta) -> str:
    now = datetime.now(timezone.utc)
    body = {**payload, "iat": int(now.timestamp()), "exp": int((now + ttl).timestamp())}
    return jwt.encode(body, settings.secret_key, algorithm="HS256")


def create_access_token(user_id: int, role: str) -> str:
    """Token for the REST API (Authorization: Bearer ...)."""
    return _jwt({"sub": str(user_id), "role": role}, timedelta(hours=settings.access_token_ttl_hours))


def create_centrifugo_token(user_id: int, role: str, info: dict[str, Any] | None = None) -> str:
    """Connection JWT for Centrifugo. ``sub`` becomes the canonical user id.

    ``info`` ends up in ``ClientInfo.Info`` — it travels inside presence and
    join/leave events, so the UI does not need an extra lookup per user.
    """
    ttl = timedelta(hours=settings.access_token_ttl_hours)
    payload: dict[str, Any] = {"sub": str(user_id), "role": role}
    if info:
        payload["info"] = info
    return _jwt(payload, ttl)


def create_subscribe_token(user_id: int, channel: str) -> str:
    """Subscription JWT pinned to a single channel (issued after a membership check)."""
    return _jwt(
        {"sub": str(user_id), "channel": channel},
        timedelta(minutes=settings.subscribe_token_ttl_minutes),
    )


def decode_token(token: str) -> dict[str, Any]:
    return jwt.decode(token, settings.secret_key, algorithms=["HS256"])
