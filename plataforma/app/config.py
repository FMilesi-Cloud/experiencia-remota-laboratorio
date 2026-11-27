"""Configuración de la plataforma. Se lee de variables de entorno o de un archivo .env (prefijo PLAT_)."""

from pathlib import Path

from pydantic import BaseModel, Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class AppRemota(BaseModel):
    nombre: str  # lo que ve el alumno, ej. "SuperDrive G2"
    remote_app: str  # alias publicado en Windows, ej. "||SuperDriveG2" (vacío = escritorio completo)


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_prefix="PLAT_", extra="ignore")

    host: str = "127.0.0.1"
    puerto: int = Field(8100, ge=1, le=65535)
    base_datos: Path = Path("plataforma.db")

    # En producción (detrás de HTTPS) tiene que ser true para que la cookie de sesión no viaje en claro.
    cookie_segura: bool = False
    duracion_sesion_h: float = Field(8, gt=0)
    origenes_permitidos: list[str] = []  # orígenes extra para los POST, ej. ["https://lab.midominio.com"]

    # --- Guacamole (extensión guacamole-auth-json) ---
    # URL que usa ESTE servidor para pedir el token (puede ser interna, ej. http://localhost:8080/guacamole).
    guacamole_url_interna: str = "http://localhost:8080/guacamole"
    # URL que abre el NAVEGADOR del alumno dentro del iframe.
    guacamole_url_publica: str = "http://localhost:8080/guacamole"
    # 32 caracteres hex (128 bits). Tiene que ser el mismo JSON_SECRET_KEY que tiene Guacamole.
    guacamole_clave: str = ""
    # Si es true, Guacamole graba cada sesión en video (en la carpeta /record del contenedor).
    grabar_sesiones: bool = True

    # Conexión RDP a la MiniPC. La contraseña solo la conoce este servidor: nunca llega al navegador.
    rdp_host: str = "host.docker.internal"
    rdp_puerto: int = 3389
    # UTNAdmin, la cuenta de la MiniPC, sin contraseña (decisión del 2026-11-27, ver CONTEXTO.md). Sin contraseña
    # Windows no deja entrar por RDP salvo con preparar-remoteapp.ps1 -PermitirSinContrasena.
    rdp_usuario: str = "UTNAdmin"
    rdp_password: str = ""
    rdp_seguridad: str = "nla"

    apps: list[AppRemota] = [
        AppRemota(nombre="SuperDrive G2", remote_app="||SuperDriveG2"),
        AppRemota(nombre="WPS", remote_app="||WPS"),
    ]

    # La telemetría se sirve a través de la plataforma en /telemetria/ (detrás del login), así que
    # solo tiene que escuchar en esta PC. Vacío = no se muestra.
    telemetria_url_interna: str = "http://127.0.0.1:8000"
    # Stream MJPEG (o foto JPEG) de la cámara IP, visto desde ESTE servidor. La plataforma lo sirve en /camara
    # (sin login): el navegador nunca habla con la cámara. Acepta usuario y contraseña en la URL
    # (http://usuario:clave@192.168.1.50/video.mjpg, autenticación básica). Vacío = no se muestra.
    camara_url: str = ""
    # O una webcam USB enchufada en ESTA PC (ej. Logitech C922): 0 = la primera. Tiene prioridad sobre camara_url.
    # Resolución y cuadros por segundo: cada espectador recibe ~ (KB por cuadro x fps). Usar un modo nativo de la
    # cámara (C922: 640x360, 864x480, 1280x720, 1920x1080...; si no, entrega otro y más lento). Medido con la C922:
    # 864x480 ~45 KB por cuadro -> ~3,5 Mbit/s a 10 fps; 640x360 ~28 KB -> ~2,2 Mbit/s; 1280x720 ~88 KB -> ~7 Mbit/s.
    camara_usb: int | None = None
    camara_ancho: int = 864
    camara_alto: int = 480
    camara_fps: int = Field(10, ge=1, le=30)

    # Archivos del alumno: al terminar el turno, lo que quedó en Documentos del usuario remoto se mueve a
    # carpeta_archivos/<alumno>/<fecha_hora del turno>/ y se descarga desde "Mis archivos".
    # Vacío = no se recolecta (ej. C:\Users\UTNAdmin\Documents en la MiniPC).
    carpeta_documentos: Path | None = None
    carpeta_archivos: Path = Path("archivos")

    @field_validator("camara_usb", mode="before")
    @classmethod
    def _usb(cls, v):
        return None if v is None or str(v).strip() == "" else v  # PLAT_CAMARA_USB= vacío = sin webcam

    @field_validator("carpeta_documentos", mode="before")
    @classmethod
    def _documentos(cls, v):
        # Vacío = desactivado. Sin esto Path("") sería la carpeta actual y se movería la propia plataforma.
        if v is None or str(v).strip() == "":
            return None
        if not Path(v).is_absolute():
            raise ValueError("PLAT_CARPETA_DOCUMENTOS tiene que ser una ruta completa (ej. C:\\Users\\UTNAdmin\\Documents)")
        return v

    # Turno: si el navegador del alumno deja de dar señales por este tiempo, el banco se libera.
    # 5 min: tolera cortes de conexión cortos sin perder el turno. Ojo: si el alumno se desconecta con el motor
    # andando, el tablero vuelve a cero recién a este tiempo.
    turno_expira_s: int = Field(300, ge=15)
