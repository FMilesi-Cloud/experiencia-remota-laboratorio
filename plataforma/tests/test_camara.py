import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from fastapi.testclient import TestClient

from app import main
from app.usuarios import Usuarios
from tests.test_plataforma import _settings

FOTO = b"\xff\xd8 foto \xff\xd9"


class CamaraFalsa(BaseHTTPRequestHandler):
    """Como una cámara IP: MJPEG con autenticación básica (2 cuadros y corta, para que el test termine)."""

    def do_GET(self):
        if self.headers.get("Authorization") != "Basic dXN1OmNsYXZl":  # usu:clave
            self.send_response(401)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=cuadro")
        self.end_headers()
        for _ in range(2):
            self.wfile.write(b"--cuadro\r\nContent-Type: image/jpeg\r\n\r\n" + FOTO + b"\r\n")

    def log_message(self, *a):
        pass


def test_camara_detras_del_login(tmp_path):
    srv = ThreadingHTTPServer(("127.0.0.1", 0), CamaraFalsa)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    puerto = srv.server_address[1]
    try:
        Usuarios(tmp_path / "t.db").guardar("ana", "contraseña-ana", "alumno")
        s = _settings(tmp_path, camara_url=f"http://usu:clave@127.0.0.1:{puerto}/video.mjpg")
        with TestClient(main.crear_app(s)) as c:
            assert c.get("/camara").status_code == 401  # sin login no se ve
            c.post("/api/login", json={"usuario": "ana", "password": "contraseña-ana"})
            assert c.get("/api/yo").json()["camara_url"] == "camara"  # el navegador no recibe la URL real
            r = c.get("/camara")
            assert r.status_code == 200 and r.headers["content-type"].startswith("multipart/x-mixed-replace")
            assert r.content.count(FOTO) == 2
            assert "127.0.0.1:" + str(puerto) not in r.headers.get("content-security-policy", "")

        # Clave equivocada o cámara apagada: 502, sin colgarse.
        s = _settings(tmp_path, camara_url=f"http://usu:mala@127.0.0.1:{puerto}/video.mjpg")
        with TestClient(main.crear_app(s)) as c:
            c.post("/api/login", json={"usuario": "ana", "password": "contraseña-ana"})
            assert c.get("/camara").status_code == 502
    finally:
        srv.shutdown()
    with TestClient(main.crear_app(s)) as c:
        c.post("/api/login", json={"usuario": "ana", "password": "contraseña-ana"})
        assert c.get("/camara").status_code == 502

    s = _settings(tmp_path)
    with TestClient(main.crear_app(s)) as c:
        c.post("/api/login", json={"usuario": "ana", "password": "contraseña-ana"})
        assert c.get("/camara").status_code == 404 and c.get("/api/yo").json()["camara_url"] == ""
