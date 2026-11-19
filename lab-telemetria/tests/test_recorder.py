import time

import pytest

from app.protocol import Campo, Encabezado
from app.recorder import ErrorGrabacion, Grabador

ENC = Encabezado((Campo("velocidad", "rpm"), Campo("corriente", "A")))


def test_graba_formato_excel_ar(tmp_path):
    g = Grabador(tmp_path, 3600, "excel_ar")
    nombre = g.iniciar(ENC)
    g.escribir(time.time(), 100, [1450.5, 2.25])
    g.detener()
    texto = (tmp_path / nombre).read_text(encoding="utf-8-sig").splitlines()
    assert texto[0] == "fecha_hora_pc;t_arduino_ms;velocidad_rpm;corriente_A"
    assert texto[1].endswith(";100;1450,5;2,25")


def test_formato_internacional(tmp_path):
    g = Grabador(tmp_path, 3600, "internacional")
    nombre = g.iniciar(ENC)
    g.escribir(time.time(), 1, [1.5, 2.0])
    g.detener()
    assert (tmp_path / nombre).read_text(encoding="utf-8-sig").splitlines()[1].endswith(",1,1.5,2.0")


def test_no_inicia_sin_encabezado_ni_dos_veces(tmp_path):
    g = Grabador(tmp_path, 3600, "excel_ar")
    with pytest.raises(ErrorGrabacion):
        g.iniciar(None)
    g.iniciar(ENC)
    with pytest.raises(ErrorGrabacion):
        g.iniciar(ENC)


def test_corta_por_duracion_maxima(tmp_path, monkeypatch):
    g = Grabador(tmp_path, 10, "excel_ar")
    g.iniciar(ENC)
    g._inicio_mono -= 11
    g.escribir(time.time(), 1, [1.0, 2.0])
    assert not g.activa
    assert "máxima" in g.ultimo_motivo_fin


@pytest.mark.parametrize("nombre", ["../secreto.csv", "..\\x.csv", "sesion_1.csv", "/etc/passwd"])
def test_ruta_segura_rechaza_traversal(tmp_path, nombre):
    g = Grabador(tmp_path, 3600, "excel_ar")
    with pytest.raises(ErrorGrabacion):
        g.ruta_segura(nombre)
