"""Parte del diagnóstico que necesita la configuración real de la plataforma. La llama diagnostico.ps1:

    cd plataforma
    .venv\\Scripts\\python ..\\inicio-rapido\\diagnostico_plataforma.py

Imprime un JSON. Nunca imprime secretos (contraseñas, claves): solo si están y si sirven.
"""

import json
import os
import re
import sqlite3
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, os.getcwd())  # se corre desde plataforma\: así encuentra el paquete "app"
r: dict = {}
try:
    from app.config import Settings

    s = Settings()
except Exception as e:  # .env con errores de formato, por ejemplo
    print(json.dumps({"error_config": str(e)}))
    sys.exit(0)

r["host"] = s.host
r["puerto"] = s.puerto
r["clave_ok"] = bool(re.fullmatch(r"[0-9a-fA-F]{32}", s.guacamole_clave))
guac_env = Path("guacamole/.env")
if guac_env.exists():
    m = re.search(r"^JSON_SECRET_KEY=(\S*)", guac_env.read_text(encoding="utf-8-sig"), re.M)
    r["clave_igual_guacamole"] = bool(m) and m.group(1).lower() == s.guacamole_clave.lower()
r["guacamole_url_interna"] = s.guacamole_url_interna
r["guacamole_url_publica"] = s.guacamole_url_publica
r["rdp_host"] = s.rdp_host
r["rdp_puerto"] = s.rdp_puerto
r["rdp_usuario"] = s.rdp_usuario
r["rdp_password_cargada"] = bool(s.rdp_password)
r["apps"] = [{"nombre": a.nombre, "remote_app": a.remote_app} for a in s.apps]
r["camara_url"] = bool(s.camara_url)
r["camara_usb"] = getattr(s, "camara_usb", None)
r["carpeta_documentos"] = str(s.carpeta_documentos) if s.carpeta_documentos else ""
r["carpeta_documentos_existe"] = bool(s.carpeta_documentos and Path(s.carpeta_documentos).is_dir())
r["carpeta_archivos"] = str(Path(s.carpeta_archivos).resolve())
r["base_datos"] = str(Path(s.base_datos).resolve())

try:
    con = sqlite3.connect(f"file:{Path(s.base_datos).resolve().as_posix()}?mode=ro", uri=True)
    roles = dict(con.execute("SELECT rol, COUNT(*) FROM usuarios WHERE activo = 1 GROUP BY rol").fetchall())
    r["usuarios"] = roles
except Exception as e:
    r["usuarios_error"] = str(e)

# Prueba real del login único: pedir un token a Guacamole con la conexión de la primera app y revocarlo.
# Falla si la clave no coincide o Guacamole no responde. No abre ninguna sesión de Windows.
if r["clave_ok"] and s.apps:
    try:
        from app.guacamole import pedir_token

        token = pedir_token(s, "diagnostico", s.apps[0])
        r["token_guacamole"] = "ok"
        try:
            req = urllib.request.Request(f"{s.guacamole_url_interna.rstrip('/')}/api/tokens/{token}", method="DELETE")
            urllib.request.urlopen(req, timeout=5).close()
        except Exception:
            pass
    except Exception as e:
        r["token_guacamole"] = str(e)[:200]

print(json.dumps(r, ensure_ascii=False))
