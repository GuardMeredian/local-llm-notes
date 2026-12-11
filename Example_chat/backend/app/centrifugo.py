"""Channel naming + Centrifugo HTTP API client.

Channel layout
--------------
``chat:<id>``     public / group chats  (namespace ``chat``)
``pm:<id>``       direct messages       (namespace ``pm``)
``stat:presence`` online-users feed     (namespace ``stat``)
``#<user_id>``    personal channel, Centrifugo built-in
"""
from __future__ import annotations

import json
import logging
from typing import Any

import httpx

from .config import settings

log = logging.getLogger("chat.centrifugo")

_client: httpx.AsyncClient | None = None


def http() -> httpx.AsyncClient:
    global _client
    if _client is None or _client.is_closed:
        # NOTE: no base_url here — an empty relative path would resolve to "/"
        # and Centrifugo would answer "404 page not found".
        _client = httpx.AsyncClient(
            headers={"X-API-Key": settings.centrifugo_api_key},
            timeout=5.0,
        )
    return _client


API_URL = settings.centrifugo_api_url


async def close_client() -> None:
    global _client
    if _client is not None and not _client.is_closed:
        await _client.aclose()
    _client = None


# ------------------------------------------------------------------ naming
def chat_channel(chat_id: int, kind: str) -> str:
    return f"pm:{chat_id}" if kind == "dm" else f"chat:{chat_id}"


PRESENCE_CHANNEL = "stat:presence"


def personal_channel(user_id: int) -> str:
    return f"#{user_id}"


# ------------------------------------------------------------------ publish
async def publish(channel: str, data: dict[str, Any]) -> bool:
    """Fire-and-forget publication. Failures are logged, never raised:
    the database stays the source of truth, the socket is only a delivery hint."""
    try:
        resp = await http().post(API_URL, json={"method": "publish", "params": {"channel": channel, "data": data}})
        payload = resp.json()
        if "error" in payload:
            log.warning("publish %s failed: %s", channel, payload["error"])
            return False
        return True
    except Exception as exc:  # noqa: BLE001
        log.warning("publish %s unreachable: %s", channel, exc)
        return False


async def publish_many(channels: list[str], data: dict[str, Any]) -> None:
    """One HTTP round trip for fan-out. Centrifugo expects NDJSON, not a JSON array."""
    if not channels:
        return
    body = "\n".join(
        json.dumps({"method": "publish", "params": {"channel": ch, "data": data}})
        for ch in channels
    )
    try:
        resp = await http().post(
            API_URL, content=body, headers={"Content-Type": "application/x-ndjson"}
        )
        if resp.status_code >= 400:
            log.warning("publish_many http %s: %s", resp.status_code, resp.text[:200])
            return
        for ch, line in zip(channels, [ln for ln in resp.text.splitlines() if ln.strip()]):
            try:
                item = json.loads(line)
            except json.JSONDecodeError:
                continue
            if "error" in item:
                log.warning("publish %s failed: %s", ch, item["error"])
    except Exception as exc:  # noqa: BLE001
        log.warning("publish_many unreachable: %s", exc)


async def method(name: str, params: dict[str, Any]) -> dict[str, Any]:
    """Low level call, used by the admin dashboard (presence, info, ...)."""
    try:
        resp = await http().post(API_URL, json={"method": name, "params": params})
        return resp.json()
    except Exception as exc:  # noqa: BLE001
        log.warning("centrifugo %s failed: %s", name, exc)
        return {"error": {"code": -1, "message": str(exc)}}
