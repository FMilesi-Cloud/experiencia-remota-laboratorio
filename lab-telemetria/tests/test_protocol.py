import pytest

from app.protocol import Datos, Encabezado, ErrorProtocolo, armar_linea, parsear_linea


def test_encabezado_valido():
    msg = parsear_linea(armar_linea("H,t_ms,velocidad[rpm],corriente[A],estado"))
    assert isinstance(msg, Encabezado)
    assert [(c.nombre, c.unidad) for c in msg.campos] == [
        ("velocidad", "rpm"), ("corriente", "A"), ("estado", "")]


def test_datos_validos_con_crlf():
    msg = parsear_linea(armar_linea("D,1234,1450.5,-2.3") + "\r\n")
    assert msg == Datos(t_ms=1234, valores=(1450.5, -2.3))


@pytest.mark.parametrize("linea", [
    "",
    "D,1,2",                     # sin checksum
    "D,1,2*ZZ",                  # checksum no hexadecimal
    "D,1,2*00",                  # checksum incorrecto
    armar_linea("X,1,2"),        # tipo desconocido
    armar_linea("D,1"),          # sin valores
    armar_linea("D,1,abc"),      # no numérico
    armar_linea("D,1,nan"),      # no finito
    armar_linea("D,-5,1"),       # tiempo negativo
    armar_linea("H,velocidad"),  # falta t_ms
    armar_linea("H,t_ms,a,a"),   # repetidos
    armar_linea("H,t_ms,<script>"),
    "D," + "1," * 200 + "1*00",  # demasiado larga
])
def test_lineas_invalidas(linea):
    with pytest.raises(ErrorProtocolo):
        parsear_linea(linea)


def test_caracteres_no_ascii():
    with pytest.raises(ErrorProtocolo):
        parsear_linea("D,1,2�*00")
