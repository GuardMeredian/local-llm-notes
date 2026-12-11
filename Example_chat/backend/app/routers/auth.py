"""Registration / login / profile."""
from __future__ import annotations

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select

from .. import centrifugo, services
from ..deps import CurrentUser, Session
from ..models import User, utcnow
from ..schemas import LoginIn, MeUpdate, RegisterIn, UserOut
from ..security import create_access_token, hash_password, verify_password

router = APIRouter(prefix="/api/auth", tags=["auth"])

PALETTE = ["sky", "violet", "emerald", "amber", "rose", "cyan", "fuchsia", "lime"]


def select_user_by_name(username: str):
    return select(User).where(User.username == username.lower())


def pick_color(seed: str) -> str:
    return PALETTE[sum(ord(ch) for ch in seed) % len(PALETTE)]


@router.post("/register", response_model=dict, status_code=status.HTTP_201_CREATED)
async def register(payload: RegisterIn, session: Session) -> dict:
    if await session.scalar(select_user_by_name(payload.username)) is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "Логин уже занят")

    user = User(
        username=payload.username,
        display_name=payload.display_name.strip(),
        password_hash=hash_password(payload.password),
        avatar_emoji=payload.avatar_emoji,
        avatar_color=pick_color(payload.username),
        role="user",
        last_seen_at=utcnow(),
    )
    session.add(user)
    await session.flush()
    await services.add_to_general(session, user.id)
    await session.commit()

    general = await services.general_chat(session)
    if general is not None:
        await session.refresh(user)
        await services.post_message(
            session, general, user, f"{user.display_name} в чате 👋", kind="system"
        )

    return {
        "access_token": create_access_token(user.id, user.role),
        "user": UserOut.model_validate(user).model_dump(mode="json"),
    }


@router.post("/login", response_model=dict)
async def login(payload: LoginIn, session: Session) -> dict:
    user = await session.scalar(select_user_by_name(payload.username))
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Неверный логин или пароль")
    if not user.is_active:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Аккаунт заблокирован администратором")

    was_online = user.is_online
    user.last_seen_at = utcnow()
    session.add(user)
    await session.commit()
    await session.refresh(user)
    if not was_online:
        await services.set_presence(session, user, True)

    return {
        "access_token": create_access_token(user.id, user.role),
        "user": UserOut.model_validate(user).model_dump(mode="json"),
    }


@router.get("/me", response_model=UserOut)
async def me(user: CurrentUser) -> User:
    return UserOut.model_validate(user)


@router.patch("/me", response_model=UserOut)
async def update_me(payload: MeUpdate, user: CurrentUser, session: Session) -> User:
    for field, value in payload.model_dump(exclude_none=True).items():
        setattr(user, field, value)
    session.add(user)
    await session.commit()
    await session.refresh(user)
    await centrifugo.publish(
        centrifugo.PRESENCE_CHANNEL,
        {
            "kind": "profile",
            "user_id": user.id,
            "user": services.brief(user).model_dump(mode="json"),
        },
    )
    return UserOut.model_validate(user)


@router.post("/logout", response_model=dict)
async def logout(user: CurrentUser, session: Session) -> dict:
    await services.set_presence(session, user, False)
    return {"ok": True}
