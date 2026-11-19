"""Protocolo de texto entre el Arduino y la PC.

Cada mensaje es una línea ASCII con checksum al final (estilo NMEA):

    H,t_ms,velocidad[rpm],corriente[A]*5C      <- encabezado: nombres y unidades
    D,123456,1450.2,2.31*4F                     <- datos: tiempo del Arduino (ms) + valores

El checksum es el XOR de todos los bytes entre el inicio de la línea y el '*',
escrito como 2 dígitos hexadecimales. Si no coincide, la línea se descarta:
preferimos perder una muestra antes que graficar un pico falso por ruido eléctrico.
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass

MAX_LARGO_LINEA = 256
MAX_CAMPOS = 16

_CAMPO_RE = re.compile(r"^([A-Za-z][A-Za-z0-9_]{0,31})(?:\[([A-Za-z0-9%/._ -]{1,12})\])?$")


class ErrorProtocolo(ValueError):
    pass


@dataclass(frozen=True)
class Campo:
    nombre: str
    unidad: str


@dataclass(frozen=True)
class Encabezado:
    campos: tuple[Campo, ...]


@dataclass(frozen=True)
class Datos:
    t_ms: int
    valores: tuple[float, ...]


def checksum(payload: str) -> int:
    x = 0
    for b in payload.encode("ascii"):
        x ^= b
    return x


def armar_linea(payload: str) -> str:
    """Agrega el checksum a un payload. Lo usan el simulador y los tests."""
    return f"{payload}*{checksum(payload):02X}"


def parsear_linea(linea: str) -> Encabezado | Datos:
    linea = linea.strip()
    if not linea:
        raise ErrorProtocolo("línea vacía")
    if len(linea) > MAX_LARGO_LINEA:
        raise ErrorProtocolo("línea demasiado larga")

    payload, sep, cs = linea.rpartition("*")
    if not sep or len(cs) != 2:
        raise ErrorProtocolo("falta checksum")
    try:
        esperado = int(cs, 16)
        calculado = checksum(payload)
    except (ValueError, UnicodeEncodeError) as e:
        raise ErrorProtocolo("checksum o caracteres inválidos") from e
    if calculado != esperado:
        raise ErrorProtocolo("checksum no coincide")

    partes = payload.split(",")
    tipo = partes[0]
    if tipo == "H":
        return _parsear_encabezado(partes[1:])
    if tipo == "D":
        return _parsear_datos(partes[1:])
    raise ErrorProtocolo(f"tipo de mensaje desconocido: {tipo!r}")


def _parsear_encabezado(partes: list[str]) -> Encabezado:
    if not partes or partes[0] != "t_ms":
        raise ErrorProtocolo("el encabezado debe empezar con t_ms")
    nombres = partes[1:]
    if not 1 <= len(nombres) <= MAX_CAMPOS:
        raise ErrorProtocolo("cantidad de campos inválida")
    campos = []
    for n in nombres:
        m = _CAMPO_RE.match(n)
        if not m:
            raise ErrorProtocolo(f"nombre de campo inválido: {n!r}")
        campos.append(Campo(nombre=m.group(1), unidad=m.group(2) or ""))
    if len({c.nombre for c in campos}) != len(campos):
        raise ErrorProtocolo("nombres de campo repetidos")
    return Encabezado(campos=tuple(campos))


def _parsear_datos(partes: list[str]) -> Datos:
    if len(partes) < 2:
        raise ErrorProtocolo("datos incompletos")
    try:
        t_ms = int(partes[0])
        valores = tuple(float(p) for p in partes[1:])
    except ValueError as e:
        raise ErrorProtocolo("valor no numérico") from e
    if t_ms < 0 or not all(math.isfinite(v) for v in valores):
        raise ErrorProtocolo("valor fuera de rango")
    return Datos(t_ms=t_ms, valores=valores)
