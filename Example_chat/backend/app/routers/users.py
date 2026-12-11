"""User directory + opening a direct dialog."""
from __future__ import annotations

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import or_, select

from ..deps import CurrentUser, Session
from ..models import ChatMember, User
from ..schemas import ChatOut, UserBrief, UserOut
from .. import services

router = APIRouter(prefix="/api/users", tags=["users"])


@router.get("", response_model=list[UserBrief])
async def list_users(
    session: Session,
    user: CurrentUser,
    q: str = Query("", max_length=40),
    limit: int = Query(60, ge=1, le=200),
) -> list[UserBrief]:
    stmt = (
        select(User)
        .where(User.is_active.is_(True), User.id != user.id)
        .order_by(User.display_name)
        .limit(limit)
    )
    if q:
        like = f"%{q.strip()}%"
        stmt = stmt.where(or_(User.display_name.ilike(like), User.username.ilike(like)))
    rows = list((await session.scalars(stmt)).all())
    return [services.brief(u) for u in rows]


@router.get("/{user_id}", response_model=UserOut)
async def get_user(user_id: int, session: Session, user: CurrentUser) -> User:
    peer = await session.get(User, user_id)
    if peer is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Пользователь не найден")
    return UserOut.model_validate(peer)


@router.post("/{user_id}/dialog", response_model=ChatOut)
async def open_dialog(user_id: int, session: Session, user: CurrentUser) -> ChatOut:
    try:
        chat = await services.open_dm(session, user, user_id)
    except ValueError:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Нельзя открыть диалог с самим собой")
    except LookupError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Пользователь не найден")
    return await services.chat_out(session, chat, user)
