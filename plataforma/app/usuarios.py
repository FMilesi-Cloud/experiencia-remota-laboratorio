"""Usuarios en SQLite, contraseñas con scrypt (biblioteca estándar)."""

from __future__ import annotations

import hashlib
import hmac
import re
import secrets
import sqlite3
from pathlib import Path

ROLES = ("alumno", "docente")
# Empieza con letra o número: el nombre también es el nombre de su carpeta de archivos (nada de "..").
NOMBRE_VALIDO = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
_N, _R, _P = 2**14, 8, 1


def _hash(password: str, sal: bytes) -> bytes:
    return hashlib.scrypt(password.encode(), salt=sal, n=_N, r=_R, p=_P, dklen=32)


class Usuarios:
    def __init__(self, ruta: Path) -> None:
        self.ruta = ruta
        with self._con() as c:
            c.execute("""CREATE TABLE IF NOT EXISTS usuarios (
                nombre TEXT PRIMARY KEY, rol TEXT NOT NULL, sal BLOB NOT NULL, hash BLOB NOT NULL,
                activo INTEGER NOT NULL DEFAULT 1)""")

    def _con(self) -> sqlite3.Connection:
        return sqlite3.connect(self.ruta)

    def guardar(self, nombre: str, password: str, rol: str) -> None:
        """Crea el usuario o le cambia la contraseña/rol si ya existe."""
        if rol not in ROLES:
            raise ValueError(f"rol inválido: {rol}")
        if not NOMBRE_VALIDO.fullmatch(nombre):
            raise ValueError("el nombre empieza con letra o número y solo puede tener letras, números, '.', '-' y '_'")
        if len(password) < 10:
            raise ValueError("la contraseña debe tener al menos 10 caracteres")
        sal = secrets.token_bytes(16)
        with self._con() as c:
            c.execute("INSERT OR REPLACE INTO usuarios VALUES (?, ?, ?, ?, 1)",
                      (nombre, rol, sal, _hash(password, sal)))

    def desactivar(self, nombre: str) -> bool:
        with self._con() as c:
            return c.execute("UPDATE usuarios SET activo = 0 WHERE nombre = ?", (nombre,)).rowcount > 0

    def listar(self) -> list[tuple[str, str, bool]]:
        with self._con() as c:
            return [(n, r, bool(a)) for n, r, a in c.execute("SELECT nombre, rol, activo FROM usuarios ORDER BY nombre")]

    def verificar(self, nombre: str, password: str) -> str | None:
        """Devuelve el rol si usuario y contraseña son correctos, si no None."""
        with self._con() as c:
            fila = c.execute("SELECT rol, sal, hash FROM usuarios WHERE nombre = ? AND activo = 1", (nombre,)).fetchone()
        if fila is None:
            _hash(password, b"0" * 16)  # mismo tiempo de respuesta exista o no el usuario
            return None
        rol, sal, h = fila
        return rol if hmac.compare_digest(_hash(password, sal), h) else None
