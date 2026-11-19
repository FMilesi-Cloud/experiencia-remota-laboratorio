"""Archivos de cada alumno.

Todos los alumnos usan el mismo usuario de Windows (lab-remoto). Al terminar cada turno, lo que quedó en su
carpeta Documentos se MUEVE a la carpeta del alumno en la plataforma (fuera del alcance de lab-remoto), así:
- el alumno los descarga desde "Mis archivos" cuando quiera, también desde su casa;
- el siguiente alumno arranca con Documentos vacío y no ve nada del anterior.
"""

from __future__ import annotations

import os
import shutil
from pathlib import Path

IGNORAR = {"desktop.ini", "thumbs.db"}


def _es_enlace(ruta: str) -> bool:
    # Documentos tiene accesos "My Music", "My Pictures"... ocultos (junctions): no se recorren ni se mueven.
    return os.path.islink(ruta) or getattr(os.path, "isjunction", lambda _: False)(ruta)


def _archivos(origen: Path):
    for raiz, dirs, nombres in os.walk(origen):
        dirs[:] = [d for d in dirs if not _es_enlace(os.path.join(raiz, d))]
        for n in nombres:
            if n.lower() not in IGNORAR:
                yield Path(raiz, n)


def _destino_libre(p: Path) -> Path:
    """Si ya existe (dos archivos con el mismo nombre en el mismo turno), agrega (2), (3)..."""
    n = 2
    candidato = p
    while candidato.exists():
        candidato = p.with_name(f"{p.stem} ({n}){p.suffix}")
        n += 1
    return candidato


def recolectar(origen: Path, destino: Path, hasta: float | None = None,
               solo: list[Path] | None = None) -> list[Path]:
    """Mueve los archivos de origen a destino conservando las subcarpetas.

    hasta: ignora archivos modificados después (en un reintento, son del turno siguiente).
    solo: mover solo estos (reintento de los que estaban en uso).
    Devuelve los que no se pudieron mover (p. ej. abiertos todavía por SuperDrive/WPS).
    """
    fallidos: list[Path] = []
    for p in (solo if solo is not None else list(_archivos(origen))):
        try:
            if not p.is_file() or (hasta is not None and p.stat().st_mtime > hasta):
                continue
            dst = _destino_libre(destino / p.relative_to(origen))
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(p, dst)
        except OSError:
            fallidos.append(p)
    # Subcarpetas que quedaron vacías (no la carpeta Documentos en sí).
    for raiz, _, _ in os.walk(origen, topdown=False):
        if Path(raiz) != origen and not _es_enlace(raiz):
            try:
                os.rmdir(raiz)  # solo borra si está vacía
            except OSError:
                pass
    return fallidos


def listar(carpeta: Path) -> list[dict]:
    """Archivos del alumno, lo más nuevo primero (las carpetas de turno se llaman AAAA-MM-DD_HHMM)."""
    if not carpeta.is_dir():
        return []
    archivos = [{"ruta": p.relative_to(carpeta).as_posix(), "bytes": p.stat().st_size}
                for p in carpeta.rglob("*") if p.is_file()]
    return sorted(archivos, key=lambda a: a["ruta"], reverse=True)


def ruta_segura(carpeta: Path, ruta: str) -> Path:
    """Resuelve una ruta pedida por el navegador sin dejar salir de la carpeta del alumno."""
    base = carpeta.resolve()
    p = (base / ruta).resolve()
    if not p.is_relative_to(base) or not p.is_file():
        raise FileNotFoundError(ruta)
    return p
