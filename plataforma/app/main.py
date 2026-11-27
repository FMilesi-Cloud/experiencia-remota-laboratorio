"""App FastAPI de la plataforma: login, turno (un usuario a la vez) y portal."""

from __future__ import annotations

import asyncio
import logging
import secrets
import time
import urllib.request
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Literal
from urllib.parse import urlparse

import httpx
from fastapi import FastAPI, HTTPException, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, RedirectResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from starlette.background import BackgroundTask
from websockets.asyncio.client import connect as ws_connect

from .archivos import listar, recolectar, ruta_segura
from .camara import TIPO as TIPO_MJPEG
from .camara import CamaraUSB
from .config import Settings
from .datos import Datos
from .guacamole import ErrorGuacamole, pedir_token
from .usuarios import NOMBRE_VALIDO, Usuarios

log = logging.getLogger(__name__)
STATIC = Path(__file__).parent / "static"
COOKIE = "sesion"
MAX_FALLOS, BLOQUEO_S = 5, 300
# Cabeceras de la telemetría que se pasan al navegador (incluida su propia CSP).
CABECERAS_TELEMETRIA = ("content-type", "content-disposition", "content-security-policy", "cache-control",
                        "last-modified", "etag")


@dataclass
class Sesion:
    usuario: str
    rol: str
    expira: float


@dataclass
class Turno:
    usuario: str
    latido: float
    tokens_guac: list[str] = field(default_factory=list)
    inicio: float = field(default_factory=time.time)
    docente: bool = False  # un docente no pierde el turno cuando empieza una reserva

    @property
    def carpeta(self) -> str:
        """Nombre de la carpeta de este turno dentro de los archivos del alumno."""
        return datetime.fromtimestamp(self.inicio).strftime("%Y-%m-%d_%H%M")


class Credenciales(BaseModel):
    usuario: str
    password: str


N_LLAVES, N_BOTONES = 4, 3  # 4 llaves (el CFW500 tiene 4 entradas digitales, DI1..DI4) y 3 botones


class NuevaReserva(BaseModel):
    usuario: str
    desde: float  # segundos epoch (el navegador convierte su hora local)
    hasta: float


def _hora(ts: float) -> str:
    return datetime.fromtimestamp(ts).strftime("%H:%M")


class CambioTablero(BaseModel):
    elemento: Literal["llaves", "botones", "potenciometro"]
    indice: int = 0
    valor: int | bool


def _origen(url: str) -> str:
    u = urlparse(url)
    return f"{u.scheme}://{u.netloc}" if u.scheme and u.netloc else ""


