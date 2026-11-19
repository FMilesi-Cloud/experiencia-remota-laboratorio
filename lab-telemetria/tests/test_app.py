"""Prueba de punta a punta con el simulador: servidor real, WebSocket, grabación y descarga."""

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import crear_app


def _app(tmp_path):
    s = Settings(_env_file=None, fuente="simulador", simulador_hz=100, carpeta_grabaciones=tmp_path)
    return crear_app(s)


def test_flujo_completo(tmp_path):
    with TestClient(_app(tmp_path)) as client:
        with client.websocket_connect("/ws") as ws:
            tipos, encabezado, muestras = set(), None, 0
            for _ in range(200):
                m = ws.receive_json()
                tipos.add(m["tipo"])
                if m["tipo"] == "encabezado":
                    encabezado = m
                if m["tipo"] == "muestra":
                    muestras += 1
                if encabezado and muestras >= 20:
                    break
            assert [c["nombre"] for c in encabezado["campos"]] == ["velocidad", "corriente", "tension"]

            r = client.post("/api/grabacion/iniciar")
            assert r.status_code == 200
            nombre = r.json()["nombre"]
            for _ in range(30):
                ws.receive_json()
            assert client.post("/api/grabacion/detener").json()["nombre"] == nombre

        csv = client.get(f"/api/grabaciones/{nombre}")
        assert csv.status_code == 200
        assert csv.text.lstrip("﻿").startswith("fecha_hora_pc;t_arduino_ms;velocidad_rpm")
        assert client.get("/api/grabaciones/..%2F..%2Fsecreto.csv").status_code == 404


def test_rechaza_origen_ajeno(tmp_path):
    with TestClient(_app(tmp_path)) as client:
        r = client.post("/api/grabacion/iniciar", headers={"origin": "https://sitio-malicioso.com"})
        assert r.status_code == 403


def test_cabeceras_seguridad(tmp_path):
    with TestClient(_app(tmp_path)) as client:
        r = client.get("/")
        assert r.status_code == 200
        assert "default-src 'self'" in r.headers["content-security-policy"]
        assert client.get("/docs").status_code == 404


def test_simulador_sigue_al_potenciometro(tmp_path):
    from app.sources import FuenteSimulada
    f = FuenteSimulada(10, lambda linea: None, lambda estado: None, rampa_s=1.0)
    rpm = 0.0
    f.referencia = 1.0
    for _ in range(12):  # 1,2 s: más que la rampa (1 s)
        rpm, _ = f._avanzar(rpm, 0.1)
    assert rpm == f.RPM_NOMINAL
    f.referencia = 0.0  # potenciómetro a 0: tiene que frenar
    for _ in range(5):
        rpm, acel = f._avanzar(rpm, 0.1)
    assert 0 < rpm < f.RPM_NOMINAL and acel < 0
    for _ in range(6):
        rpm, _ = f._avanzar(rpm, 0.1)
    assert rpm == 0

    with TestClient(_app(tmp_path)) as client:
        assert client.post("/api/simulador/referencia", json={"porcentaje": 50}).json() == {"porcentaje": 50}
        assert client.post("/api/simulador/referencia", json={"porcentaje": 150}).status_code == 422
