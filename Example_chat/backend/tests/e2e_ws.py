"""End-to-end smoke test: REST auth -> Centrifugo connect/subscribe -> publish -> receive.

Centrifugo v6 JSON protocol uses the protobuf-JSON shape:
    --> {"id":1,"connect":{"token":"..."}}
    --> {"id":2,"subscribe":{"channel":"chat:1","token":"..."}}
    <-- {"push":{"channel":"chat:1","pub":{"data":{...}}}}

Run with the backend on :8642 and Centrifugo on :3000:
    .venv/bin/python tests/e2e_ws.py
"""
from __future__ import annotations

import asyncio
import json
import os
import sys
import time

import httpx
import websockets

API = os.environ.get("API", "http://127.0.0.1:8642")
WS = os.environ.get("WS", "ws://127.0.0.1:3000/connection/websocket")

failures: list[str] = []
frames: list[dict] = []


def check(name: str, ok: bool, extra: str = "") -> None:
    print(f"{'PASS' if ok else 'FAIL'}  {name} {('— ' + extra) if extra else ''}")
    if not ok:
        failures.append(name)


async def login(client: httpx.AsyncClient, username: str, password: str) -> dict:
    r = await client.post(f"{API}/api/auth/login", json={"username": username, "password": password})
    r.raise_for_status()
    return r.json()


socket_closed = False


async def pump(ws) -> None:
    """Centrifugo may pack several JSON objects into one websocket message,
    separated by newlines — parse them line by line."""
    global socket_closed
    try:
        async for raw in ws:
            if isinstance(raw, bytes):
                raw = raw.decode()
            for line in raw.splitlines():
                line = line.strip()
                if line:
                    frames.append(json.loads(line))
    except Exception:  # noqa: BLE001
        socket_closed = True


def pushes(channel: str | None = None, kind: str | None = None) -> list[dict]:
    out = []
    for f in frames:
        p = f.get("push")
        if not p:
            continue
        if channel and p.get("channel") != channel:
            continue
        data = (p.get("pub") or {}).get("data")
        if kind and (not isinstance(data, dict) or data.get("kind") != kind):
            continue
        out.append(p)
    return out


