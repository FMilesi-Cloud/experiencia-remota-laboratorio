"""La telemetría servida a través de la plataforma: login, permisos para grabar y WebSocket."""

import socket
import threading
import time

import uvicorn
from fastapi import FastAPI, Response, WebSocket, WebSocketDisconnect
from fastapi.testclient import TestClient

from app import main
from app.config import Settings
from app.usuarios import Usuarios


RECIBIDO = {}


def _telemetria_falsa() -> str:
    t = FastAPI()

    @t.post("/api/simulador/referencia")
    def referencia(datos: dict):
        RECIBIDO["referencia"] = datos["porcentaje"]
        return datos

    @t.get("/")
    def index():
        return Response("<h1>telemetria</h1>", media_type="text/html",
                        headers={"Content-Security-Policy": "frame-ancestors 'self'"})

    @t.post("/api/grabacion/iniciar")
    def grabar():
        RECIBIDO["grabando"] = True
        return {"nombre": "sesion.csv"}

    @t.post("/api/grabacion/detener")
    def detener():
        RECIBIDO["grabando"] = False
        return {"nombre": "sesion.csv"}

    @t.get("/api/estado")
    def estado():
        return {"grabacion": {"activa": RECIBIDO.get("grabando", False), "nombre": "sesion.csv"}}

    @t.get("/api/grabaciones/sesion.csv")
    def csv():
        return Response("t;velocidad\n0;1450\n", media_type="text/csv")

    @t.websocket("/ws")
    async def ws(w: WebSocket):
        await w.accept()
        await w.send_text('{"tipo": "muestra"}')
        try:
            await w.receive_text()
        except WebSocketDisconnect:
            pass  # el cliente se fue: normal al terminar el test

    with socket.socket() as sk:
        sk.bind(("127.0.0.1", 0))
        puerto = sk.getsockname()[1]
    srv = uvicorn.Server(uvicorn.Config(t, host="127.0.0.1", port=puerto, log_level="warning"))
    threading.Thread(target=srv.run, daemon=True).start()
    while not srv.started:
        time.sleep(0.05)
    return f"http://127.0.0.1:{puerto}"


def test_telemetria_detras_del_login(tmp_path):
    s = Settings(_env_file=None, base_datos=tmp_path / "t.db", guacamole_clave="00" * 16,
                 telemetria_url_interna=_telemetria_falsa(), carpeta_archivos=tmp_path / "archivos")
    us = Usuarios(s.base_datos)
    us.guardar("ana", "contraseña-ana", "alumno")
    us.guardar("beto", "contraseña-beto", "alumno")
    app = main.crear_app(s)

    with TestClient(app) as ana, TestClient(app) as beto:
        assert ana.get("/telemetria/").status_code == 401
        for c, u in ((ana, "ana"), (beto, "beto")):
            c.post("/api/login", json={"usuario": u, "password": f"contraseña-{u}"})

        r = ana.get("/telemetria/")
        assert r.status_code == 200 and "telemetria" in r.text
        # La CSP es la de la telemetría (permite verse dentro del portal), no la del portal.
        assert r.headers["content-security-policy"] == "frame-ancestors 'self'"

        # Grabar solo con el turno.
        assert ana.post("/telemetria/api/grabacion/iniciar").status_code == 403
        ana.post("/api/turno/tomar")
        assert ana.post("/telemetria/api/grabacion/iniciar").json() == {"nombre": "sesion.csv"}
        assert beto.post("/telemetria/api/grabacion/iniciar").status_code == 403

        # El potenciómetro del tablero le fija la velocidad al simulador.
        ana.post("/api/tablero", json={"elemento": "potenciometro", "valor": 70})
        assert RECIBIDO["referencia"] == 70

        # Al terminar el turno, la grabación que hizo Ana se corta y pasa a sus archivos.
        ana.post("/api/turno/liberar")
        assert RECIBIDO["grabando"] is False
        assert RECIBIDO["referencia"] == 0  # el motor se detiene al terminar el turno
        rutas = [a["ruta"] for a in ana.get("/api/archivos").json()["archivos"]]
        assert len(rutas) == 1 and rutas[0].endswith("/telemetria/sesion.csv")
        assert "1450" in ana.get(f"/api/archivos/{rutas[0]}").text

        # Datos en vivo por WebSocket, también con login.
        with beto.websocket_connect("/telemetria/ws") as ws:
            assert ws.receive_json() == {"tipo": "muestra"}

    with TestClient(app) as anonimo:
        try:
            with anonimo.websocket_connect("/telemetria/ws") as ws:
                ws.receive_text()
            raise AssertionError("debería haber rechazado el WebSocket sin sesión")
        except Exception as e:
            assert "1008" in repr(e) or "WebSocketDisconnect" in type(e).__name__
