import time

from fastapi.testclient import TestClient

from app import main
from app.usuarios import Usuarios
from tests.test_plataforma import _settings


def _usuarios(s):
    us = Usuarios(s.base_datos)
    us.guardar("ana", "contraseña-ana", "alumno")
    us.guardar("beto", "contraseña-beto", "alumno")
    us.guardar("profe", "contraseña-profe", "docente")


def _login(c, u):
    assert c.post("/api/login", json={"usuario": u, "password": f"contraseña-{u}"}).status_code == 200


def test_reinicio_no_pierde_sesion_turno_ni_tablero(tmp_path):
    s = _settings(tmp_path, telemetria_url_interna="")
    _usuarios(s)
    with TestClient(main.crear_app(s)) as ana:
        _login(ana, "ana")
        ana.post("/api/turno/tomar")
        ana.post("/api/tablero", json={"elemento": "potenciometro", "valor": 70})
        cookie = ana.cookies.get(main.COOKIE)

    # "Se reinicia el servidor": app nueva sobre la misma base.
    with TestClient(main.crear_app(s), cookies={main.COOKIE: cookie}) as ana:
        assert ana.get("/api/yo").json()["turno"]["mio"] is True
        assert ana.get("/api/tablero").json()["potenciometro"] == 70
        ana.post("/api/turno/liberar")
        ana.post("/api/logout")

    with TestClient(main.crear_app(s), cookies={main.COOKIE: cookie}) as ana:
        assert ana.get("/api/yo").status_code == 401  # el logout también sobrevive
    with TestClient(main.crear_app(s)) as beto:
        _login(beto, "beto")
        assert beto.get("/api/tablero").json()["potenciometro"] == 0  # sin turno, arranca en cero


def test_historial(tmp_path):
    s = _settings(tmp_path, telemetria_url_interna="")
    _usuarios(s)
    app = main.crear_app(s)
    with TestClient(app) as ana, TestClient(app) as beto, TestClient(app) as profe:
        for c, u in ((ana, "ana"), (beto, "beto"), (profe, "profe")):
            _login(c, u)
        ana.post("/api/turno/tomar")
        profe.post("/api/turno/tomar?forzar=true")  # le saca el turno a Ana
        profe.post("/api/turno/liberar")
        beto.post("/api/turno/tomar")
        beto.post("/api/turno/liberar")

        h = ana.get("/api/historial").json()["turnos"]
        assert [(t["usuario"], t["motivo"]) for t in h] == [("ana", "lo tomó el docente profe")]
        assert h[0]["fin"] >= h[0]["inicio"]
        assert ana.get("/api/historial?usuario=beto").json()["turnos"] == h  # el alumno solo ve lo suyo
        assert [t["usuario"] for t in profe.get("/api/historial").json()["turnos"]] == ["beto", "profe", "ana"]
        assert [t["usuario"] for t in profe.get("/api/historial?usuario=beto").json()["turnos"]] == ["beto"]


def test_reservas(tmp_path):
    s = _settings(tmp_path, telemetria_url_interna="")
    _usuarios(s)
    app = main.crear_app(s)
    ahora = time.time()
    with TestClient(app) as ana, TestClient(app) as beto, TestClient(app) as profe:
        for c, u in ((ana, "ana"), (beto, "beto"), (profe, "profe")):
            _login(c, u)

        # Solo el docente reserva, para usuarios que existen y sin superponer.
        franja = {"usuario": "ana", "desde": ahora + 3600, "hasta": ahora + 7200}
        assert ana.post("/api/reservas", json=franja).status_code == 403
        assert profe.post("/api/reservas", json=franja | {"usuario": "nadie"}).status_code == 404
        assert profe.post("/api/reservas", json=franja | {"hasta": ahora + 1800}).status_code == 409
        id_futura = profe.post("/api/reservas", json=franja).json()["id"]
        assert profe.post("/api/reservas", json=franja | {"usuario": "beto", "desde": ahora + 5000}).status_code == 409

        # Beto tiene el banco libre ahora, pero sabe hasta cuándo puede seguir.
        assert beto.post("/api/turno/tomar").json()["corte"] == franja["desde"]

        # Empieza una reserva de Ana: Beto pierde el turno y no lo puede volver a tomar; Ana sí.
        id_ahora = profe.post("/api/reservas", json={"usuario": "ana", "desde": ahora - 60, "hasta": ahora + 600}).json()["id"]
        assert beto.post("/api/turno/latido").status_code == 409
        r = beto.post("/api/turno/tomar")
        assert r.status_code == 409 and "reservado" in r.json()["detail"]
        assert beto.get("/api/yo").json()["turno"]["reserva"]["mia"] is False
        assert ana.post("/api/turno/tomar").json()["mio"] is True
        assert ana.get("/api/yo").json()["turno"]["reserva"]["mia"] is True
        assert profe.get("/api/historial?usuario=beto").json()["turnos"][0]["motivo"] == "empezó otra reserva"

        # El alumno ve las reservas sin nombres ajenos; el docente ve todo y puede borrarlas.
        assert [x["usuario"] for x in beto.get("/api/reservas").json()["reservas"]] == [None, None]
        assert [x["mia"] for x in ana.get("/api/reservas").json()["reservas"]] == [True, True]
        assert "beto" in profe.get("/api/reservas").json()["usuarios"]
        assert beto.delete(f"/api/reservas/{id_ahora}").status_code == 403
        assert profe.delete(f"/api/reservas/{id_ahora}", headers={"origin": "https://malo.com"}).status_code == 403
        assert profe.delete(f"/api/reservas/{id_ahora}").status_code == 200
        assert profe.delete(f"/api/reservas/{id_futura}").status_code == 200
        assert profe.get("/api/reservas").json()["reservas"] == []
