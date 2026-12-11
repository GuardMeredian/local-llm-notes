"""FastAPI application entrypoint.

Run:
    uvicorn app.main:app --reload --port 8000
"""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, JSONResponse

from . import centrifugo
from .config import PROJECT_DIR, settings
from .db import SessionLocal, init_models
from .routers import admin, auth, chats, realtime, users
from .seed import seed_if_empty

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)-7s %(name)s: %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger("chat.app")


@asynccontextmanager
async def lifespan(_app: FastAPI):
    await init_models()
    async with SessionLocal() as session:
        if settings.seed_demo_data and await seed_if_empty(session):
            log.info("Демо-данные загружены: 5 пользователей, общий чат, диалоги")
    log.info("REST     : http://127.0.0.1:8000/api/docs")
    log.info("Centrifugo: %s", settings.centrifugo_api_url)
    yield
    await centrifugo.close_client()


app = FastAPI(
    title=settings.app_name,
    version="1.0.0",
    lifespan=lifespan,
    docs_url="/api/docs",
    openapi_url="/api/openapi.json",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(LookupError)
async def _lookup(_r: Request, exc: LookupError) -> JSONResponse:
    return JSONResponse({"detail": str(exc) or "Не найдено"}, status_code=404)


@app.exception_handler(PermissionError)
async def _permission(_r: Request, exc: PermissionError) -> JSONResponse:
    return JSONResponse({"detail": str(exc) or "Нет доступа"}, status_code=403)


@app.exception_handler(Exception)
async def _unhandled(_r: Request, exc: Exception) -> JSONResponse:
    """Never hand a bare HTML 500 to the SPA; log the stack for the developer."""
    log.exception("unhandled error: %s", exc)
    detail = f"{type(exc).__name__}: {exc}" if settings.debug else "Внутренняя ошибка сервера"
    return JSONResponse({"detail": detail}, status_code=500)


for router in (auth.router, users.router, chats.router, realtime.router, admin.router):
    app.include_router(router)


@app.get("/api/health", tags=["meta"])
async def health() -> dict:
    return {
        "status": "ok",
        "app": settings.app_name,
        "centrifugo_api": settings.centrifugo_api_url,
    }


@app.get("/api/public-config", tags=["meta"])
async def public_config() -> dict:
    """Bits the SPA needs without hardcoding them."""
    return {"ws_url": settings.centrifugo_ws_url, "app_name": settings.app_name}


# ------------------------------------------------------------------ frontend
DIST = PROJECT_DIR / "frontend" / "dist"

if DIST.exists():
    from fastapi.responses import FileResponse

    DIST_ROOT = DIST.resolve()

    @app.get("/{full_path:path}", include_in_schema=False)
    async def spa(full_path: str):
        """Отдаём собранный SPA: сначала реальный файл, иначе index.html —
        так deep-link вида /c/12 переживает перезагрузку страницы."""
        candidate = (DIST_ROOT / full_path).resolve()
        if full_path and candidate.is_file() and candidate.is_relative_to(DIST_ROOT):
            return FileResponse(candidate)
        return FileResponse(DIST_ROOT / "index.html")

else:  # pragma: no cover — dev convenience when the SPA is not built yet

    @app.get("/", response_class=HTMLResponse)
    async def index_placeholder() -> str:
        return (
            f"<html lang='ru'><body style='font-family:system-ui;background:#0b1020;color:#e6ecff;"
            f"display:grid;place-items:center;height:100vh;margin:0'>"
            f"<div style='text-align:center'>"
            f"<h1>{settings.app_name}</h1>"
            f"<p>Backend работает. SPA ещё не собрана: <code>cd frontend &amp;&amp; npm run build</code>.</p>"
            f"<p><a style='color:#7aa2ff' href='/api/docs'>API / Swagger →</a></p>"
            f"</div></body></html>"
        )
