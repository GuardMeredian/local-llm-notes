"""Business logic shared by the routers: chats, messages, presence, fan-out."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from sqlalchemy import delete, func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from . import centrifugo
from .models import Chat, ChatKind, ChatMember, Message, Role, User, utcnow
from .schemas import ChatOut, MessageOut, UserBrief

GENERAL_CHAT_NAME = "Общий чат"
DM_EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)


# ----------------------------------------------------------------- helpers
def dm_key(a: int, b: int) -> str:
    lo, hi = sorted((a, b))
    return f"{lo}-{hi}"


def brief(user: User) -> UserBrief:
    return UserBrief(
        id=user.id,
        username=user.username,
        display_name=user.display_name,
        avatar_emoji=user.avatar_emoji,
        avatar_color=user.avatar_color,
        is_online=user.is_online,
        role=user.role,
    )


async def general_chat(session: AsyncSession) -> Chat | None:
    return await session.scalar(select(Chat).where(Chat.kind == ChatKind.GENERAL))


async def ensure_membership(session: AsyncSession, chat_id: int, user_id: int) -> ChatMember:
    member = await session.scalar(
        select(ChatMember).where(ChatMember.chat_id == chat_id, ChatMember.user_id == user_id)
    )
    if member is None:
        member = ChatMember(chat_id=chat_id, user_id=user_id)
        session.add(member)
        await session.flush()
    return member


async def add_to_general(session: AsyncSession, user_id: int) -> None:
    chat = await general_chat(session)
    if chat is not None:
        await ensure_membership(session, chat.id, user_id)


async def get_chat_for_user(session: AsyncSession, chat_id: int, user: User) -> Chat:
    chat = await session.scalar(
        select(Chat)
        .options(selectinload(Chat.members).selectinload(ChatMember.user))
        # populate_existing: иначе уже загруженная коллекция members не обновится
        # после добавления/удаления участника в рамках той же сессии
        .execution_options(populate_existing=True)
        .where(Chat.id == chat_id)
    )
    if chat is None or not chat.is_active:
        raise LookupError("chat")
    if user.role == Role.ADMIN and chat.kind == ChatKind.GENERAL:
        await ensure_membership(session, chat.id, user.id)
    if not any(m.user_id == user.id for m in chat.members):
        raise PermissionError("membership")
    return chat


# -------------------------------------------------------------- fan-out
async def _member_ids(session: AsyncSession, chat_id: int, except_user: int | None = None) -> list[int]:
    stmt = select(ChatMember.user_id).where(ChatMember.chat_id == chat_id)
    if except_user:
        stmt = stmt.where(ChatMember.user_id != except_user)
    return list((await session.scalars(stmt)).all())


async def notify_personal(session: AsyncSession, user_ids: list[int], payload: dict) -> None:
    channels = [centrifugo.personal_channel(uid) for uid in user_ids]
    await centrifugo.publish_many(channels, payload)


# ----------------------------------------------------------------- chats
async def chat_out(session: AsyncSession, chat: Chat, user: User) -> ChatOut:
    members = [m for m in chat.members if m.user_id == user.id]
    member_users = [m.user for m in chat.members]

    unread = await session.scalar(
        select(func.count(Message.id)).where(
            Message.chat_id == chat.id,
            Message.deleted_at.is_(None),
            Message.author_id != user.id,
            Message.created_at > (members[0].last_read_at if members else DM_EPOCH),
        )
    )
    last = await session.scalar(
        select(Message)
        .options(selectinload(Message.author))
        .where(Message.chat_id == chat.id, Message.deleted_at.is_(None))
        .order_by(Message.id.desc())
        .limit(1)
    )
    name = chat.name
    if chat.kind == ChatKind.DM:
        other = next((u for u in member_users if u.id != user.id), None)
        if other is not None:
            name = other.display_name

    return ChatOut(
        id=chat.id,
        kind=chat.kind,
        name=name,
        topic=chat.topic,
        avatar_color=chat.avatar_color,
        channel=centrifugo.chat_channel(chat.id, chat.kind),
        is_active=chat.is_active,
        created_by=chat.created_by,
        members=[brief(u) for u in member_users],
        member_count=len(member_users),
        last_message=MessageOut.model_validate(last) if last else None,
        unread=int(unread or 0),
        muted=bool(members[0].muted) if members else False,
    )


async def list_user_chats(session: AsyncSession, user: User) -> list[ChatOut]:
    chats = list(
        (
            await session.scalars(
                select(Chat)
                .options(selectinload(Chat.members).selectinload(ChatMember.user))
                .where(Chat.is_active.is_(True))
            )
        ).unique()
    )
    mine = [c for c in chats if any(m.user_id == user.id for m in c.members)]
    out = [await chat_out(session, c, user) for c in mine]
    out.sort(key=lambda c: (c.last_message.id if c.last_message else 0), reverse=True)
    return out


async def open_dm(session: AsyncSession, user: User, peer_id: int) -> Chat:
    if peer_id == user.id:
        raise ValueError("self")
    peer = await session.get(User, peer_id)
    if peer is None or not peer.is_active:
        raise LookupError("peer")

    key = dm_key(user.id, peer_id)
    uid, uname = user.id, user.display_name
    chat = await session.scalar(select(Chat).where(Chat.dm_key == key))

    if chat is None:
        try:
            async with session.begin_nested():  # race-safe: another tab may create it
                chat = Chat(
                    kind=ChatKind.DM,
                    name=f"{uname} и {peer.display_name}",
                    dm_key=key,
                    avatar_color=peer.avatar_color,
                    created_by=uid,
                )
                session.add(chat)
                await session.flush()
                for other in (uid, peer_id):
                    session.add(ChatMember(chat_id=chat.id, user_id=other))
                await session.flush()
        except IntegrityError:
            chat = await session.scalar(select(Chat).where(Chat.dm_key == key))
        else:
            await session.commit()
            await centrifugo.publish(
                centrifugo.personal_channel(peer_id),
                {"kind": "chat_opened", "chat_id": chat.id},
            )
    else:
        for other in (uid, peer_id):
            await ensure_membership(session, chat.id, other)
        if not chat.is_active:
            chat.is_active = True
        await session.commit()

    return await get_chat_for_user(session, chat.id, user)


# --------------------------------------------------------------- messages
async def load_messages(
    session: AsyncSession,
    chat_id: int,
    *,
    before_id: int | None = None,
    limit: int = 40,
    search: str | None = None,
) -> list[Message]:
    stmt = (
        select(Message)
        .options(selectinload(Message.author))
        .where(Message.chat_id == chat_id, Message.deleted_at.is_(None))
        .order_by(Message.id.desc())
        .limit(min(limit, 100))
    )
    if before_id:
        stmt = stmt.where(Message.id < before_id)
    if search:
        stmt = stmt.where(Message.body.ilike(f"%{search}%"))
    rows = list((await session.scalars(stmt)).all())
    rows.reverse()
    return rows


async def post_message(
    session: AsyncSession,
    chat: Chat,
    author: User,
    body: str,
    reply_to_id: int | None = None,
    *,
    kind: str = "text",
    broadcast_personal: bool = True,
) -> Message:
    message = Message(chat_id=chat.id, author_id=author.id, body=body.strip(), kind=kind,
                      reply_to_id=reply_to_id)
    session.add(message)
    await session.flush()
    message.author = author

    await session.execute(
        update(ChatMember)
        .where(ChatMember.chat_id == chat.id, ChatMember.user_id == author.id)
        .values(last_read_at=utcnow())
    )
    await session.commit()

    channel = centrifugo.chat_channel(chat.id, chat.kind)
    payload = {"kind": "message", "message": MessageOut.model_validate(message).model_dump(mode="json")}
    await centrifugo.publish(channel, payload)

    if broadcast_personal:
        others = await _member_ids(session, chat.id, except_user=author.id)
        await notify_personal(
            session,
            others,
            {
                "kind": "message",
                "chat_id": chat.id,
                "chat_kind": chat.kind,
                "message": MessageOut.model_validate(message).model_dump(mode="json"),
            },
        )
    return message


async def mark_read(session: AsyncSession, chat: Chat, user: User) -> None:
    read_at = utcnow()
    await session.execute(
        update(ChatMember)
        .where(ChatMember.chat_id == chat.id, ChatMember.user_id == user.id)
        .values(last_read_at=read_at)
    )
    await session.commit()
    payload = {"kind": "read", "chat_id": chat.id, "user_id": user.id,
               "at": read_at.isoformat()}
    # в канал — чтобы галочки «прочитано» обновлялись сразу
    await centrifugo.publish(centrifugo.chat_channel(chat.id, chat.kind), payload)
    others = await _member_ids(session, chat.id)
    await notify_personal(session, [uid for uid in others if uid != user.id], payload)


async def publish_typing(session: AsyncSession, chat: Chat, user: User, typing: bool) -> None:
    await centrifugo.publish(
        centrifugo.chat_channel(chat.id, chat.kind),
        {"kind": "typing", "user": brief(user).model_dump(mode="json"), "typing": typing},
    )


async def delete_message(session: AsyncSession, message: Message) -> None:
    message.deleted_at = utcnow()
    session.add(message)
    await session.commit()


async def publish_edit(chat: Chat, message: Message) -> None:
    await centrifugo.publish(
        centrifugo.chat_channel(chat.id, chat.kind),
        {
            "kind": "message_updated",
            "message": MessageOut.model_validate(message).model_dump(mode="json"),
        },
    )


async def publish_delete(chat: Chat, message: Message) -> None:
    await centrifugo.publish(
        centrifugo.chat_channel(chat.id, chat.kind),
        {"kind": "message_deleted", "message_id": message.id, "chat_id": chat.id},
    )


# --------------------------------------------------------------- presence
async def set_presence(session: AsyncSession, user: User, online: bool) -> None:
    user.last_seen_at = utcnow() if online else utcnow() - timedelta(minutes=5)
    session.add(user)
    await session.commit()
    await centrifugo.publish(
        centrifugo.PRESENCE_CHANNEL,
        {"kind": "presence", "user_id": user.id, "online": online, "user": brief(user).model_dump(mode="json")},
    )
