import logging
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.orm import Session

from . import __version__
from .api import auth, care, practice
from .config import get_settings
from .db import get_db
from .ml.predictor import get_predictor
from .worker import Worker

settings = get_settings()


@asynccontextmanager
async def lifespan(app: FastAPI):
    if get_predictor() is None:
        logging.getLogger("medislot").warning("No trained model found. Run: python -m medislot.ml.train")
    worker = Worker()
    if settings.worker_enabled:
        worker.start()
    yield
    worker.stopping.set()


app = FastAPI(title="MediSlot API", version=__version__, lifespan=lifespan,
              docs_url=None if settings.is_production else "/docs", redoc_url=None,
              openapi_url=None if settings.is_production else "/openapi.json")
app.add_middleware(CORSMiddleware, allow_origins=settings.origins, allow_methods=["*"],
                   allow_headers=["Authorization", "Content-Type"], max_age=600)


@app.middleware("http")
async def protective_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Cache-Control"] = "no-store"
    if settings.is_production:
        response.headers["Strict-Transport-Security"] = "max-age=31536000"
    return response


@app.get("/health", tags=["system"])
def health(db: Session = Depends(get_db)):
    db.execute(text("select 1"))
    return {"status": "ok", "model": get_predictor() is not None}


for module in (auth, care, practice):
    app.include_router(module.router, prefix="/api")
