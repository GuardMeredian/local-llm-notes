"""Realtime bootstrap: Centrifugo connection token + per-channel subscribe tokens.

Security model
--------------
A subscribe token is minted *only* after checking that the requester is an
active member of that chat, so Centrifugo itself enforces channel access.
"""
from __future__ import annotations

from fastapi import APIRouter, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select

from .. import centrifugo, services
from ..config import settings
from ..deps import CurrentUser, Session
from ..models import Chat, ChatMember, User
from ..security import create_centrifugo_token, create_subscribe_token

router = APIRouter(prefix="/api/realtime", tags=["realtime"])


class SubscribeIn(BaseModel):
    chat_ids: list[int] = Field(default_factory=list, max_length=50)


@router.get("/config")
async def realtime_config(user: CurrentUser) -> dict:
    return {
        "url": settings.centrifugo_ws_url,
        "token": create_centrifugo_token(
            user.id,
            user.role,
            info={
                "id": user.id,
                "name": user.display_name,
                "username": user.username,
                "emoji": user.avatar_emoji,
                "color": user.avatar_color,
            },
        ),
        "user_id": user.id,
        "presence_channel": centrifugo.PRESENCE_CHANNEL,
        "presence_token": create_subscribe_token(user.id, centrifugo.PRESENCE_CHANNEL),
        "personal_channel": centrifugo.personal_channel(user.id),
        "personal_token": create_subscribe_token(user.id, centrifugo.personal_channel(user.id)),
    }


@router.post("/subscribe")
async def subscribe_tokens(payload: SubscribeIn, session: Session, user: CurrentUser) -> dict:
    if not payload.chat_ids:
        return {"items": []}

    rows = (
        await session.execute(
            select(Chat.id, Chat.kind)
            .join(ChatMember, ChatMember.chat_id == Chat.id)
            .where(Chat.id.in_(payload.chat_ids), ChatMember.user_id == user.id, Chat.is_active.is_(True))
        )
    ).all()
    allowed = {chat_id: kind for chat_id, kind in rows}

    items, denied = [], []
    for chat_id in payload.chat_ids:
        kind = allowed.get(chat_id)
        if kind is None:
            denied.append(chat_id)
            continue
        channel = centrifugo.chat_channel(chat_id, kind)
        items.append(
            {"chat_id": chat_id, "channel": channel, "token": create_subscribe_token(user.id, channel)}
        )
    if denied and not items:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Нет доступа к каналам")
    return {"items": items, "denied": denied}


@router.post("/heartbeat", response_model=dict)
async def heartbeat(user: CurrentUser, session: Session, online: bool = True) -> dict:
    """Cheap liveness ping from the client; flips the presence feed on transitions."""
    from ..models import utcnow

    was_online = user.is_online
    if online:
        user.last_seen_at = utcnow()
        session.add(user)
        await session.commit()
        if not was_online:
            await services.set_presence(session, user, True)
    else:
        if was_online:
            await services.set_presence(session, user, False)
    return {"ok": True, "online": online}
