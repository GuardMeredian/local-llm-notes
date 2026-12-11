"""Demo data seeding — runs once, when the users table is empty.

Accounts (also shown on the login screen):
    admin  / admin123   — администратор
    ivan   / ivan123
    maria  / maria123
    petr   / petr123
    elena  / elena123
"""
from __future__ import annotations

from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from .models import Chat, ChatKind, ChatMember, Message, Role, User, utcnow
from .security import hash_password

DEMO_USERS = [
    # username, password, display_name, emoji, color, bio, status, role
    ("admin", "admin123", "Анна Соколова", "👑", "amber", "Продакт и администрирование проекта", "на связи", Role.ADMIN),
    ("ivan", "ivan123", "Иван Петров", "🚀", "sky", "Backend: FastAPI, Centrifugo, SQLAlchemy", "пишу код", Role.USER),
    ("maria", "maria123", "Мария Иванова", "🎨", "fuchsia", "UI/UX. Люблю тёмные темы и эмодзи", "в дизайне", Role.USER),
    ("petr", "petr123", "Пётр Смирнов", "🎧", "emerald", "Frontend на React, вечные споры про отступы", "деплой 🚀", Role.USER),
    ("elena", "elena123", "Елена Кузнецова", "🌸", "rose", "QA. Ломаю то, что вы собрали", "тестирую", Role.USER),
]

GENERAL_MESSAGES = [
    (2880, "admin", "Доброе утро, команда! ☀️ Начинаем спринт по чату."),
    (2860, "ivan", "Поднял FastAPI + SQLAlchemy, база уже крутится 🎉"),
    (2840, "maria", "Скинула новые макеты в фигме, посмотрите пожалуйста 🙏"),
    (2820, "petr", "Огонь! Особенно тёмная тема 🔥"),
    (2800, "elena", "Нашла пару багов на проде, завела тикеты 🐛"),
    (2760, "admin", "Отлично. Сегодня фокус: общий чат, личные сообщения и админка."),
    (2700, "ivan", "Centrifugo отвечает за доставку, история хранится в SQLite — красивая схема 👌"),
    (2650, "maria", "А эмодзи будут? Очень хочется эмодзи 😍"),
    (2600, "petr", "Будут 😄🎉🚀 и пикер, и автозамена :smile: → 😄"),
    (2540, "elena", "Проверила на мобильном — адаптив живёт 📱"),
    (2400, "admin", "Напоминание: созвон в 16:00, ссылка в календаре 📅"),
    (2200, "ivan", "Кто-нибудь знает, почему SQLite ругался на WAL? Оказалось, права на папку 🤦"),
    (2100, "maria", "Классика 😅"),
    (2000, "petr", "Зато теперь летает ⚡"),
    (1500, "elena", "Регресс зелёный, можно катить ✅"),
    (900, "admin", "Супер команда! Давайте ещё чуть-чуть и релиз 🚀"),
    (420, "maria", "Добавила аватарки-эмодзи, стало уютно 🌈"),
    (180, "ivan", "Онлайн-статус и индикатор печати готовы ⌨️"),
    (60, "petr", "Тестируем прямо здесь — напишите что-нибудь 👇"),
]

DM_THREADS = [
    # (a, b, [(minutes_ago, who(0=a,1=b), body)])
    (
        "ivan",
        "maria",
        [
            (1400, 0, "Марь, глянь палитру для акцентов?"),
            (1390, 1, "Сейчас! Мне нравится violet + cyan — combos 🎨"),
            (1380, 0, "Берём. Сделаю градиент на кнопках"),
            (1300, 1, "Красото! Только контраст проверь на тексте 😅"),
            (1290, 0, "Уже, AA проходит ✅"),
        ],
    ),
    (
        "admin",
        "petr",
        [
            (700, 1, "Анна, фронт собран, можно смотреть 🚀"),
            (690, 0, "Отлично! Завтра покажем команде 👍"),
            (680, 1, "Супер, тогда поеду спать 😴"),
        ],
    ),
]

GROUP_CHATS = [
    ("Разработка", "API, база, realtime", ["ivan", "petr", "admin"], "sky"),
    ("Дизайн", "Макеты, цвета, иконки", ["maria", "elena", "admin"], "fuchsia"),
]


async def seed_if_empty(session: AsyncSession) -> bool:
    if await session.scalar(select(func.count(User.id))):
        return False

    users: dict[str, User] = {}
    for username, password, display_name, emoji, color, bio, status, role in DEMO_USERS:
        user = User(
            username=username,
            display_name=display_name,
            password_hash=hash_password(password),
            avatar_emoji=emoji,
            avatar_color=color,
            bio=bio,
            status_text=status,
            role=role,
            is_active=True,
            last_seen_at=None,
        )
        session.add(user)
        users[username] = user
    await session.flush()

    base = utcnow()

    general = Chat(
        kind=ChatKind.GENERAL,
        name="Общий чат",
        topic="Все участники · обсуждения, анонсы, всё самое важное 📌",
        avatar_color="violet",
        created_by=users["admin"].id,
    )
    session.add(general)
    await session.flush()
    for user in users.values():
        session.add(
            ChatMember(
                chat_id=general.id,
                user_id=user.id,
                role="owner" if user.role == Role.ADMIN else "member",
                last_read_at=base - timedelta(minutes=1330),
            )
        )

    for minutes, who, body in GENERAL_MESSAGES:
        session.add(
            Message(
                chat_id=general.id,
                author_id=users[who].id,
                body=body,
                kind="text",
                created_at=base - timedelta(minutes=minutes),
            )
        )

    # direct dialogs
    for a, b, thread in DM_THREADS:
        ua, ub = users[a], users[b]
        lo, hi = sorted((ua.id, ub.id))
        dm = Chat(
            kind=ChatKind.DM,
            name=f"{ua.display_name} и {ub.display_name}",
            dm_key=f"{lo}-{hi}",
            avatar_color=ub.avatar_color,
            created_by=ua.id,
        )
        session.add(dm)
        await session.flush()
        for uid in (ua.id, ub.id):
            session.add(ChatMember(chat_id=dm.id, user_id=uid, last_read_at=base - timedelta(minutes=1330)))
        for minutes, who, body in thread:
            session.add(
                Message(
                    chat_id=dm.id,
                    author_id=(ua if who == 0 else ub).id,
                    body=body,
                    kind="text",
                    created_at=base - timedelta(minutes=minutes),
                )
            )

    # group chats
    for name, topic, members, color in GROUP_CHATS:
        chat = Chat(
            kind=ChatKind.GROUP,
            name=name,
            topic=topic,
            avatar_color=color,
            created_by=users[members[0]].id,
        )
        session.add(chat)
        await session.flush()
        for i, username in enumerate(members):
            session.add(
                ChatMember(
                    chat_id=chat.id,
                    user_id=users[username].id,
                    role="owner" if i == 0 else "member",
                    last_read_at=base - timedelta(minutes=1330),
                )
            )
        session.add(
            Message(
                chat_id=chat.id,
                author_id=users[members[0]].id,
                body=f"Группа «{name}» создана 🎉",
                kind="system",
                created_at=base - timedelta(minutes=200),
            )
        )

    await session.commit()
    return True
