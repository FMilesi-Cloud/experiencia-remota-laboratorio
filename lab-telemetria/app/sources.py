"""Fuentes de líneas: el puerto serie real o un simulador.

Corren en un hilo aparte porque pyserial es bloqueante. Se comunican con el resto
de la app solo a través de dos callbacks (al_recibir_linea, al_cambiar_enlace),
que main.py redirige de forma segura al event loop de asyncio.

IMPORTANTE: ninguna fuente escribe al Arduino. La app es de solo lectura por diseño.
"""

from __future__ import annotations

import logging
import math
import random
import threading
import time
from typing import Callable

import serial

from .protocol import MAX_LARGO_LINEA, armar_linea

log = logging.getLogger(__name__)

AlRecibirLinea = Callable[[str], None]
AlCambiarEnlace = Callable[[str], None]  # "conectado" | "desconectado"


class FuenteSerie:
    def __init__(self, puerto: str, baudios: int, al_recibir_linea: AlRecibirLinea,
                 al_cambiar_enlace: AlCambiarEnlace) -> None:
        self.puerto = puerto
        self.baudios = baudios
        self.al_recibir_linea = al_recibir_linea
        self.al_cambiar_enlace = al_cambiar_enlace

    def correr(self, detener: threading.Event) -> None:
        espera = 1.0
        while not detener.is_set():
            try:
                with serial.Serial(self.puerto, self.baudios, timeout=1) as ser:
                    log.info("Puerto %s abierto", self.puerto)
                    self.al_cambiar_enlace("conectado")
                    espera = 1.0
                    while not detener.is_set():
                        crudo = ser.readline(MAX_LARGO_LINEA + 2)
                        if crudo:
                            self.al_recibir_linea(crudo.decode("ascii", errors="replace"))
            except serial.SerialException as e:
                # Arduino desenchufado, puerto ocupado por otro programa, etc.
                log.warning("Puerto %s no disponible: %s (reintento en %.0f s)", self.puerto, e, espera)
            self.al_cambiar_enlace("desconectado")
            detener.wait(espera)
            espera = min(espera * 2, 10.0)


class FuenteSimulada:
    """Imita un motor con variador que sigue una referencia de velocidad (el potenciómetro del tablero).

    El motor acelera/frena con una rampa, como el CFW500 (P0100/P0101): rampa_s es el tiempo de 0 a nominal. Genera líneas con el mismo protocolo
    que el Arduino, así el parser y todo el resto de la app se prueban de punta a punta sin hardware.
    """

    ENCABEZADO = "H,t_ms,velocidad[rpm],corriente[A],tension[V]"
    RPM_NOMINAL = 1450.0

    def __init__(self, hz: float, al_recibir_linea: AlRecibirLinea,
                 al_cambiar_enlace: AlCambiarEnlace, rampa_s: float = 1.0) -> None:
        self.periodo = 1.0 / hz
        self.rampa_s = rampa_s
        self.al_recibir_linea = al_recibir_linea
        self.al_cambiar_enlace = al_cambiar_enlace
        # 0..1 de la velocidad nominal. La cambia la plataforma (potenciómetro del tablero) desde otro
        # hilo; asignar un float es atómico, no hace falta lock.
        self.referencia = 0.0

    def _avanzar(self, rpm: float, dt: float) -> tuple[float, float]:
        """Mueve la velocidad hacia la referencia respetando las rampas. Devuelve (rpm, aceleración rpm/s)."""
        objetivo = self.referencia * self.RPM_NOMINAL
        if rpm < objetivo:
            nuevo = min(objetivo, rpm + self.RPM_NOMINAL / self.rampa_s * dt)
        else:
            nuevo = max(objetivo, rpm - self.RPM_NOMINAL / self.rampa_s * dt)
        return nuevo, (nuevo - rpm) / dt if dt > 0 else 0.0

    def correr(self, detener: threading.Event) -> None:
        self.al_cambiar_enlace("conectado")
        t0 = anterior = time.monotonic()
        ultimo_encabezado = -math.inf
        rpm = 0.0
        while not detener.is_set():
            ahora = time.monotonic()
            t = ahora - t0
            if t - ultimo_encabezado >= 2.0:
                self.al_recibir_linea(armar_linea(self.ENCABEZADO))
                ultimo_encabezado = t
            rpm, acel = self._avanzar(rpm, ahora - anterior)
            anterior = ahora
            girando = rpm > 1
            frec = 50.0 * rpm / self.RPM_NOMINAL
            # Corriente: magnetización en vacío + un extra proporcional a la aceleración.
            corriente = (1.2 + max(acel, 0) / self.RPM_NOMINAL * 3.0) if girando else 0.0  # +3 A con rampa de 1 s
            # Ley V/f con un pequeño boost a baja frecuencia.
            tension = (20 + 360 * frec / 50) if girando else 0.0
            ruido = random.gauss
            payload = (f"D,{int(t * 1000)},{max(rpm + ruido(0, 3), 0) if girando else 0:.1f},"
                       f"{max(corriente + ruido(0, 0.03), 0) if girando else 0:.2f},{max(tension + ruido(0, 1), 0) if girando else 0:.1f}")
            self.al_recibir_linea(armar_linea(payload))
            if random.random() < 0.01:
                self.al_recibir_linea("D,basura*00")  # simula una línea corrupta por ruido
            detener.wait(self.periodo)
        self.al_cambiar_enlace("desconectado")
