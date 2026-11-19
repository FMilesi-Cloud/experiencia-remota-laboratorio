"""App FastAPI: API, WebSocket y archivos estáticos."""

from __future__ import annotations

import asyncio
import logging
import threading
from contextlib import asynccontextmanager
from pathlib import Path
from urllib.parse import urlparse

from fastapi import FastAPI, HTTPException, Request, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from .config import Settings
from .hub import Hub
from .recorder import ErrorGrabacion, Grabador
from .sources import FuenteSerie, FuenteSimulada

log = logging.getLogger(__name__)
STATIC = Path(__file__).parent / "static"


class Referencia(BaseModel):
    porcentaje: float = Field(ge=0, le=100)


def crear_app(settings: Settings | None = None) -> FastAPI:
    s = settings or Settings()
    grabador = Grabador(s.carpeta_grabaciones, s.max_grabacion_s, s.formato_csv)
    hub = Hub(s, grabador)

    @asynccontextmanager
    async def ciclo_de_vida(app: FastAPI):
        loop = asyncio.get_running_loop()

        # Las fuentes corren en otro hilo; esto pasa cada evento al event loop sin condiciones de carrera.
        def al_recibir_linea(linea: str) -> None:
            loop.call_soon_threadsafe(hub.recibir_linea, linea)

        def al_cambiar_enlace(estado: str) -> None:
            loop.call_soon_threadsafe(hub.cambiar_enlace, estado)

        if s.fuente == "serial":
            fuente = FuenteSerie(s.puerto_serie, s.baudios, al_recibir_linea, al_cambiar_enlace)
        else:
            fuente = FuenteSimulada(s.simulador_hz, al_recibir_linea, al_cambiar_enlace, s.simulador_rampa_s)
        app.state.fuente = fuente

        detener = threading.Event()
        hilo = threading.Thread(target=fuente.correr, args=(detener,), name="fuente", daemon=True)
        hilo.start()
        tarea_estado = asyncio.create_task(hub.bucle_estado())
        log.info("Fuente: %s", s.fuente)
        try:
            yield
        finally:
            detener.set()
            tarea_estado.cancel()
            hilo.join(timeout=3)
            grabador.detener("apagado del servidor")

    # Sin /docs ni /openapi.json: no hace falta exponer la API documentada.
    app = FastAPI(lifespan=ciclo_de_vida, docs_url=None, redoc_url=None, openapi_url=None)
    app.state.hub = hub
    marcos_padre = " ".join(s.embeber_en) or "'none'"

    @app.middleware("http")
    async def cabeceras_seguridad(request: Request, call_next):
        resp = await call_next(request)
        resp.headers["X-Content-Type-Options"] = "nosniff"
        resp.headers["Referrer-Policy"] = "no-referrer"
        resp.headers["Content-Security-Policy"] = (
            "default-src 'self'; connect-src 'self'; img-src 'self' data:; "
            f"frame-ancestors {marcos_padre}"
        )
        return resp

    def _origen_valido(origen: str | None, host: str | None) -> bool:
        # Evita que una página de otro sitio abierta en el navegador del alumno se conecte al WebSocket.
        if origen is None:
            return True  # clientes que no son navegadores (scripts, tests)
        return urlparse(origen).netloc == host or origen in s.origenes_permitidos

    @app.get("/api/estado")
    def estado():
        return hub.estado()

    @app.post("/api/grabacion/iniciar")
    def iniciar_grabacion(request: Request):
        _validar_origen_http(request)
        try:
            nombre = grabador.iniciar(hub.encabezado)
        except ErrorGrabacion as e:
            raise HTTPException(409, str(e)) from e
        hub.notificar_estado()
        return {"nombre": nombre}

    @app.post("/api/grabacion/detener")
    def detener_grabacion(request: Request):
        _validar_origen_http(request)
        nombre = grabador.detener()
        hub.notificar_estado()
        return {"nombre": nombre}

    @app.post("/api/simulador/referencia")
    def referencia_simulador(r: Referencia, request: Request):
        # Solo el simulador: el potenciómetro del tablero digital fija la velocidad del motor simulado.
        # Con el Arduino real no existe (la app nunca le escribe al Arduino).
        _validar_origen_http(request)
        fuente = getattr(request.app.state, "fuente", None)
        if not isinstance(fuente, FuenteSimulada):
            raise HTTPException(404, "solo disponible con el simulador")
        fuente.referencia = r.porcentaje / 100
        return {"porcentaje": r.porcentaje}

    @app.get("/api/grabaciones")
    def listar_grabaciones():
        return grabador.listar()

    @app.get("/api/grabaciones/{nombre}")
    def descargar(nombre: str):
        try:
            ruta = grabador.ruta_segura(nombre)
        except ErrorGrabacion as e:
            raise HTTPException(404, "no encontrada") from e
        return FileResponse(ruta, media_type="text/csv", filename=nombre)

    def _validar_origen_http(request: Request) -> None:
        # Protección CSRF básica para las acciones que cambian estado.
        if not _origen_valido(request.headers.get("origin"), request.headers.get("host")):
            raise HTTPException(403, "origen no permitido")

    @app.websocket("/ws")
    async def ws(websocket: WebSocket):
        if not _origen_valido(websocket.headers.get("origin"), websocket.headers.get("host")):
            await websocket.close(code=1008)
            return
        cola = hub.registrar()
        if cola is None:
            await websocket.close(code=1013)  # "intentá más tarde": demasiados clientes
            return
        await websocket.accept()

        async def enviar():
            while True:
                await websocket.send_json(await cola.get())

        async def recibir():
            # No esperamos mensajes del cliente; esto solo detecta la desconexión.
            while True:
                await websocket.receive_text()

        tareas = [asyncio.create_task(enviar()), asyncio.create_task(recibir())]
        try:
            terminadas, _ = await asyncio.wait(tareas, return_when=asyncio.FIRST_COMPLETED)
            for t in terminadas:
                e = t.exception()  # consumirla evita el warning "exception was never retrieved"
                if e and not isinstance(e, WebSocketDisconnect):
                    log.warning("WebSocket cerrado por error: %r", e)
        finally:
            for t in tareas:
                t.cancel()
            hub.desregistrar(cola)

    app.mount("/", StaticFiles(directory=STATIC, html=True), name="static")
    return app