async def main() -> int:
    async with httpx.AsyncClient(timeout=20) as client:
        health = await client.get(f"{API}/api/health")
        check("backend health", health.status_code == 200, health.text[:70])

        ivan = await login(client, "ivan", "ivan123")
        maria = await login(client, "maria", "maria123")
        check("login ivan/maria", bool(ivan.get("access_token")) and bool(maria.get("access_token")))

        h = {"Authorization": f"Bearer {ivan['access_token']}"}
        chats = (await client.get(f"{API}/api/chats", headers=h)).json()
        general = next((c for c in chats if c["kind"] == "general"), None)
        check("chat list contains general", general is not None, f"chats={len(chats)}")
        check("general has last message", bool(general and general["last_message"]))
        check("general has unread", bool(general and general["unread"] > 0), f"unread={general and general['unread']}")
        check("general has members", bool(general and general["member_count"] >= 5))

        cfg = (await client.get(f"{API}/api/realtime/config", headers=h)).json()
        check("realtime config", {"token", "url", "presence_channel"} <= set(cfg))

        subs = (
            await client.post(
                f"{API}/api/realtime/subscribe", headers=h, json={"chat_ids": [general["id"], 999999]}
            )
        ).json()
        check("subscribe token issued", len(subs["items"]) == 1)
        check("unknown chat denied", subs.get("denied") == [999999])
        check("anonymous rejected", (await client.get(f"{API}/api/chats")).status_code == 401)

        channel = subs["items"][0]["channel"]

        # ------------------------------------------------------------ socket
        async with websockets.connect(WS, max_size=None) as ws:
            reader = asyncio.create_task(pump(ws))
            await ws.send(json.dumps({"id": 1, "connect": {"token": cfg["token"], "name": "e2e"}}))
            await asyncio.sleep(0.6)
            connect_res = next((f["connect"] for f in frames if "connect" in f and "client" in f.get("connect", {})), {})
            check("connect ok", bool(connect_res), f"v{connect_res.get('version', '?')}")
            check(
                "auto personal channel subscribed",
                cfg["personal_channel"] in (connect_res.get("subs") or {}),
                str(list((connect_res.get("subs") or {}).keys())),
            )

            await ws.send(json.dumps({"id": 2, "subscribe": {"channel": channel, "token": subs["items"][0]["token"]}}))
            await asyncio.sleep(0.5)
            check("subscribe chat channel", any(f.get("id") == 2 and "subscribe" in f for f in frames))

            # a channel we are not a member of, with no token at all
            await ws.send(json.dumps({"id": 3, "subscribe": {"channel": "pm:999999"}}))
            await asyncio.sleep(0.4)
            check(
                "subscribe without token refused",
                any(f.get("id") == 3 and "error" in f for f in frames),
                next((f["error"]["message"] for f in frames if f.get("id") == 3 and "error" in f), ""),
            )

            # presence on the shared online channel
            await ws.send(json.dumps({"id": 4, "subscribe": {"channel": cfg["presence_channel"], "token": cfg["presence_token"]}}))
            await asyncio.sleep(0.4)

            # ------------------------------------------------------------ write path
            body = f"e2e проверка {int(time.time())}"
            mh = {"Authorization": f"Bearer {maria['access_token']}"}
            sent = (await client.post(f"{API}/api/chats/{general['id']}/messages", headers=mh, json={"body": body}))
            check("post message", sent.status_code == 201, str(sent.status_code))
            sent = sent.json()

            check("typing endpoint", (await client.post(f"{API}/api/chats/{general['id']}/typing", headers=mh)).status_code == 200)
            check("read endpoint", (await client.post(f"{API}/api/chats/{general['id']}/read", headers=h)).status_code == 200)
            await asyncio.sleep(0.8)

            check("message published to channel", bool(pushes(channel, "message")))
            check("typing published to channel", bool(pushes(channel, "typing")))

            page = (await client.get(f"{API}/api/chats/{general['id']}/messages?limit=5", headers=h)).json()
            check("messages page", len(page["items"]) == 5 and page["has_more"] is True)
            search = (await client.get(f"{API}/api/chats/{general['id']}/messages?q=e2e", headers=h)).json()
            check("messages search", len(search["items"]) >= 1)

            edit = await client.patch(f"{API}/api/messages/{sent['id']}", headers=mh, json={"body": "исправили ✍️"})
            check("edit own message", edit.status_code == 200)
            check("edit foreign denied", (await client.patch(f"{API}/api/messages/{sent['id']}", headers=h, json={"body": "хак"})).status_code == 403)
            check("delete own", (await client.delete(f"{API}/api/messages/{sent['id']}", headers=mh)).status_code == 200)
            await asyncio.sleep(0.5)
            check("update event", bool(pushes(channel, "message_updated")))
            check("delete event", bool(pushes(channel, "message_deleted")))

            # ------------------------------------------------------------ dialogs
            peers = (await client.get(f"{API}/api/users", headers=h)).json()
            petr = next(p for p in peers if p["username"] == "petr")
            dm = (await client.post(f"{API}/api/users/{petr['id']}/dialog", headers=h)).json()
            check("open dm", dm["kind"] == "dm" and dm["channel"].startswith("pm:"))
            dm2 = (await client.post(f"{API}/api/users/{petr['id']}/dialog", headers=h)).json()
            check("dm is idempotent", dm2["id"] == dm["id"])
            check("send in dm", (await client.post(f"{API}/api/chats/{dm['id']}/messages", headers=h, json={"body": "приватно 🤫"})).status_code == 201)
            check("leave dm", (await client.delete(f"{API}/api/chats/{dm['id']}", headers=h)).status_code == 200)

            # ------------------------------------------------------------ groups
            grp = await client.post(
                f"{API}/api/chats", headers=h,
                json={"name": "E2E группа", "topic": "тест", "member_ids": [petr["id"], 3]},
            )
            check("create group", grp.status_code == 201 and grp.json()["member_count"] == 3, grp.text[:90])
            grp_id = grp.json()["id"]
            check("non-member blocked", (await client.get(
                f"{API}/api/chats/{grp_id}/messages",
                headers={"Authorization": f"Bearer {(await login(client, 'elena', 'elena123'))['access_token']}"},
            )).status_code == 403)
            before = grp.json()["member_count"]
            after = (await client.post(f"{API}/api/chats/{grp_id}/members", headers=h, json={"user_ids": [5]})).json()["member_count"]
            check("add members", after == before + 1, f"{before} -> {after}")
            check("mute toggle", (await client.put(f"{API}/api/chats/{grp_id}/mute?muted=true", headers=h)).json()["muted"] is True)

            # ------------------------------------------------------------ admin
            adm = await login(client, "admin", "admin123")
            ah = {"Authorization": f"Bearer {adm['access_token']}"}
            stats = (await client.get(f"{API}/api/admin/stats", headers=ah)).json()
            check("admin stats", stats["users_total"] >= 5 and stats["messages_total"] > 20, json.dumps(stats)[:150])
            check("admin guard", (await client.get(f"{API}/api/admin/stats", headers=h)).status_code == 403)
            check("admin users list", len((await client.get(f"{API}/api/admin/users", headers=ah)).json()) >= 5)
            check("admin chats list", len((await client.get(f"{API}/api/admin/chats", headers=ah)).json()) >= 4)
            check("admin search messages", len((await client.get(f"{API}/api/admin/messages?q=e2e", headers=ah)).json()) >= 1)
            bc = await client.post(f"{API}/api/admin/broadcast", headers=ah, json={"body": "Объявление"})
            check("broadcast", bc.status_code == 201 and bc.json()["body"].startswith("📣"))
            check("moderate foreign msg", (await client.delete(f"{API}/api/messages/{sent['id']}", headers=ah)).status_code == 200)
            check("block user", (await client.patch(f"{API}/api/admin/users/{petr['id']}", headers=ah, json={"is_active": False})).json()["is_active"] is False)
            check("blocked login refused", (await client.post(f"{API}/api/auth/login", json={"username": "petr", "password": "petr123"})).status_code == 403)
            await client.patch(f"{API}/api/admin/users/{petr['id']}", headers=ah, json={"is_active": True})
            check("unblock restores", (await client.post(f"{API}/api/auth/login", json={"username": "petr", "password": "petr123"})).status_code == 200)
            check("cannot demote self", (await client.patch(f"{API}/api/admin/users/1", headers=ah, json={"is_active": False})).status_code == 400)
            check("general not deletable", (await client.delete(f"{API}/api/admin/chats/{general['id']}", headers=ah)).status_code == 400)
            check("delete group chat", (await client.delete(f"{API}/api/admin/chats/{grp_id}", headers=ah)).status_code == 200)

            # ------------------------------------------------------------ profile
            prof = await client.patch(f"{API}/api/auth/me", headers=h, json={"status_text": "онлайн 🚀", "avatar_emoji": "🦊"})
            check("update profile", prof.status_code == 200 and prof.json()["avatar_emoji"] == "🦊")

            # ------------------------------------------------------------ registration
            uniq = f"tester{int(time.time()) % 100000}"
            reg = await client.post(f"{API}/api/auth/register", json={
                "username": uniq, "display_name": "Тест Тестов", "password": "secret123", "avatar_emoji": "🧪"})
            check("register", reg.status_code == 201, str(reg.status_code))
            check("duplicate login rejected", (await client.post(f"{API}/api/auth/register", json={
                "username": uniq, "display_name": "X Y", "password": "secret123"})).status_code == 409)
            check("weak password rejected", (await client.post(f"{API}/api/auth/register", json={
                "username": uniq + "x", "display_name": "X Y", "password": "123"})).status_code == 422)
            rh = {"Authorization": f"Bearer {reg.json()['access_token']}"}
            new_chats = (await client.get(f"{API}/api/chats", headers=rh)).json()
            check("new user sees general", any(c["kind"] == "general" for c in new_chats))
            check("leave general refused", (await client.delete(f"{API}/api/chats/{general['id']}", headers=rh)).status_code == 400)

            # NB: this one kills the connection (Centrifugo answers with a
            # 3500 "invalid token" disconnect), so it goes last.
            killed = False
            try:
                await ws.send(json.dumps({"id": 5, "subscribe": {"channel": "pm:1", "token": subs["items"][0]["token"]}}))
                await asyncio.sleep(0.6)
                killed = any(f.get("id") == 5 and "error" in f for f in frames) or socket_closed
            except Exception:  # noqa: BLE001
                killed = True
            check("subscribe token pinned to its channel", killed)

            await asyncio.sleep(0.3)
            reader.cancel()

    print(f"\n--- {len(frames)} socket frames captured ---")
    print("=== FAILED:", failures or "none", "===")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
