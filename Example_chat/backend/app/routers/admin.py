"""Admin API: stats, user management, chat moderation, broadcast."""
from __future__ import annotations

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, or_, select, update
from sqlalchemy.orm import selectinload

from .. import centrifugo, services
from ..deps import AdminUser, Session
from ..models import Chat, ChatKind, ChatMember, Message, Role, User, utcnow
from ..schemas import AdminUserUpdate, BroadcastIn, ChatOut, MessageOut, StatsOut, UserOut

router = APIRouter(prefix="/api/admin", tags=["admin"])


@router.get("/stats", response_model=StatsOut)
async def stats(session: Session, admin: AdminUser) -> StatsOut:
    users_total = await session.scalar(select(func.count(User.id)))
    chats_total = await session.scalar(select(func.count(Chat.id)))
    messages_total = await session.scalar(
        select(func.count(Message.id)).where(Message.deleted_at.is_(None))
    )
    day_start = utcnow().replace(hour=0, minute=0, second=0, microsecond=0)
    messages_today = await session.scalar(
        select(func.count(Message.id)).where(Message.created_at >= day_start)
    )
    online = [u for u in (await session.scalars(select(User))).all() if u.is_online]

    top = (
        await session.execute(
            select(Chat.id, Chat.name, Chat.kind, func.count(Message.id).label("cnt"))
            .join(Message, Message.chat_id == Chat.id)
            .where(Message.deleted_at.is_(None))
            .group_by(Chat.id)
            .order_by(func.count(Message.id).desc())
            .limit(6)
        )
    ).all()

    info = await centrifugo.method("info", {})
    nodes = (info.get("result") or {}).get("nodes") or []
    connections = sum(int(node.get("num_clients") or 0) for node in nodes)

    return StatsOut(
        users_total=int(users_total or 0),
        users_online=len(online),
        chats_total=int(chats_total or 0),
        messages_total=int(messages_total or 0),
        messages_today=int(messages_today or 0),
        connections=connections,
        top_chats=[
            {"id": c.id, "name": c.name, "kind": c.kind, "messages": int(c.cnt)} for c in top
        ],
    )


# ------------------------------------------------------------------- users
@router.get("/users", response_model=list[UserOut])
async def users(
    session: Session,
    admin: AdminUser,
    q: str = Query("", max_length=40),
    include_inactive: bool = True,
) -> list[User]:
    stmt = select(User).order_by(User.id)
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(User.display_name.ilike(like), User.username.ilike(like)))
    if not include_inactive:
        stmt = stmt.where(User.is_active.is_(True))
    return [UserOut.model_validate(u) for u in (await session.scalars(stmt)).all()]


