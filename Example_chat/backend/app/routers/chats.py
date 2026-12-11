"""Chats, messages, read state, typing indicators."""
from __future__ import annotations

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import select

from .. import services
from ..deps import CurrentUser, Session
from ..models import Chat, ChatKind, ChatMember, Message, Role, User
from ..schemas import (
    ChatOut,
    CreateChatIn,
    MemberIdsIn,
    MessageIn,
    MessageOut,
    MessagesPage,
    as_utc,
)

router = APIRouter(prefix="/api", tags=["chats"])


async def _chat(session, chat_id: int, user: User) -> Chat:
    try:
        return await services.get_chat_for_user(session, chat_id, user)
    except LookupError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Чат не найден")
    except PermissionError:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Вы не участник этого чата")


# ---------------------------------------------------------------------- list
@router.get("/chats", response_model=list[ChatOut])
async def my_chats(session: Session, user: CurrentUser) -> list[ChatOut]:
    general = await services.general_chat(session)
    if general is not None:
        await services.ensure_membership(session, general.id, user.id)
        await session.commit()
    return await services.list_user_chats(session, user)


@router.post("/chats", response_model=ChatOut, status_code=status.HTTP_201_CREATED)
async def create_chat(payload: CreateChatIn, session: Session, user: CurrentUser) -> ChatOut:
    chat = Chat(
        kind=ChatKind.GROUP,
        name=payload.name.strip(),
        topic=payload.topic.strip(),
        avatar_color=payload.avatar_color or "violet",
        created_by=user.id,
    )
    session.add(chat)
    await session.flush()
    ids = {user.id, *payload.member_ids}
    valid = list((await session.scalars(select(User.id).where(User.id.in_(ids)))).all())
    for uid in valid:
        session.add(
            ChatMember(chat_id=chat.id, user_id=uid, role="owner" if uid == user.id else "member")
        )
    await session.flush()
    await services.post_message(
        session, chat, user, f"Группа «{chat.name}» создана 🎉", kind="system",
        broadcast_personal=False,
    )
    # reload with relationships eager-loaded (the new object's `members` is not populated)
    chat = await _chat(session, chat.id, user)
    return await services.chat_out(session, chat, user)


@router.get("/chats/{chat_id}", response_model=ChatOut)
async def chat_detail(chat_id: int, session: Session, user: CurrentUser) -> ChatOut:
    chat = await _chat(session, chat_id, user)
    return await services.chat_out(session, chat, user)


@router.delete("/chats/{chat_id}", response_model=dict)
async def leave_chat(chat_id: int, session: Session, user: CurrentUser) -> dict:
    chat = await _chat(session, chat_id, user)
    if chat.kind == ChatKind.GENERAL:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Общий чат покинуть нельзя")
    member = await session.scalar(
        select(ChatMember).where(ChatMember.chat_id == chat.id, ChatMember.user_id == user.id)
    )
    if member is None:
        return {"ok": True}
    await session.delete(member)
    await session.commit()
    return {"ok": True}


@router.post("/chats/{chat_id}/members", response_model=ChatOut)
async def add_members(chat_id: int, payload: MemberIdsIn, session: Session, user: CurrentUser) -> ChatOut:
    chat = await _chat(session, chat_id, user)
    if chat.kind == ChatKind.DM:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "В личный чат нельзя добавлять людей")
    added = 0
    for uid in payload.user_ids:
        exists = await session.scalar(
            select(ChatMember).where(ChatMember.chat_id == chat.id, ChatMember.user_id == uid)
        )
        if exists is None and await session.get(User, uid) is not None:
            session.add(ChatMember(chat_id=chat.id, user_id=uid))
            added += 1
    await session.commit()
    if added:
        chat = await _chat(session, chat_id, user)
    return await services.chat_out(session, chat, user)


@router.put("/chats/{chat_id}/mute", response_model=dict)
async def mute_chat(chat_id: int, muted: bool, session: Session, user: CurrentUser) -> dict:
    chat = await _chat(session, chat_id, user)
    member = await session.scalar(
        select(ChatMember).where(ChatMember.chat_id == chat.id, ChatMember.user_id == user.id)
    )
    if member is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Нет участия в чате")
    member.muted = muted
    session.add(member)
    await session.commit()
    return {"ok": True, "muted": muted}


