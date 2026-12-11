# Cefira Chat — веб-чат на FastAPI + Centrifugo + React

Небольшой, но полностью рабочий чат: **общий чат**, **личные диалоги**, **группы**, **эмодзи**,
**простая админка**. REST-часть на FastAPI, доставка в реальном времени — Centrifugo,
хранение — SQLite через SQLAlchemy (async), интерфейс — React + Vite + Tailwind CSS 4.

---

## Что внутри

| Слой | Технологии |
|---|---|
| Backend | Python 3.12, FastAPI, SQLAlchemy 2.0 (async) + aiosqlite, PyJWT, bcrypt, httpx |
| Realtime | Centrifugo 6 (WebSocket, presence, join/leave, подписочные JWT) |
| Frontend | React 19, TypeScript, Vite 8, Tailwind CSS 4, TanStack Query 5, centrifuge-js, emoji-picker-element, lucide-react |
| База | SQLite (WAL), файлы в `backend/data/` |

### Функции

* **Регистрация и вход.** JWT-токен в `localStorage`, автологин при повторном открытии.
  Демо-аккаунты показаны прямо на экране входа и подставляются одним кликом.
* **Общий чат** — единственный, автоматически создаётся и сидируется, покинуть его нельзя.
* **Личные чаты** — открываются из вкладки «Люди», идемпотентны (`dm_key = min-max`).
* **Группы** — создаются из сайдбара с выбором участников и цвета.
* **Эмодзи** — пикер `emoji-picker-element` с русскими подписями и локальным файлом данных
  (работает без интернета) плюс автозамена коротких имён: `:fire:` → 🔥, `:smile:` → 😄.
  Ссылки и `@упоминания` размечаются автоматически.
* **Realtime:** новые сообщения, редактирование и удаление, **индикатор «печатает…»**,
  **онлайн-статус** (presence-канал), **«кто смотрит этот чат»**, галочки прочтения в личных чатах.
* **Непрочитанные** — счётчики в списке чатов и суммарно, сбрасываются при открытии.
* **Поиск** — по чатам в сайдбаре, по сообщениям внутри чата, по людям в админке.
* **История** — лента грузится страницами по 50 сообщений (подгрузка при прокрутке вверх).
* **Уведомления** — тост при сообщении в фоне (если вкладка скрыта), отключение звука по чату.
* **Админка** (`/admin`, только для роли `admin`): обзор метрик, рассылка объявления в Общий чат,
  управление пользователями (роль, блокировка, сброс пароля, удаление), чатами (вкл/выкл, удаление),
  модерация сообщений с поиском по всей переписке.

### Как устроена безопасность realtime

Сообщения пишутся **только через REST** (FastAPI — единственный источник правды), а в Centrifugo
публикует сервер. Клиенту выдаются:

1. **connection JWT** (`sub` = id пользователя) — для подключения;
2. **subscription JWT на каждый канал** — и только после проверки, что пользователь состоит
   в этом чате. Канал помечен в токене, поэтому чужой канал токеном не открыть
   (Centrifugo отвечает `token channel mismatch` и закрывает соединение — это покрыто тестом).
3. Личный канал `#<user_id>` создаёт сам Centrifugo (`subscribe_to_user_personal_channel`) —
   в него прилетают уведомления о сообщениях в других чатах.

---

## Быстрый старт

```bash
./run.sh up
```

Скрипт сам создаст Python-venv, поставит зависимости фронтенда и поднимет три сервиса:

| Сервис | Адрес |
|---|---|
| Интерфейс | <http://127.0.0.1:5199> |
| REST API + Swagger | <http://127.0.0.1:8642/api/docs> |
| Centrifugo | <http://127.0.0.1:3000> |

Вход: **admin / admin123** (полный доступ, включая админку).

```bash
./run.sh status          # что запущено
./run.sh logs api        # tail логов: api | centrifugo | web
./run.sh test            # e2e-проверка REST + WebSocket (54 сценария)
./run.sh reset           # удалить базу (данные пересоздадутся сидами)
./run.sh down            # остановить
```

### Демо-аккаунты

| Логин | Пароль | Роль |
|---|---|---|
| `admin` | `admin123` | администратор |
| `ivan` | `ivan123` | backend |
| `maria` | `maria123` | дизайн |
| `petr` | `petr123` | frontend |
| `elena` | `elena123` | QA |

При первом запуске (пустая таблица `users`) сидируются: 5 пользователей, Общий чат с историей,
две группы («Разработка», «Дизайн») и два личных диалога с перепиской.
Отключить — `SEED_DEMO_DATA=false`.

### Centrifugo

Бинарник лежит в `bin/centrifugo` (не попадает в git). Если его нет:

```bash
mkdir -p bin
curl -sL -o /tmp/cf.tgz https://github.com/centrifugal/centrifugo/releases/download/v6.10.5/centrifugo_6.10.5_linux_amd64.tar.gz
tar -xzf /tmp/cf.tgz -C bin centrifugo && chmod +x bin/centrifugo
```

