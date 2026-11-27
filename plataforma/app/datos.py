"""Lo que tiene que sobrevivir a un reinicio del servidor (SQLite, misma base que los usuarios):
sesiones, turno, tablero, historial de turnos y reservas."""

from __future__ import annotations

import hashlib
import json
import sqlite3
import time
from pathlib import Path


def _h(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()  # en la base no queda la cookie usable


class Datos:
    def __init__(self, ruta: Path) -> None:
        self.ruta = ruta
        with self._con() as c:
            c.executescript("""
                CREATE TABLE IF NOT EXISTS sesiones (
                    token TEXT PRIMARY KEY, usuario TEXT NOT NULL, rol TEXT NOT NULL, expira REAL NOT NULL);
                CREATE TABLE IF NOT EXISTS estado (clave TEXT PRIMARY KEY, valor TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS historial (
                    id INTEGER PRIMARY KEY, usuario TEXT NOT NULL, inicio REAL NOT NULL, fin REAL NOT NULL,
                    motivo TEXT NOT NULL, grabaciones TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS reservas (
                    id INTEGER PRIMARY KEY, usuario TEXT NOT NULL, desde REAL NOT NULL, hasta REAL NOT NULL);""")

    def _con(self) -> sqlite3.Connection:
        c = sqlite3.connect(self.ruta)
        c.row_factory = sqlite3.Row
        return c

    # --- Sesiones ---

    def crear_sesion(self, token: str, usuario: str, rol: str, expira: float) -> None:
        with self._con() as c:
            c.execute("DELETE FROM sesiones WHERE expira < ?", (time.time(),))
            c.execute("INSERT INTO sesiones VALUES (?, ?, ?, ?)", (_h(token), usuario, rol, expira))

    def sesion(self, token: str) -> tuple[str, str, float] | None:
        """(usuario, rol, expira) si la sesión existe y no venció."""
        with self._con() as c:
            f = c.execute("SELECT usuario, rol, expira FROM sesiones WHERE token = ? AND expira > ?",
                          (_h(token), time.time())).fetchone()
        return tuple(f) if f else None

    def borrar_sesion(self, token: str) -> tuple[str, str, float] | None:
        ses = self.sesion(token)
        with self._con() as c:
            c.execute("DELETE FROM sesiones WHERE token = ?", (_h(token),))
        return ses

    # --- Estado (turno, tablero, grabaciones en curso), como JSON ---

    def leer(self, clave: str, defecto=None):
        with self._con() as c:
            f = c.execute("SELECT valor FROM estado WHERE clave = ?", (clave,)).fetchone()
        return json.loads(f[0]) if f else defecto

    def guardar(self, clave: str, valor) -> None:
        with self._con() as c:
            if valor is None:
                c.execute("DELETE FROM estado WHERE clave = ?", (clave,))
            else:
                c.execute("INSERT OR REPLACE INTO estado VALUES (?, ?)", (clave, json.dumps(valor)))

    # --- Historial de turnos ---

    def registrar_turno(self, usuario: str, inicio: float, fin: float, motivo: str, grabaciones: list[str]) -> None:
        with self._con() as c:
            c.execute("INSERT INTO historial (usuario, inicio, fin, motivo, grabaciones) VALUES (?, ?, ?, ?, ?)",
                      (usuario, inicio, fin, motivo, json.dumps(grabaciones)))

    def historial(self, usuario: str | None = None, limite: int = 100) -> list[dict]:
        filtro, args = ("WHERE usuario = ?", (usuario,)) if usuario else ("", ())
        with self._con() as c:
            filas = c.execute(f"SELECT usuario, inicio, fin, motivo, grabaciones FROM historial {filtro} "
                              "ORDER BY inicio DESC LIMIT ?", (*args, limite)).fetchall()
        return [dict(f) | {"grabaciones": json.loads(f["grabaciones"])} for f in filas]

    # --- Reservas ---

    def reservar(self, usuario: str, desde: float, hasta: float) -> int:
        if hasta <= desde:
            raise ValueError("El fin tiene que ser después del inicio.")
        if hasta <= time.time():
            raise ValueError("Esa franja ya pasó.")
        with self._con() as c:
            if c.execute("SELECT 1 FROM reservas WHERE desde < ? AND hasta > ?", (hasta, desde)).fetchone():
                raise ValueError("Se superpone con otra reserva.")
            return c.execute("INSERT INTO reservas (usuario, desde, hasta) VALUES (?, ?, ?)",
                             (usuario, desde, hasta)).lastrowid

    def borrar_reserva(self, id_: int) -> bool:
        with self._con() as c:
            return c.execute("DELETE FROM reservas WHERE id = ?", (id_,)).rowcount > 0

    def reservas(self, ahora: float) -> list[dict]:
        """Las vigentes y las que vienen."""
        with self._con() as c:
            return [dict(f) for f in c.execute(
                "SELECT id, usuario, desde, hasta FROM reservas WHERE hasta > ? ORDER BY desde LIMIT 100", (ahora,))]

    def reserva_en(self, momento: float) -> dict | None:
        with self._con() as c:
            f = c.execute("SELECT id, usuario, desde, hasta FROM reservas WHERE desde <= ? AND hasta > ?",
                          (momento, momento)).fetchone()
        return dict(f) if f else None

    def proxima_ajena(self, usuario: str, ahora: float) -> float | None:
        """Cuándo empieza la próxima reserva de otro (ahí se corta el turno de este usuario)."""
        with self._con() as c:
            return c.execute("SELECT MIN(desde) FROM reservas WHERE usuario != ? AND desde > ?",
                             (usuario, ahora)).fetchone()[0]