def crear_app(settings: Settings | None = None) -> FastAPI:
    s = settings or Settings()
    usuarios = Usuarios(s.base_datos)
    # Sesiones, turno, tablero y grabaciones en curso viven en la base: un reinicio no desloguea a nadie
    # ni le saca el turno a quien lo tenía (vuelve a tener turno_expira_s para dar señales).
    datos = Datos(s.base_datos)
    fallos: dict[str, tuple[int, float]] = {}
    guardado = datos.leer("turno")
    estado: dict[str, Turno | None] = {"turno": Turno(latido=time.monotonic(), **guardado) if guardado else None}
    # CSV de telemetría -> usuario que lo grabó (para pasarlo a sus archivos)
    grabaciones: dict[str, str] = datos.leer("grabaciones", {})
    tareas: set[asyncio.Task] = set()  # reintentos en segundo plano (referencia para que no los borre el GC)

    def revocar_tokens(tokens: list[str]) -> None:
        # Cerrar la sesión de Guacamole corta la conexión RDP del alumno que perdió el turno.
        for t in tokens:
            try:
                req = urllib.request.Request(f"{s.guacamole_url_interna.rstrip('/')}/api/tokens/{t}", method="DELETE")
                urllib.request.urlopen(req, timeout=5).close()
            except Exception as e:
                log.warning("No se pudo cerrar la sesión de Guacamole: %s", e)

    def guardar_turno() -> None:
        t = estado["turno"]
        datos.guardar("turno", t and {"usuario": t.usuario, "tokens_guac": t.tokens_guac, "inicio": t.inicio,
                                      "docente": t.docente})

    async def liberar_turno(motivo: str) -> None:
        turno = estado["turno"]
        if turno is None:
            return
        estado["turno"] = None
        guardar_turno()
        log.info("Turno de %s liberado: %s", turno.usuario, motivo)
        datos.registrar_turno(turno.usuario, turno.inicio, time.time(), motivo,
                              sorted(n for n, u in grabaciones.items() if u == turno.usuario))
        await asyncio.to_thread(revocar_tokens, turno.tokens_guac)
        await tablero_a_cero()
        await guardar_archivos(turno)

    # --- Archivos del alumno (ver archivos.py) ---

    async def guardar_archivos(turno: Turno) -> None:
        destino = s.carpeta_archivos / turno.usuario / turno.carpeta
        for nombre in [n for n, u in grabaciones.items() if u == turno.usuario]:
            await copiar_grabacion(nombre, destino / "telemetria")
            grabaciones.pop(nombre, None)
            datos.guardar("grabaciones", grabaciones)
        if not s.carpeta_documentos:
            return
        fallidos = await asyncio.to_thread(recolectar, s.carpeta_documentos, destino)
        if fallidos:
            # Abiertos todavía (la app sigue corriendo hasta que Windows cierra la sesión, ~1 min).
            tarea = asyncio.create_task(reintentar(fallidos, destino, time.time(), turno.usuario))
            tareas.add(tarea)
            tarea.add_done_callback(tareas.discard)

    async def reintentar(fallidos: list[Path], destino: Path, fin: float, usuario: str) -> None:
        for espera in (30, 60, 120):
            await asyncio.sleep(espera)
            fallidos = await asyncio.to_thread(recolectar, s.carpeta_documentos, destino, fin, fallidos)
            if not fallidos:
                return
        log.warning("No se pudieron guardar %d archivos de %s (siguen en uso): %s", len(fallidos), usuario, fallidos)

    async def copiar_grabacion(nombre: str, destino: Path) -> None:
        try:
            est = (await telemetria.get("/api/estado")).json()["grabacion"]
            if est["activa"] and est["nombre"] == nombre:
                await telemetria.post("/api/grabacion/detener")  # terminó el turno: se corta su grabación
            r = await telemetria.get(f"/api/grabaciones/{nombre}")
            r.raise_for_status()
            destino.mkdir(parents=True, exist_ok=True)
            (destino / nombre).write_bytes(r.content)
        except (httpx.HTTPError, KeyError, ValueError, OSError) as e:
            log.warning("No se pudo guardar la grabación %s: %s", nombre, e)

    def motivo_fin(t: Turno) -> str | None:
        """Por qué se tiene que terminar este turno, o None si sigue."""
        if time.monotonic() - t.latido >= s.turno_expira_s:
            return "sin señales del navegador"
        r = datos.reserva_en(time.time())
        if r and r["usuario"] != t.usuario and not t.docente:
            return "empezó otra reserva"
        return None

    def turno_vigente() -> Turno | None:
        t = estado["turno"]
        return t if t and motivo_fin(t) is None else None

    async def vigilar_turno() -> None:
        while True:
            await asyncio.sleep(5)
            if (t := estado["turno"]) and (m := motivo_fin(t)):
                await liberar_turno(m)

    @asynccontextmanager
    async def ciclo_de_vida(app: FastAPI):
        tarea = asyncio.create_task(vigilar_turno())
        try:
            yield
        finally:
            tarea.cancel()
            await telemetria.aclose()
            await camara.aclose()
            if webcam:
                await asyncio.to_thread(webcam.cerrar)

    app = FastAPI(lifespan=ciclo_de_vida, docs_url=None, redoc_url=None, openapi_url=None)
    telemetria = httpx.AsyncClient(base_url=s.telemetria_url_interna.rstrip("/") or "http://invalido", timeout=10)
    # El video llega sin pausa; si la cámara deja de mandar 30 s, se corta.
    camara = httpx.AsyncClient(timeout=httpx.Timeout(10, read=30))
    webcam = (CamaraUSB(s.camara_usb, s.camara_ancho, s.camara_alto, s.camara_fps)
              if s.camara_usb is not None else None)

    # La cámara pasa por /camara (mismo origen): el navegador nunca habla con ella.
    csp = (f"default-src 'self'; connect-src 'self'; frame-src 'self' {_origen(s.guacamole_url_publica)}; "
           f"img-src 'self' data:; frame-ancestors 'none'; form-action 'self'")

    @app.middleware("http")
    async def seguridad(request: Request, call_next):
        # CSRF: ninguna página de otro sitio puede disparar POST con la cookie del alumno.
        if request.method not in ("GET", "HEAD"):
            origen = request.headers.get("origin")
            if origen is not None and urlparse(origen).netloc != request.headers.get("host") \
                    and origen not in s.origenes_permitidos:
                return Response("origen no permitido", status_code=403)
        resp = await call_next(request)
        resp.headers["X-Content-Type-Options"] = "nosniff"
        resp.headers["Referrer-Policy"] = "no-referrer"
        resp.headers.setdefault("Content-Security-Policy", csp)  # la telemetría trae la suya
        # Sin esto Chrome cachea el portal por su cuenta y sigue usando la CSP/JS viejos tras una actualización.
        resp.headers.setdefault("Cache-Control", "no-cache")
        return resp

    def sesion_actual(request: Request) -> Sesion:
        ses = datos.sesion(request.cookies.get(COOKIE, ""))
        if ses is None:
            raise HTTPException(401, "iniciá sesión")
        return Sesion(*ses)

    def info_turno(ses: Sesion) -> dict:
        t = turno_vigente()
        ahora = time.time()
        r = datos.reserva_en(ahora)
        mio = t is not None and t.usuario == ses.usuario
        return {"libre": t is None, "mio": mio,
                # El alumno no necesita saber quién tiene el banco; el docente sí.
                "ocupado_por": t.usuario if t and ses.rol == "docente" else None,
                "reserva": r and {"hasta": r["hasta"], "mia": r["usuario"] == ses.usuario},
                # Hasta cuándo puede seguir: a esa hora empieza la reserva de otro.
                "corte": datos.proxima_ajena(ses.usuario, ahora) if mio and not t.docente else None}

    @app.post("/api/login")
    def login(cred: Credenciales, response: Response):
        n, hasta = fallos.get(cred.usuario, (0, 0.0))
        if hasta > time.time():
            raise HTTPException(429, "Demasiados intentos. Probá de nuevo en unos minutos.")
        rol = usuarios.verificar(cred.usuario, cred.password)
        if rol is None:
            n += 1
            fallos[cred.usuario] = (0, time.time() + BLOQUEO_S) if n >= MAX_FALLOS else (n, 0.0)
            raise HTTPException(401, "Usuario o contraseña incorrectos")
        fallos.pop(cred.usuario, None)
        token = secrets.token_urlsafe(32)
        dur = int(s.duracion_sesion_h * 3600)
        datos.crear_sesion(token, cred.usuario, rol, time.time() + dur)
        response.set_cookie(COOKIE, token, max_age=dur, httponly=True, samesite="strict", secure=s.cookie_segura)
        return {"ok": True}

    @app.post("/api/logout")
    async def logout(request: Request, response: Response):
        ses = datos.borrar_sesion(request.cookies.get(COOKIE, ""))
        if ses and (t := estado["turno"]) and t.usuario == ses[0]:
            await liberar_turno("cerró sesión")
        response.delete_cookie(COOKIE)
        return {"ok": True}

    @app.get("/api/yo")
    def yo(request: Request):
        ses = sesion_actual(request)
        return {"usuario": ses.usuario, "rol": ses.rol, "apps": [a.nombre for a in s.apps],
                "telemetria_url": "telemetria/" if s.telemetria_url_interna else "", "camara_url": "camara" if s.camara_url or webcam else "",
                "turno": info_turno(ses), "turno_expira_s": s.turno_expira_s}

    @app.post("/api/turno/tomar")
    async def tomar(request: Request, forzar: bool = False):
        ses = sesion_actual(request)
        if (viejo := estado["turno"]) and (m := motivo_fin(viejo)):
            await liberar_turno(m)  # vencido pero el vigilante todavía no pasó: cerrarlo bien (archivos, historial)
        r = datos.reserva_en(time.time())
        if r and r["usuario"] != ses.usuario and ses.rol != "docente":
            raise HTTPException(409, f"El banco está reservado hasta las {_hora(r['hasta'])}.")
        t = turno_vigente()
        if t and t.usuario != ses.usuario:
            if not (forzar and ses.rol == "docente"):
                raise HTTPException(409, "El banco está en uso. Esperá a que se libere.")
            await liberar_turno(f"lo tomó el docente {ses.usuario}")
            t = None
        if t is None:
            estado["turno"] = Turno(ses.usuario, time.monotonic(), docente=ses.rol == "docente")
            guardar_turno()
            if s.carpeta_documentos and not tareas:
                # Restos sin dueño (p. ej. se reinició el servidor en medio de un turno): que no los vea el nuevo.
                await asyncio.to_thread(recolectar, s.carpeta_documentos,
                                        s.carpeta_archivos / "_sin_asignar" / estado["turno"].carpeta)
            log.info("Turno tomado por %s", ses.usuario)
        else:
            t.latido = time.monotonic()
        return info_turno(ses)

    @app.post("/api/turno/latido")
    def latido(request: Request):
        ses = sesion_actual(request)
        t = turno_vigente()
        if t is None or t.usuario != ses.usuario:
            raise HTTPException(409, "Ya no tenés el turno.")
        t.latido = time.monotonic()
        return info_turno(ses)

    @app.post("/api/turno/liberar")
    async def liberar(request: Request):
        ses = sesion_actual(request)
        if (t := estado["turno"]) and (t.usuario == ses.usuario or ses.rol == "docente"):
            await liberar_turno(f"liberado por {ses.usuario}")
        return info_turno(ses)

    @app.post("/api/apps/{indice}/abrir")
    async def abrir_app(indice: int, request: Request):
        ses = sesion_actual(request)
        t = turno_vigente()
        if t is None or t.usuario != ses.usuario:
            raise HTTPException(409, "Primero tomá el turno.")
        if not 0 <= indice < len(s.apps):
            raise HTTPException(404, "no existe")
        try:
            token = await asyncio.to_thread(pedir_token, s, ses.usuario, s.apps[indice])
        except ErrorGuacamole as e:
            log.error("%s", e)
            raise HTTPException(502, "No se pudo abrir la aplicación. Avisale al docente.") from e
        t.tokens_guac.append(token)
        guardar_turno()
        return {"url": f"{s.guacamole_url_publica.rstrip('/')}/#/?token={token}"}

    def puede_operar(ses: Sesion) -> bool:
        # Opera el banco (tablero, grabar) quien tiene el turno; los demás solo miran. El docente siempre.
        t = turno_vigente()
        return ses.rol == "docente" or (t is not None and t.usuario == ses.usuario)

    # --- Gemelo digital del tablero ---
    # ponytail: solo estado en memoria (modo simulado). Cuando se defina el hardware (relés/entradas),
    # el cambio se manda acá a un "driver"; ver CONTEXTO.md por las condiciones de seguridad.
    tablero = {"llaves": [False] * N_LLAVES, "botones": [False] * N_BOTONES, "potenciometro": 0, "simulado": True}
    if estado["turno"] and (previo := datos.leer("tablero")):
        # Solo si sigue el turno: sin turno el tablero arranca en cero (seguridad).
        if len(previo.get("llaves", [])) == N_LLAVES and len(previo.get("botones", [])) == N_BOTONES:
            tablero.update(llaves=previo["llaves"], botones=previo["botones"], potenciometro=previo["potenciometro"])

    def guardar_tablero() -> None:
        datos.guardar("tablero", {k: tablero[k] for k in ("llaves", "botones", "potenciometro")})

    async def referencia_al_simulador(porcentaje: int) -> None:
        # Con el simulador de la telemetría, el potenciómetro fija la velocidad del motor simulado.
        # Con el Arduino real ese endpoint no existe (404) y no pasa nada.
        try:
            await telemetria.post("/api/simulador/referencia", json={"porcentaje": porcentaje})
        except httpx.HTTPError as e:
            log.warning("No se pudo mandar la referencia al simulador: %s", e)

    async def tablero_a_cero() -> None:
        # Seguridad: al terminar un turno (botón, turno_expira_s sin señales del navegador, o lo toma un docente) el motor se detiene y
        # el siguiente arranca desde un estado conocido. También cubre que se corte la conexión del alumno.
        tablero.update(llaves=[False] * N_LLAVES, botones=[False] * N_BOTONES, potenciometro=0)
        guardar_tablero()
        if s.telemetria_url_interna:
            await referencia_al_simulador(0)

    @app.get("/api/tablero")
    def ver_tablero(request: Request):
        ses = sesion_actual(request)
        return tablero | {"puede_operar": puede_operar(ses)}

    @app.post("/api/tablero")
    async def cambiar_tablero(cambio: CambioTablero, request: Request):
        ses = sesion_actual(request)
        if not puede_operar(ses):
            raise HTTPException(403, "Solo quien tiene el turno (o un docente) puede operar el tablero.")
        if cambio.elemento == "potenciometro":
            tablero["potenciometro"] = max(0, min(100, int(cambio.valor)))
            if s.telemetria_url_interna:
                await referencia_al_simulador(tablero["potenciometro"])
        else:
            lista = tablero[cambio.elemento]
            if not 0 <= cambio.indice < len(lista):
                raise HTTPException(404, "no existe")
            lista[cambio.indice] = bool(cambio.valor)
        guardar_tablero()
        # El potenciómetro manda ~10 cambios por segundo al arrastrarlo: no llenar el log.
        (log.debug if cambio.elemento == "potenciometro" else log.info)(
            "Tablero: %s[%s] = %s (por %s)", cambio.elemento, cambio.indice, cambio.valor, ses.usuario)
        return tablero | {"puede_operar": True}

    def carpeta_de(ses: Sesion, usuario: str | None) -> Path:
        # Cada uno ve lo suyo; el docente puede ver los de cualquier alumno.
        if usuario and usuario != ses.usuario:
            if ses.rol != "docente" or not NOMBRE_VALIDO.fullmatch(usuario):
                raise HTTPException(403, "Solo podés ver tus archivos.")
            return s.carpeta_archivos / usuario
        return s.carpeta_archivos / ses.usuario

    @app.get("/api/archivos")
    def mis_archivos(request: Request, usuario: str | None = None):
        ses = sesion_actual(request)
        r = {"usuario": usuario or ses.usuario, "archivos": listar(carpeta_de(ses, usuario))}
        if ses.rol == "docente" and s.carpeta_archivos.is_dir():
            r["usuarios"] = sorted(p.name for p in s.carpeta_archivos.iterdir() if p.is_dir())
        return r

    @app.get("/api/archivos/{ruta:path}")
    def descargar_archivo(ruta: str, request: Request, usuario: str | None = None):
        ses = sesion_actual(request)
        try:
            p = ruta_segura(carpeta_de(ses, usuario), ruta)
        except FileNotFoundError as e:
            raise HTTPException(404, "no encontrado") from e
        return FileResponse(p, filename=p.name)

    # --- Historial y reservas de turnos ---

    @app.get("/api/historial")
    def ver_historial(request: Request, usuario: str | None = None):
        ses = sesion_actual(request)
        # El alumno ve sus turnos; el docente los de todos (o de uno).
        return {"turnos": datos.historial(usuario if ses.rol == "docente" else ses.usuario)}

    @app.get("/api/reservas")
    def ver_reservas(request: Request):
        ses = sesion_actual(request)
        docente = ses.rol == "docente"
        # El alumno ve cuándo está reservado el banco, pero no por quién.
        r = {"reservas": [x | {"mia": x["usuario"] == ses.usuario,
                               "usuario": x["usuario"] if docente or x["usuario"] == ses.usuario else None}
                          for x in datos.reservas(time.time())]}
        if docente:
            r["usuarios"] = [n for n, _, activo in usuarios.listar() if activo]
        return r

    def solo_docente(request: Request) -> Sesion:
        ses = sesion_actual(request)
        if ses.rol != "docente":
            raise HTTPException(403, "Solo un docente puede manejar las reservas.")
        return ses

    @app.post("/api/reservas")
    def reservar(nueva: NuevaReserva, request: Request):
        ses = solo_docente(request)
        if nueva.usuario not in [n for n, _, activo in usuarios.listar() if activo]:
            raise HTTPException(404, "No existe ese usuario.")
        try:
            id_ = datos.reservar(nueva.usuario, nueva.desde, nueva.hasta)
        except ValueError as e:
            raise HTTPException(409, str(e)) from e
        log.info("Reserva %d para %s (%s a %s), por %s", id_, nueva.usuario, _hora(nueva.desde), _hora(nueva.hasta),
                 ses.usuario)
        return {"id": id_}

    @app.delete("/api/reservas/{id_}")
    def borrar_reserva(id_: int, request: Request):
        solo_docente(request)
        if not datos.borrar_reserva(id_):
            raise HTTPException(404, "no existe")
        return {"ok": True}

    # --- Cámara ---
    # Sin login, a pedido (2026-11-27): /camara la ve cualquiera que llegue a la plataforma. Desde Internet la cubre
    # Cloudflare Access; en la red local, cualquiera que sepa la dirección. Para volver a exigirlo: sesion_actual(request).
    # ponytail: una conexión a la cámara por cada espectador. Las cámaras admiten pocas (4-10): si hay muchos
    # mirando a la vez, repartir un solo stream entre todos.

    @app.get("/camara")
    async def ver_camara():
        if webcam:  # webcam USB en esta PC: una sola captura para todos
            return StreamingResponse(webcam.transmitir(), media_type=TIPO_MJPEG)
        if not s.camara_url:
            raise HTTPException(404, "cámara no configurada")
        try:
            r = await camara.send(camara.build_request("GET", s.camara_url), stream=True)
        except httpx.HTTPError as e:
            log.error("La cámara no responde: %s", e)
            raise HTTPException(502, "La cámara no está disponible.") from e
        if r.status_code != 200:
            await r.aclose()
            log.error("La cámara respondió %s", r.status_code)
            raise HTTPException(502, "La cámara no está disponible.")
        # MJPEG (multipart/x-mixed-replace) o una foto suelta: se pasa tal cual, con su tipo.
        return StreamingResponse(r.aiter_raw(), media_type=r.headers.get("content-type", "image/jpeg"),
                                 background=BackgroundTask(r.aclose))

    # --- Telemetría detrás del login ---
    # ponytail: proxy mínimo (respuestas en memoria). Alcanza para la página y CSVs chicos;
    # pasar a streaming si las grabaciones llegan a decenas de MB.

    @app.get("/telemetria")
    def telemetria_sin_barra():
        return RedirectResponse("telemetria/")  # las rutas de la telemetría son relativas a /telemetria/

    @app.api_route("/telemetria/{ruta:path}", methods=["GET", "POST"])
    async def telemetria_http(ruta: str, request: Request):
        ses = sesion_actual(request)
        if not s.telemetria_url_interna:
            raise HTTPException(404, "telemetría no configurada")
        if request.method == "POST" and not puede_operar(ses):
            raise HTTPException(403, "Solo quien tiene el turno (o un docente) puede grabar.")
        try:
            # Sin cookies ni Origin: la plataforma ya validó al usuario y el origen.
            r = await telemetria.request(request.method, "/" + ruta, params=request.query_params,
                                         content=await request.body())
        except httpx.HTTPError as e:
            log.error("Telemetría no responde: %s", e)
            raise HTTPException(502, "La telemetría no está disponible.") from e
        if ruta == "api/grabacion/iniciar" and r.status_code == 200:
            grabaciones[r.json()["nombre"]] = ses.usuario  # al terminar su turno va a sus archivos
            datos.guardar("grabaciones", grabaciones)
        return Response(r.content, r.status_code,
                        {k: v for k, v in r.headers.items() if k.lower() in CABECERAS_TELEMETRIA})

    @app.websocket("/telemetria/ws")
    async def telemetria_ws(websocket: WebSocket):
        ses = datos.sesion(websocket.cookies.get(COOKIE, ""))
        origen = websocket.headers.get("origin")
        if (ses is None or not s.telemetria_url_interna
                or (origen and urlparse(origen).netloc != websocket.headers.get("host")
                    and origen not in s.origenes_permitidos)):
            await websocket.close(code=1008)
            return
        url = "ws" + s.telemetria_url_interna.rstrip("/").removeprefix("http") + "/ws"
        try:
            arriba = await ws_connect(url)
        except Exception as e:
            log.error("WebSocket de telemetría no responde: %s", e)
            await websocket.close(code=1011)
            return
        await websocket.accept()

        async def bajar():
            async for msg in arriba:
                await websocket.send_text(msg)

        async def subir():
            # El cliente no manda nada útil; solo detectamos que se fue.
            while True:
                await websocket.receive_text()

        tareas = [asyncio.create_task(bajar()), asyncio.create_task(subir())]
        try:
            terminadas, _ = await asyncio.wait(tareas, return_when=asyncio.FIRST_COMPLETED)
            for t in terminadas:
                t.exception()  # desconexiones normales; consumirlas evita warnings
        finally:
            for t in tareas:
                t.cancel()
            await arriba.close()
            try:
                await websocket.close()
            except (RuntimeError, WebSocketDisconnect):
                pass  # ya estaba cerrado (el navegador se fue): según la versión de Starlette es una u otra

    app.mount("/", StaticFiles(directory=STATIC, html=True), name="static")
    return app