Конфигурация — `centrifugo/config.json` (проверить: `./bin/centrifugo checkconfig -c centrifugo/config.json`).

### Ручной запуск (без run.sh)

```bash
# 1. Centrifugo
./bin/centrifugo -c centrifugo/config.json

# 2. API
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8642

# 3. Интерфейс
cd frontend
npm install
npm run dev -- --port 5199
```

Продакшен-сборка фронтенда: `cd frontend && npm run build`. Если существует `frontend/dist`,
бэкенд сам раздаёт его корнем (`http://127.0.0.1:8642/`) — одним процессом поднимается всё приложение.

---

## Настройки

Копия `backend/.env` (или корневой `.env`) перезаписывает дефолты:

```
SECRET_KEY=...                     # общий секрет JWT для FastAPI и Centrifugo
CENTRIFUGO_API_URL=http://127.0.0.1:3000/api
CENTRIFUGO_WS_URL=ws://127.0.0.1:3000/connection/websocket
CENTRIFUGO_API_KEY=...
DATABASE_URL=sqlite+aiosqlite:////abs/path/chat.db
SEED_DEMO_DATA=true
```

Фронтенд берёт адрес API из `frontend/.env` (`VITE_API_URL`), по умолчанию
`http://127.0.0.1:8642` — см. `frontend/.env.example`.

> ⚠️ Секреты в репозитории — **демо-значения**. Для публичного деплоя поменяйте
> `SECRET_KEY` и `CENTRIFUGO_API_KEY` синхронно в `.env` и `centrifugo/config.json`,
> а `client.allowed_origins` замените с `*` на адрес вашего фронтенда.

---

## Структура

```
├── run.sh                  # up | down | status | logs | reset | test
├── centrifugo/config.json  # namespaces chat/pm/stat, JWT, API-ключ
├── backend/
│   ├── app/
│   │   ├── main.py         # приложение, CORS, обработка ошибок, раздача dist/
│   │   ├── config.py       # настройки (pydantic-settings)
│   │   ├── db.py           # engine/session, PRAGMA для SQLite
│   │   ├── models.py       # User, Chat, ChatMember, Message
│   │   ├── schemas.py      # pydantic-схемы запросов/ответов
│   │   ├── security.py     # bcrypt + JWT (access, connection, subscribe)
│   │   ├── services.py     # бизнес-логика: чаты, сообщения, presence, fan-out
│   │   ├── centrifugo.py   # клиент HTTP API Centrifugo + имена каналов
│   │   ├── seed.py         # демо-данные
│   │   └── routers/        # auth, users, chats, realtime, admin
│   └── tests/e2e_ws.py     # сквозная проверка REST + WebSocket
└── frontend/src/
    ├── lib/                # api, auth, realtime (Centrifugo), queries, emoji, format
    ├── components/         # ChatView, Sidebar, MessageList, Composer, EmojiPicker,
    │                       # Avatar, ProfileModal, NewGroupModal, ui
    └── pages/              # AuthPage, ChatLayout, admin/{Dashboard,Users,Chats,Messages}
```

### Основные эндпоинты

```
POST   /api/auth/register | /api/auth/login | /api/auth/logout
GET    /api/auth/me       PATCH /api/auth/me
GET    /api/chats                       POST /api/chats
GET    /api/chats/{id}    DELETE /api/chats/{id}     PUT /api/chats/{id}/mute
POST   /api/chats/{id}/members
GET    /api/chats/{id}/messages ?before_id&limit&q
POST   /api/chats/{id}/messages | /read | /typing
GET    /api/chats/{id}/readers
PATCH  /api/messages/{id} DELETE /api/messages/{id}
GET    /api/users ?q      POST /api/users/{id}/dialog
GET    /api/realtime/config   POST /api/realtime/subscribe | /heartbeat
GET    /api/admin/stats | /users | /chats | /messages
PATCH  /api/admin/users/{id} | /api/admin/chats/{id}
POST   /api/admin/broadcast   DELETE /api/admin/{users,chats}/{id}
```

Полная схема — Swagger на `/api/docs`.

---

## Тесты

```bash
./run.sh test        # или: cd backend && .venv/bin/python tests/e2e_ws.py
```

54 проверки: авторизация и права, доступ к чужим чатам и каналам, пагинация, поиск,
редактирование/удаление сообщений, личные чаты и группы, блокировки, рассылка,
и **фактическая доставка публикаций по WebSocket** (подключение, подписка токеном,
отказ в подписке без токена, «токен привязан к каналу», события message/typing/updated/deleted).

---

## Что упрощено намеренно

* SQLite вместо PostgreSQL; нет Alembic — схема создаётся `create_all` (для нового поля — пересоздать базу).
* Токен лежит в `localStorage`, refresh-токена нет (истёк — перелогин; WebSocket при этом переподключается сам и запрашивает новые subscription-токены).
* Presence «кто в сети» = активные подключения Centrifugo + heartbeat раз в 25 с; это демо, а не надёжный presence-сервис.
* Отправка файлов, реакции, ответы-цепочки, E2E-шифрование, пагинация админки — не реализованы.
