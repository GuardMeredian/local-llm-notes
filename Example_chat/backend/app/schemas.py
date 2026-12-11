"""Pydantic schemas (request / response bodies)."""
from __future__ import annotations

import re
from datetime import datetime, timezone

from pydantic import BaseModel, ConfigDict, Field, field_validator

USERNAME_RE = re.compile(r"^[a-zA-Z0-9_.-]{3,24}$")


def as_utc(value: datetime) -> datetime:
    """SQLite hands back naive datetimes; everything is UTC by convention."""
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


class ORMModel(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    @field_validator("*", mode="before")
    @classmethod
    def _stamp(cls, v: object) -> object:
        return as_utc(v) if isinstance(v, datetime) else v


# ---------------------------------------------------------------------- auth
class RegisterIn(BaseModel):
    username: str
    display_name: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=6, max_length=72)
    avatar_emoji: str = "🙂"

    @field_validator("username")
    @classmethod
    def _username(cls, v: str) -> str:
        v = v.strip().lower()
        if not USERNAME_RE.match(v):
            raise ValueError("Логин: 3–24 символа, латиница, цифры, _ . -")
        return v

    @field_validator("avatar_emoji")
    @classmethod
    def _emoji(cls, v: str) -> str:
        return (v.strip() or "🙂")[:4]


class LoginIn(BaseModel):
    username: str
    password: str

    @field_validator("username")
    @classmethod
    def _username(cls, v: str) -> str:
        return v.strip().lower()


class MeUpdate(BaseModel):
    display_name: str | None = Field(default=None, min_length=1, max_length=64)
    bio: str | None = Field(default=None, max_length=140)
    status_text: str | None = Field(default=None, max_length=80)
    avatar_emoji: str | None = None
    avatar_color: str | None = None

    @field_validator("avatar_emoji")
    @classmethod
    def _emoji(cls, v: str | None) -> str | None:
        return v[:4] if v else v


# ---------------------------------------------------------------------- user
class UserOut(ORMModel):
    id: int
    username: str
    display_name: str
    avatar_emoji: str
    avatar_color: str
    bio: str
    status_text: str
    role: str
    is_active: bool
    is_online: bool
    last_seen_at: datetime | None = None


class UserBrief(ORMModel):
    id: int
    username: str
    display_name: str
    avatar_emoji: str
    avatar_color: str
    is_online: bool = False
    role: str = "user"


# --------------------------------------------------------------------- chat
class ChatOut(ORMModel):
    id: int
    kind: str
    name: str
    topic: str
    avatar_color: str
    channel: str = ""
    is_active: bool = True
    created_by: int | None = None
    members: list[UserBrief] = []
    member_count: int = 0
    last_message: "MessageOut | None" = None
    unread: int = 0
    muted: bool = False


class MemberOut(ORMModel):
    id: int
    role: str
    joined_at: datetime
    user: UserBrief


class CreateChatIn(BaseModel):
    name: str = Field(min_length=2, max_length=64)
    topic: str = Field(default="", max_length=140)
    member_ids: list[int] = []
    avatar_color: str = "violet"


class MemberIdsIn(BaseModel):
    user_ids: list[int]


# ------------------------------------------------------------------ message
class MessageOut(ORMModel):
    id: int
    chat_id: int
    body: str
    kind: str
    reply_to_id: int | None = None
    edited_at: datetime | None = None
    is_deleted: bool = False
    created_at: datetime
    author: UserBrief | None = None


class MessageIn(BaseModel):
    body: str = Field(min_length=1, max_length=4000)
    reply_to_id: int | None = None


class MessagesPage(BaseModel):
    items: list[MessageOut]
    has_more: bool


# ----------------------------------------------------------------- realtime
class RealtimeConfig(BaseModel):
    url: str
    token: str
    user_id: int
    channel: str
    channel_token: str


class SubscribeTokensOut(BaseModel):
    items: list[dict]  # [{chat_id, channel, token}]


# -------------------------------------------------------------------- admin
class StatsOut(BaseModel):
    users_total: int
    users_online: int
    chats_total: int
    messages_total: int
    messages_today: int
    connections: int = 0
    top_chats: list[dict] = []


class AdminUserUpdate(BaseModel):
    role: str | None = None
    is_active: bool | None = None
    display_name: str | None = None
    password: str | None = Field(default=None, min_length=6, max_length=72)


class BroadcastIn(BaseModel):
    body: str = Field(min_length=1, max_length=2000)
    chat_id: int | None = None

ChatOut.model_rebuild()
