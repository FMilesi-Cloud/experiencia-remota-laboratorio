"""Login único con Guacamole usando la extensión oficial guacamole-auth-json.

La plataforma arma un JSON con el usuario y la conexión RDP (incluida la contraseña de Windows),
lo firma con HMAC-SHA256, lo cifra con AES-128-CBC usando la clave compartida y se lo pasa a
Guacamole, que devuelve un token de sesión. El navegador solo recibe ese token.
Formato: https://guacamole.apache.org/doc/gug/json-auth.html
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
import urllib.parse
import urllib.request

from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

from .config import AppRemota, Settings

VALIDEZ_DATOS_S = 60  # el JSON cifrado solo sirve para iniciar sesión dentro de este tiempo


class ErrorGuacamole(Exception):
    pass


def cifrar(datos: dict, clave_hex: str) -> str:
    clave = bytes.fromhex(clave_hex)
    if len(clave) != 16:
        raise ErrorGuacamole("PLAT_GUACAMOLE_CLAVE debe tener 32 caracteres hexadecimales")
    texto = json.dumps(datos).encode()
    firmado = hmac.new(clave, texto, hashlib.sha256).digest() + texto
    relleno = padding.PKCS7(128).padder()
    bloque = relleno.update(firmado) + relleno.finalize()
    cifrador = Cipher(algorithms.AES(clave), modes.CBC(b"\0" * 16)).encryptor()  # IV en cero: lo exige el formato
    return base64.b64encode(cifrador.update(bloque) + cifrador.finalize()).decode()


def datos_conexion(s: Settings, usuario: str, app: AppRemota) -> dict:
    p = {
        "hostname": s.rdp_host,
        "port": str(s.rdp_puerto),
        "username": s.rdp_usuario,
        "password": s.rdp_password,
        "security": s.rdp_seguridad,
        "ignore-cert": "true",  # certificado autofirmado de la MiniPC, la conexión es interna
        "resize-method": "display-update",
    }
    if app.remote_app:
        p["remote-app"] = app.remote_app
    if s.grabar_sesiones:
        p |= {"recording-path": "/record", "create-recording-path": "true",
              "recording-name": f"${{GUAC_DATE}}-${{GUAC_TIME}}-{usuario}"}
    return {
        "username": usuario,
        "expires": int((time.time() + VALIDEZ_DATOS_S) * 1000),
        # Una sola conexión por token: Guacamole la abre directo, sin mostrar su menú.
        "connections": {app.nombre: {"protocol": "rdp", "parameters": p}},
    }


def pedir_token(s: Settings, usuario: str, app: AppRemota) -> str:
    """Bloqueante (usa urllib). Llamar desde un hilo."""
    cuerpo = urllib.parse.urlencode({"data": cifrar(datos_conexion(s, usuario, app), s.guacamole_clave)}).encode()
    req = urllib.request.Request(f"{s.guacamole_url_interna.rstrip('/')}/api/tokens", data=cuerpo, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r)["authToken"]
    except Exception as e:  # red caída, clave distinta, Guacamole apagado...
        raise ErrorGuacamole(f"Guacamole no respondió bien: {e}") from e
