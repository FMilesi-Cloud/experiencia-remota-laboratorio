"""Punto de entrada.

    python -m app                                   arranca el servidor
    python -m app usuario crear juan --rol alumno   crea (o cambia la contraseña de) un usuario
    python -m app usuario baja juan                 lo desactiva
    python -m app usuario lista
    python -m app clave                             genera una clave para Guacamole
"""

import argparse
import getpass
import logging
import secrets
import sys

from .config import Settings
from .usuarios import ROLES, Usuarios


def main() -> None:
    p = argparse.ArgumentParser(prog="python -m app")
    sub = p.add_subparsers(dest="cmd")
    u = sub.add_parser("usuario").add_subparsers(dest="accion", required=True)
    crear = u.add_parser("crear")
    crear.add_argument("nombre")
    crear.add_argument("--rol", choices=ROLES, default="alumno")
    u.add_parser("baja").add_argument("nombre")
    u.add_parser("lista")
    sub.add_parser("clave")
    a = p.parse_args()
    s = Settings()

    if a.cmd == "clave":
        print(secrets.token_hex(16))
    elif a.cmd == "usuario":
        us = Usuarios(s.base_datos)
        if a.accion == "crear":
            pw = getpass.getpass("Contraseña: ")
            if pw != getpass.getpass("Repetir contraseña: "):
                sys.exit("Las contraseñas no coinciden.")
            try:
                us.guardar(a.nombre, pw, a.rol)
            except ValueError as e:
                sys.exit(str(e))
            print(f"Usuario {a.nombre} ({a.rol}) guardado.")
        elif a.accion == "baja":
            print("Desactivado." if us.desactivar(a.nombre) else "No existe.")
        else:
            for nombre, rol, activo in us.listar():
                print(f"{nombre:20} {rol:8} {'activo' if activo else 'baja'}")
    else:
        import uvicorn

        from .main import crear_app

        if len(s.guacamole_clave) != 32:
            sys.exit("Falta PLAT_GUACAMOLE_CLAVE en .env (generala con: python -m app clave)")
        logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
        uvicorn.run(crear_app(s), host=s.host, port=s.puerto, log_level="info")


if __name__ == "__main__":
    main()
