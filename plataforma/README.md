# Plataforma web del laboratorio remoto

Página única donde el alumno inicia sesión, toma el turno del banco y usa SuperDrive G2 / WPS
(vía Guacamole), mientras ve la cámara y la telemetría del motor. Sin instalar nada.

```mermaid
flowchart LR
  N["Navegador"] --> P["Plataforma FastAPI :8100<br/>login · turno · portal"]
  P -- "token cifrado<br/>guacamole-auth-json" --> G["Guacamole :8080"]
  G -- "RDP RemoteApp" --> M["MiniPC<br/>SuperDrive G2 / WPS"]
  P -- "proxy /telemetria" --> T["lab-telemetria<br/>127.0.0.1:8000"]
  C["Webcam USB<br/>Logitech C922"] -.-> P
  P -- "/camara" --> N
```

Todos los diagramas: [`../docs/DIAGRAMAS.md`](../docs/DIAGRAMAS.md).

## Cómo funciona

- **Login único:** el alumno entra solo a la plataforma. Para abrir una app, el servidor arma un JSON
  con la conexión RDP (incluida la contraseña de Windows), lo firma y cifra con la clave compartida y
  le pide a Guacamole un token. El navegador solo recibe ese token, nunca la contraseña.
  Guacamole no necesita base de datos ni usuarios propios.
- **Un usuario a la vez:** quien toma el turno es el único que puede abrir las apps. El navegador manda
  una señal cada 30 s; si se cierra la pestaña o se corta la conexión, el banco se libera solo a los 5 min
  (`PLAT_TURNO_EXPIRA_S`, 300 por defecto).
  Al liberarse el turno, la plataforma cierra la sesión de Guacamole y se corta el RDP.
- **Docentes:** ven quién tiene el banco y pueden tomar el control (al alumno se le corta la sesión).
- **Reservas e historial (panel Turnos):** el docente reserva franjas para un usuario; durante la franja solo él
  (o un docente) toma el banco y, si otro lo tenía, se le corta. Cada turno terminado queda en el historial.
- **Reinicio sin cortes:** sesiones (la cookie se guarda como hash), turno, tablero y reservas viven en
  `plataforma.db` (`app/datos.py`).
- **Telemetría detrás del login:** la plataforma la sirve en `/telemetria/` (páginas, API y WebSocket) y solo
  a usuarios logueados. La telemetría escucha solo en `127.0.0.1`. Ver datos: cualquier usuario logueado.
  Grabar: solo quien tiene el turno o un docente.
- **Mis archivos:** al terminar el turno, lo que el alumno dejó en Documentos del usuario remoto
  (`PLAT_CARPETA_DOCUMENTOS`) y las grabaciones de telemetría de su turno pasan a `archivos/<alumno>/<turno>/`;
  las descarga desde el portal. Documentos queda vacío para el siguiente. El docente ve las de todos.
- **Cámara:** la plataforma la sirve en `/camara`, **sin pedir login** (decisión del 2026-11-27); el navegador
  nunca habla con la cámara.
  Webcam USB en esta PC (`PLAT_CAMARA_USB=0`, `app/camara.py`): una sola captura con OpenCV compartida por todos,
  y la cámara se prende solo mientras alguien mira. O una cámara IP MJPEG (`PLAT_CAMARA_URL`, puede llevar
  usuario y contraseña), que se reenvía tal cual.
- **Tablero:** gemelo digital (simulado). Al terminar el turno vuelve a cero (el motor se detiene).
- **Grabación:** Guacamole graba cada sesión en video en `guacamole/grabaciones/`.
  Para verla, usar `guacenc` o el reproductor de Guacamole.
- Seguridad: contraseñas con scrypt, bloqueo de 5 minutos tras 5 intentos fallidos, cookie HttpOnly
  SameSite=Strict, chequeo de `Origin` en los POST/DELETE y en el WebSocket, una CSP que solo permite embeber
  Guacamole, la telemetría y la cámara, y `Cache-Control: no-cache` para que tras una actualización el
  navegador no siga usando archivos viejos.

## Correrlo (Windows)

Requiere Python 3.11 o superior y Docker Desktop.

```powershell
py -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
python -m app clave        # copiar el resultado en .env (PLAT_GUACAMOLE_CLAVE) y en guacamole\.env (JSON_SECRET_KEY)
python -m app usuario crear profe --rol docente
python -m app usuario crear alumno1
cd guacamole; docker compose up -d; cd ..
python -m app
```

Abrir http://localhost:8100. La telemetría (`lab-telemetria`) tiene que estar corriendo en la misma PC
(`PLAT_TELEMETRIA_URL_INTERNA`, por defecto http://127.0.0.1:8000) con `LAB_EMBEBER_EN=["'self'"]`.

Usuarios: `python -m app usuario lista`, `python -m app usuario baja alumno1`.
Para cambiar una contraseña, repetir `usuario crear`.

Para probar sin la MiniPC: `PLAT_APPS=[{"nombre": "Escritorio", "remote_app": ""}]` y Escritorio Remoto
habilitado en esta PC (ver `../prueba-word/GUIA.md`, pasos 1 a 3).

Tests: `pytest`

## Pendientes

- [ ] Probar en la MiniPC con SuperDrive G2, WPS y el variador (Etapa 1).
- [x] Cámara servida por la plataforma (`/camara`, sin login). Si es solo RTSP (sin MJPEG) hace falta un conversor.
- [ ] Fase 2: Cloudflare Tunnel con `/guacamole/*` → :8080 y el resto → :8100 (mismo dominio),
      `PLAT_COOKIE_SEGURA=true`.
- [x] Reserva de turnos por horario.
- [x] Sesiones y turno en la base (un reinicio no desconecta a nadie).
