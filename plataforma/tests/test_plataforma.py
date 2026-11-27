import base64
import hashlib
import hmac
import json

from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from fastapi.testclient import TestClient

from app import guacamole, main
from app.config import AppRemota, Settings

CLAVE = "00112233445566778899aabbccddeeff"


def _settings(tmp_path, **kw):
    return Settings(_env_file=None, base_datos=tmp_path / "t.db", guacamole_clave=CLAVE, rdp_password="secreta", **kw)


def test_cifrado_compatible_con_guacamole():
    # Descifra como lo hace guacamole-auth-json: AES-128-CBC IV cero, primeros 32 bytes = HMAC-SHA256.
    s = Settings(_env_file=None, guacamole_clave=CLAVE, rdp_password="secreta")
    blob = guacamole.cifrar(guacamole.datos_conexion(s, "ana", AppRemota(nombre="WPS", remote_app="||WPS")), CLAVE)
    clave = bytes.fromhex(CLAVE)
    d = Cipher(algorithms.AES(clave), modes.CBC(b"\0" * 16)).decryptor()
    u = padding.PKCS7(128).unpadder()
    plano = u.update(d.update(base64.b64decode(blob)) + d.finalize()) + u.finalize()
    firma, texto = plano[:32], plano[32:]
    assert hmac.compare_digest(firma, hmac.new(clave, texto, hashlib.sha256).digest())
    datos = json.loads(texto)
    assert datos["username"] == "ana"
    p = datos["connections"]["WPS"]["parameters"]
    assert p["remote-app"] == "||WPS" and p["password"] == "secreta"


def test_login_turno_y_apps(tmp_path, monkeypatch):
    monkeypatch.setattr(main, "pedir_token", lambda s, u, a: f"tok-{u}")
    s = _settings(tmp_path)
    app = main.crear_app(s)
    from app.usuarios import Usuarios
    us = Usuarios(s.base_datos)
    us.guardar("ana", "contraseña-ana", "alumno")
    us.guardar("beto", "contraseña-beto", "alumno")
    us.guardar("profe", "contraseña-profe", "docente")

    with TestClient(app) as ana, TestClient(app) as beto, TestClient(app) as profe:
        assert ana.get("/api/yo").status_code == 401
        assert ana.post("/api/login", json={"usuario": "ana", "password": "mal"}).status_code == 401
        for c, u in ((ana, "ana"), (beto, "beto"), (profe, "profe")):
            assert c.post("/api/login", json={"usuario": u, "password": f"contraseña-{u}"}).status_code == 200

        # Sin turno no se abre nada.
        assert ana.post("/api/apps/0/abrir").status_code == 409
        assert ana.post("/api/turno/tomar").json()["mio"] is True
        r = ana.post("/api/apps/0/abrir")
        assert r.status_code == 200 and r.json()["url"].endswith("#/?token=tok-ana")
        # La contraseña de Windows nunca llega al navegador.
        assert "secreta" not in ana.get("/api/yo").text

        # Un usuario a la vez; el alumno no ve quién lo tiene, el docente sí.
        assert beto.post("/api/turno/tomar").status_code == 409
        assert beto.get("/api/yo").json()["turno"] == {"libre": False, "mio": False, "ocupado_por": None,
                                                       "reserva": None, "corte": None}
        assert profe.get("/api/yo").json()["turno"]["ocupado_por"] == "ana"
        assert beto.post("/api/turno/tomar?forzar=true").status_code == 409  # solo docentes

        # El docente toma el control y Ana pierde el turno.
        assert profe.post("/api/turno/tomar?forzar=true").json()["mio"] is True
        assert ana.post("/api/turno/latido").status_code == 409
        profe.post("/api/turno/liberar")
        assert beto.post("/api/turno/tomar").json()["mio"] is True

        # CSRF: un POST desde otro sitio se rechaza.
        assert beto.post("/api/turno/liberar", headers={"origin": "https://malo.com"}).status_code == 403


def test_bloqueo_por_intentos(tmp_path):
    s = _settings(tmp_path)
    from app.usuarios import Usuarios
    Usuarios(s.base_datos).guardar("ana", "contraseña-ana", "alumno")
    with TestClient(main.crear_app(s)) as c:
        for _ in range(main.MAX_FALLOS):
            assert c.post("/api/login", json={"usuario": "ana", "password": "x"}).status_code == 401
        assert c.post("/api/login", json={"usuario": "ana", "password": "contraseña-ana"}).status_code == 429


