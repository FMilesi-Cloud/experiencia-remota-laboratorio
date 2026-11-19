"""Configuración de la app. Se lee de variables de entorno o de un archivo .env.

Todas las variables llevan el prefijo LAB_ (ej: LAB_FUENTE=serial).
"""

from pathlib import Path
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_prefix="LAB_", extra="ignore")

    # De dónde vienen los datos: el Arduino real o un simulador para desarrollar sin hardware.
    fuente: Literal["serial", "simulador"] = "simulador"
    puerto_serie: str = "COM5"
    baudios: int = 115200

    # Por defecto solo escucha en la propia máquina. Para la intranet usar 0.0.0.0
    # (o la IP de la placa de red) y limitar con el firewall de Windows.
    host: str = "127.0.0.1"
    puerto: int = Field(8000, ge=1, le=65535)

    carpeta_grabaciones: Path = Path("grabaciones")
    # Corta la grabación automáticamente para no llenar el disco si alguien se olvida.
    max_grabacion_s: int = Field(2 * 60 * 60, ge=10)
    # "excel_ar" = separador ';' y coma decimal, para que Excel en español lo abra bien.
    formato_csv: Literal["excel_ar", "internacional"] = "excel_ar"

    historial_s: int = Field(30, ge=0, le=600)  # cuánto historial recibe un cliente al conectarse
    max_clientes: int = Field(10, ge=1, le=100)
    sin_datos_tras_s: float = Field(2.0, gt=0)  # después de esto sin muestras, se avisa en la UI

    # Orígenes extra permitidos para el WebSocket (además del mismo host). Ej: ["https://lab.midominio.com"]
    origenes_permitidos: list[str] = []
    # Páginas que pueden mostrar la telemetría dentro de un iframe. ["'self'"] = servida por la plataforma en /telemetria/
    embeber_en: list[str] = []

    # Solo para el simulador
    simulador_hz: float = Field(20.0, gt=0, le=200)
    # Tiempo de 0 a velocidad nominal (y de vuelta). El CFW500 real lo fija con P0100/P0101.
    # Corto para que el motor simulado siga al potenciómetro casi al instante.
    simulador_rampa_s: float = Field(1.0, gt=0, le=60)
