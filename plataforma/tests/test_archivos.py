import os
import time

import pytest

from app.archivos import listar, recolectar, ruta_segura


def test_recolectar_documentos(tmp_path):
    docs, destino = tmp_path / "Documents", tmp_path / "archivos" / "ana" / "2026-11-07_1530"
    (docs / "practica").mkdir(parents=True)
    (docs / "parametros.prm").write_text("P0100=5")
    (docs / "practica" / "informe.txt").write_text("hola")
    (docs / "desktop.ini").write_text("[.ShellClassInfo]")  # de Windows: se queda
    abierto = docs / "abierto.csv"
    abierto.write_text("1;2")

    with open(abierto, "rb"):  # en Windows, un archivo abierto no se puede mover
        fallidos = recolectar(docs, destino)
    if os.name == "nt":
        assert fallidos == [abierto]
        # Reintento: solo ese archivo, y solo si no se tocó después de terminar el turno.
        assert recolectar(docs, destino, hasta=time.time(), solo=fallidos) == []

    assert (destino / "parametros.prm").read_text() == "P0100=5"
    assert (destino / "practica" / "informe.txt").read_text() == "hola"
    assert (destino / "abierto.csv").exists()
    assert sorted(p.name for p in docs.iterdir()) == ["desktop.ini"]  # Documentos queda limpio

    # Mismo nombre en el mismo turno: no se pisa.
    (docs / "parametros.prm").write_text("P0100=10")
    recolectar(docs, destino)
    assert (destino / "parametros (2).prm").read_text() == "P0100=10"

    # Un archivo modificado después del fin del turno es del siguiente alumno: el reintento no lo toca.
    nuevo = docs / "del-siguiente.txt"
    nuevo.write_text("x")
    assert recolectar(docs, destino, hasta=time.time() - 60, solo=[nuevo]) == []
    assert nuevo.exists()


def test_listar_y_ruta_segura(tmp_path):
    carpeta = tmp_path / "ana"
    (carpeta / "2026-11-06_1000").mkdir(parents=True)
    (carpeta / "2026-11-07_1530").mkdir()
    (carpeta / "2026-11-06_1000" / "viejo.txt").write_text("v")
    (carpeta / "2026-11-07_1530" / "nuevo.txt").write_text("nn")
    (tmp_path / "secreto.env").write_text("clave")

    assert [a["ruta"] for a in listar(carpeta)] == ["2026-11-07_1530/nuevo.txt", "2026-11-06_1000/viejo.txt"]
    assert ruta_segura(carpeta, "2026-11-07_1530/nuevo.txt").read_text() == "nn"
    for malo in ("../secreto.env", "..\\secreto.env", "2026-11-07_1530", "no-existe.txt"):
        with pytest.raises(FileNotFoundError):
            ruta_segura(carpeta, malo)
    assert listar(tmp_path / "beto") == []