def test_tablero_solo_con_turno(tmp_path):
    s = _settings(tmp_path)
    from app.usuarios import Usuarios
    us = Usuarios(s.base_datos)
    us.guardar("ana", "contraseña-ana", "alumno")
    us.guardar("beto", "contraseña-beto", "alumno")
    app = main.crear_app(s)
    with TestClient(app) as ana, TestClient(app) as beto:
        for c, u in ((ana, "ana"), (beto, "beto")):
            c.post("/api/login", json={"usuario": u, "password": f"contraseña-{u}"})
        t = ana.get("/api/tablero").json()
        assert t["llaves"] == [False] * 4 and t["botones"] == [False] * 3 and t["puede_operar"] is False
        assert ana.post("/api/tablero", json={"elemento": "llaves", "indice": 0, "valor": True}).status_code == 403

        ana.post("/api/turno/tomar")
        assert ana.post("/api/tablero", json={"elemento": "llaves", "indice": 3, "valor": True}).json()["llaves"][3]
        assert ana.post("/api/tablero", json={"elemento": "botones", "indice": 2, "valor": True}).json()["botones"][2]
        assert ana.post("/api/tablero", json={"elemento": "potenciometro", "valor": 250}).json()["potenciometro"] == 100
        assert ana.post("/api/tablero", json={"elemento": "llaves", "indice": 4, "valor": True}).status_code == 404
        assert ana.post("/api/tablero", json={"elemento": "motor", "valor": 1}).status_code == 422

        # Beto ve lo mismo pero no puede tocar.
        t = beto.get("/api/tablero").json()
        assert t["llaves"][3] and t["botones"][2] and t["puede_operar"] is False
        assert beto.post("/api/tablero", json={"elemento": "llaves", "indice": 3, "valor": False}).status_code == 403

        # Al terminar el turno, el tablero vuelve a cero (seguridad: el siguiente no encuentra el motor andando).
        ana.post("/api/turno/liberar")
        t = beto.get("/api/tablero").json()
        assert t["llaves"] == [False] * 4 and t["botones"] == [False] * 3 and t["potenciometro"] == 0


def test_mis_archivos(tmp_path):
    docs = tmp_path / "Documents"
    docs.mkdir()
    s = _settings(tmp_path, carpeta_documentos=docs, carpeta_archivos=tmp_path / "archivos")
    from app.usuarios import Usuarios
    us = Usuarios(s.base_datos)
    us.guardar("ana", "contraseña-ana", "alumno")
    us.guardar("beto", "contraseña-beto", "alumno")
    us.guardar("profe", "contraseña-profe", "docente")
    app = main.crear_app(s)
    with TestClient(app) as ana, TestClient(app) as beto, TestClient(app) as profe:
        for c, u in ((ana, "ana"), (beto, "beto"), (profe, "profe")):
            c.post("/api/login", json={"usuario": u, "password": f"contraseña-{u}"})
        assert ana.get("/api/archivos").json()["archivos"] == []

        ana.post("/api/turno/tomar")
        (docs / "parametros.prm").write_text("P0100=5")  # lo que "guardó" en SuperDrive durante el turno
        ana.post("/api/turno/liberar")

        archivos = ana.get("/api/archivos").json()["archivos"]
        assert len(archivos) == 1 and archivos[0]["ruta"].endswith("/parametros.prm")
        assert ana.get(f"/api/archivos/{archivos[0]['ruta']}").text == "P0100=5"
        assert list(docs.iterdir()) == []  # el siguiente arranca limpio

        # Beto no ve ni baja lo de Ana; el docente sí.
        assert beto.get("/api/archivos").json()["archivos"] == []
        assert beto.get("/api/archivos?usuario=ana").status_code == 403
        assert beto.get(f"/api/archivos/{archivos[0]['ruta']}?usuario=ana").status_code == 403
        assert beto.get("/api/archivos/..%2Fana%2F" + archivos[0]["ruta"]).status_code == 404
        r = profe.get("/api/archivos?usuario=ana").json()
        assert r["archivos"] == archivos and "ana" in r["usuarios"]
        assert profe.get("/api/archivos?usuario=..").status_code == 403