@router.patch("/users/{user_id}", response_model=UserOut)
async def patch_user(
    user_id: int, payload: AdminUserUpdate, session: Session, admin: AdminUser
) -> User:
    user = await session.get(User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Пользователь не найден")

    data = payload.model_dump(exclude_none=True)
    if user.id == admin.id:
        if data.get("is_active") is False or data.get("role") == Role.USER:
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Нельзя понизить или заблокировать себя")
    if "password" in data:
        from ..security import hash_password

        user.password_hash = hash_password(data.pop("password"))
    if "role" in data:
        if data["role"] not in (Role.USER, Role.ADMIN):
            raise HTTPException(status.HTTP_400_BAD_REQUEST, "Неизвестная роль")
        user.role = data["role"]
    if "is_active" in data:
        user.is_active = bool(data["is_active"])
        if not user.is_active:
            await services.set_presence(session, user, False)
    if "display_name" in data:
        user.display_name = str(data["display_name"]).strip()[:64]

    session.add(user)
    await session.commit()
    await session.refresh(user)
    await centrifugo.publish(
        centrifugo.PRESENCE_CHANNEL,
        {"kind": "profile", "user_id": user.id, "user": services.brief(user).model_dump(mode="json")},
    )
    return UserOut.model_validate(user)


@router.delete("/users/{user_id}", response_model=dict)
async def remove_user(user_id: int, session: Session, admin: AdminUser) -> dict:
    if user_id == admin.id:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Нельзя удалить себя")
    user = await session.get(User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Пользователь не найден")
    await session.execute(
        update(Message).where(Message.author_id == user_id).values(author_id=None, body="[удалено]")
    )
    await session.delete(user)
    await session.commit()
    return {"ok": True}


# ------------------------------------------------------------------- chats
@router.get("/chats", response_model=list[ChatOut])
async def chats(session: Session, admin: AdminUser) -> list[ChatOut]:
    chats_ = list(
        (
            await session.scalars(
                select(Chat).options(
                    selectinload(Chat.members).selectinload(ChatMember.user)
                )
            )
        ).unique()
    )
    out = []
    for chat in chats_:
        item = await services.chat_out(session, chat, admin)
        out.append(item)
    out.sort(key=lambda c: (c.kind != ChatKind.GENERAL, -c.member_count))
    return out


@router.patch("/chats/{chat_id}", response_model=ChatOut)
async def patch_chat(
    chat_id: int,
    session: Session,
    admin: AdminUser,
    is_active: bool | None = None,
    name: str | None = None,
    topic: str | None = None,
) -> ChatOut:
    chat = await session.get(Chat, chat_id)
    if chat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Чат не найден")
    if is_active is not None and chat.kind == ChatKind.GENERAL and not is_active:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Общий чат нельзя отключить")
    if is_active is not None:
        chat.is_active = is_active
    if name:
        chat.name = name[:64]
    if topic is not None:
        chat.topic = topic[:140]
    session.add(chat)
    await session.commit()
    full = await services.get_chat_for_user(session, chat_id, admin)
    return await services.chat_out(session, full, admin)


@router.delete("/chats/{chat_id}", response_model=dict)
async def remove_chat(chat_id: int, session: Session, admin: AdminUser) -> dict:
    chat = await session.get(Chat, chat_id)
    if chat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Чат не найден")
    if chat.kind == ChatKind.GENERAL:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Общий чат удалить нельзя")
    await centrifugo.publish(
        centrifugo.chat_channel(chat.id, chat.kind),
        {"kind": "chat_closed", "chat_id": chat.id},
    )
    members = list((await session.scalars(select(ChatMember).where(ChatMember.chat_id == chat.id))).all())
    for m in members:
        await centrifugo.publish(
            centrifugo.personal_channel(m.user_id),
            {"kind": "chat_removed", "chat_id": chat.id},
        )
    await session.delete(chat)
    await session.commit()
    return {"ok": True}


# --------------------------------------------------------------- messages
@router.get("/messages", response_model=list[MessageOut])
async def messages(
    session: Session,
    admin: AdminUser,
    chat_id: int | None = None,
    q: str = Query("", max_length=64),
    limit: int = Query(60, ge=1, le=200),
) -> list[MessageOut]:
    from sqlalchemy.orm import selectinload

    stmt = (
        select(Message)
        .options(selectinload(Message.author), selectinload(Message.chat))
        .where(Message.deleted_at.is_(None))
        .order_by(Message.id.desc())
        .limit(limit)
    )
    if chat_id:
        stmt = stmt.where(Message.chat_id == chat_id)
    if q:
        stmt = stmt.where(Message.body.ilike(f"%{q}%"))
    return [MessageOut.model_validate(m) for m in (await session.scalars(stmt)).all()]


@router.post("/broadcast", response_model=MessageOut, status_code=201)
async def broadcast(payload: BroadcastIn, session: Session, admin: AdminUser) -> MessageOut:
    chat = await session.get(Chat, payload.chat_id) if payload.chat_id else await services.general_chat(session)
    if chat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Чат не найден")
    message = await services.post_message(session, chat, admin, f"📣 {payload.body.strip()}")
    return MessageOut.model_validate(message)
