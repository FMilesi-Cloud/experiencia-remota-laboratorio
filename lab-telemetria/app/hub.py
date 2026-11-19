"""Centro de la app: recibe líneas, valida, guarda historial, graba y reparte a los navegadores.

Todo lo de esta clase corre en el event loop de asyncio (un solo hilo), así que no
necesita locks. Las fuentes (que corren en otro hilo) llegan acá vía call_soon_threadsafe.
"""

from __future__ import annotations

import asyncio
import logging
import time
from collections import deque
from dataclasses import asdict

from .config import Settings
from .protocol import Datos, Encabezado, ErrorProtocolo, parsear_linea
from .recorder import Grabador

log = logging.getLogger(__name__)

TAM_COLA_CLIENTE = 500  # si un cliente se atrasa más que esto, se le descartan mensajes


class Hub:
    def __init__(self, settings: Settings, grabador: Grabador) -> None:
        self.s = settings
        self.grabador = grabador
        self.encabezado: Encabezado | None = None
        self.historial: deque[dict] = deque()
        self.clientes: set[asyncio.Queue] = set()
        self.enlace = "desconectado"
        self._ultima_muestra_mono: float | None = None
        self.lineas_ok = 0
        self.lineas_invalidas = 0
        self.mensajes_descartados = 0

    # --- Entrada (desde la fuente) ---

    def recibir_linea(self, linea: str) -> None:
        try:
            msg = parsear_linea(linea)
        except ErrorProtocolo as e:
            self.lineas_invalidas += 1
            log.debug("Línea descartada (%s): %r", e, linea[:80])
            return

        if isinstance(msg, Encabezado):
            self.lineas_ok += 1
            if msg != self.encabezado:
                log.info("Nuevo encabezado: %s", [c.nombre for c in msg.campos])
                self.encabezado = msg
                self.historial.clear()
                # Si cambian los campos a mitad de una grabación, el CSV quedaría inconsistente.
                self.grabador.detener("cambiaron los campos que envía el Arduino")
                self._difundir(self._msg_encabezado())
            return

        assert isinstance(msg, Datos)
        if self.encabezado is None or len(msg.valores) != len(self.encabezado.campos):
            self.lineas_invalidas += 1
            return
        self.lineas_ok += 1
        ts = time.time()
        self._ultima_muestra_mono = time.monotonic()
        muestra = {"tipo": "muestra", "ts": ts, "t": msg.t_ms, "v": list(msg.valores)}
        self.historial.append(muestra)
        while self.historial and ts - self.historial[0]["ts"] > self.s.historial_s:
            self.historial.popleft()
        self.grabador.escribir(ts, msg.t_ms, list(msg.valores))
        self._difundir(muestra)

    def cambiar_enlace(self, estado: str) -> None:
        if estado != self.enlace:
            log.info("Enlace: %s", estado)
            self.enlace = estado

    # --- Salida (hacia los navegadores) ---

    def registrar(self) -> asyncio.Queue | None:
        if len(self.clientes) >= self.s.max_clientes:
            return None
        cola: asyncio.Queue = asyncio.Queue(maxsize=TAM_COLA_CLIENTE)
        self.clientes.add(cola)
        cola.put_nowait(self.estado())
        if self.encabezado:
            cola.put_nowait(self._msg_encabezado())
            cola.put_nowait({"tipo": "historial", "muestras": list(self.historial)[-TAM_COLA_CLIENTE + 10:]})
        return cola

    def desregistrar(self, cola: asyncio.Queue) -> None:
        self.clientes.discard(cola)

    def _difundir(self, msg: dict) -> None:
        for cola in self.clientes:
            try:
                cola.put_nowait(msg)
            except asyncio.QueueFull:
                # Mejor perder muestras en un cliente lento que trabar a todos.
                self.mensajes_descartados += 1

    def _msg_encabezado(self) -> dict:
        assert self.encabezado is not None
        return {"tipo": "encabezado", "campos": [asdict(c) for c in self.encabezado.campos]}

    def estado(self) -> dict:
        recibiendo = (self._ultima_muestra_mono is not None
                      and time.monotonic() - self._ultima_muestra_mono < self.s.sin_datos_tras_s)
        return {
            "tipo": "estado",
            "enlace": self.enlace,
            "recibiendo_datos": recibiendo,
            "fuente": self.s.fuente,
            "grabacion": self.grabador.estado(),
            "clientes": len(self.clientes),
            "lineas_ok": self.lineas_ok,
            "lineas_invalidas": self.lineas_invalidas,
        }

    async def bucle_estado(self) -> None:
        """Manda el estado a todos una vez por segundo (detecta 'sin datos', avance de la grabación, etc.)."""
        while True:
            await asyncio.sleep(1.0)
            self._difundir(self.estado())

    def notificar_estado(self) -> None:
        self._difundir(self.estado())