# ------------------------------------------------------------------ messages
@router.get("/chats/{chat_id}/messages", response_model=MessagesPage)
async def messages(
    chat_id: int,
    session: Session,
    user: CurrentUser,
    before_id: int | None = Query(None, ge=1),
    limit: int = Query(40, ge=1, le=100),
    q: str | None = Query(None, max_length=64),
) -> MessagesPage:
    await _chat(session, chat_id, user)
    rows = await services.load_messages(
        session, chat_id, before_id=before_id, limit=limit + 1, search=q
    )
    has_more = len(rows) > limit
    if has_more:
        rows = rows[-limit:]
    return MessagesPage(
        items=[MessageOut.model_validate(m) for m in rows], has_more=has_more
    )


@router.post("/chats/{chat_id}/messages", response_model=MessageOut, status_code=201)
async def send_message(
    chat_id: int, payload: MessageIn, session: Session, user: CurrentUser
) -> MessageOut:
    chat = await _chat(session, chat_id, user)
    body = payload.body.strip()
    if not body:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Пустое сообщение")
    message = await services.post_message(session, chat, user, body, payload.reply_to_id)
    return MessageOut.model_validate(message)


@router.post("/chats/{chat_id}/read", response_model=dict)
async def read_chat(chat_id: int, session: Session, user: CurrentUser) -> dict:
    chat = await _chat(session, chat_id, user)
    await services.mark_read(session, chat, user)
    return {"ok": True}


@router.get("/chats/{chat_id}/readers", response_model=list[dict])
async def chat_readers(chat_id: int, session: Session, user: CurrentUser) -> list[dict]:
    """Кто из участников и когда прочитал — для галочек «прочитано»."""
    chat = await _chat(session, chat_id, user)
    rows = (
        await session.execute(
            select(
                ChatMember.user_id,
                User.username,
                User.display_name,
                User.avatar_emoji,
                User.avatar_color,
                ChatMember.last_read_at,
            )
            .join(User, User.id == ChatMember.user_id)
            .where(ChatMember.chat_id == chat.id, ChatMember.user_id != user.id)
        )
    ).all()
    return [
        {
            "user_id": row.user_id,
            "username": row.username,
            "display_name": row.display_name,
            "avatar_emoji": row.avatar_emoji,
            "avatar_color": row.avatar_color,
            "last_read_at": as_utc(row.last_read_at).isoformat(),
        }
        for row in rows
    ]


@router.post("/chats/{chat_id}/typing", response_model=dict)
async def typing(chat_id: int, session: Session, user: CurrentUser, typing: bool = True) -> dict:
    chat = await _chat(session, chat_id, user)
    await services.publish_typing(session, chat, user, typing)
    return {"ok": True}


@router.patch("/messages/{message_id}", response_model=MessageOut)
async def edit_message(
    message_id: int, payload: MessageIn, session: Session, user: CurrentUser
) -> MessageOut:
    message = await session.get(Message, message_id)
    if message is None or message.deleted_at is not None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Сообщение не найдено")
    if message.author_id != user.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Можно редактировать только свои сообщения")
    chat = await _chat(session, message.chat_id, user)

    from ..models import utcnow

    message.body = payload.body.strip()
    message.edited_at = utcnow()
    message.author = user  # only authors get here; avoids a lazy load
    session.add(message)
    await session.commit()

    await services.publish_edit(chat, message)
    return MessageOut.model_validate(message)


@router.delete("/messages/{message_id}", response_model=dict)
async def delete_message(message_id: int, session: Session, user: CurrentUser) -> dict:
    message = await session.get(Message, message_id)
    if message is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Сообщение не найдено")
    is_author = message.author_id == user.id
    if not is_author and user.role != Role.ADMIN:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Нет прав удалять это сообщение")

    chat = await session.get(Chat, message.chat_id)
    if chat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Чат не найден")
    if is_author:
        # authors must still be a member to mutate their message
        await _chat(session, chat.id, user)

    await services.delete_message(session, message)
    await services.publish_delete(chat, message)
    return {"ok": True}
