# Telemetría del banco de ensayos

App web para ver en vivo los datos que mide un Arduino en el banco de motores + variador CFW500,
y grabarlos a CSV. Es parte de la experiencia de laboratorio remoto: el alumno programa el variador
con SuperDrive G2 / WPS (vía Guacamole) y en otra pestaña ve qué está pasando en el motor.

**Solo lectura por diseño:** la app nunca le escribe al Arduino.

## Arquitectura

```mermaid
flowchart LR
  ARD["Arduino<br/>o simulador"] -- "USB serie" --> B["Backend Python / FastAPI<br/>valida cada línea (checksum)<br/>historial corto en memoria<br/>graba sesiones a CSV"]
  B -- "WebSocket" --> N["Navegador<br/>uPlot"]
```

- `app/protocol.py`: formato de las líneas y validación.
- `app/sources.py`: lectura del puerto serie (en un hilo aparte, con reconexión) y simulador. El simulador sigue
  una referencia de velocidad con rampas; desde la plataforma la fija el potenciómetro del tablero digital
  (`POST /api/simulador/referencia`, solo existe con el simulador: con el Arduino real la app no recibe órdenes).
- `app/hub.py`: recibe líneas, mantiene el estado y reparte a los navegadores.
- `app/recorder.py`: grabación a CSV.
- `app/main.py`: endpoints HTTP, WebSocket y cabeceras de seguridad.
- `app/static/`: frontend (HTML + JS sin framework, uPlot incluido localmente, no depende de Internet).
- `firmware/telemetria/`: sketch de ejemplo para el Arduino (plantilla, sensores a definir).

## Correrlo en Windows

Requiere Python 3.11 o superior.

```powershell
py -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
python -m app
```

Abrir http://127.0.0.1:8000. Por defecto arranca con el **simulador** (`LAB_FUENTE=simulador`),
así se puede desarrollar sin el banco. Para el Arduino real: `LAB_FUENTE=serial` y el COM correcto
(Administrador de dispositivos → Puertos COM y LPT).

Tests: `pytest`

## Protocolo Arduino → PC

Una línea ASCII por mensaje, terminada en `\n` (o `\r\n`), 115200 baudios:

```
H,t_ms,velocidad[rpm],corriente[A]*hh   encabezado (repetir cada ~2 s)
D,123456,1450.2,2.31*hh                 datos
```

- `t_ms`: `millis()` del Arduino.
- Nombres: letras, números y `_` (máx. 32). Unidad opcional entre corchetes.
- `hh`: XOR de todos los bytes antes del `*`, en 2 dígitos hexadecimales.
- Líneas con checksum incorrecto, cantidad de valores distinta al encabezado o valores no numéricos se descartan
  (se cuentan en el pie de la página).
- Si el encabezado cambia, la grabación en curso se cierra para no mezclar columnas.

## Seguridad

- **No tiene login propio: se accede a través de la plataforma** (`../plataforma`), que la sirve en `/telemetria/`
  solo a usuarios logueados y deja grabar solo a quien tiene el turno o a un docente. Por eso tiene que escuchar
  solo en `127.0.0.1` (el valor por defecto). No exponer el puerto 8000 a la red.
- `LAB_EMBEBER_EN=["'self'"]` permite que el portal la muestre en un iframe.
- Chequeo de `Origin` en el WebSocket y en los POST (evita que otra página abierta en el navegador
  dispare acciones), CSP estricta, sin `/docs`.
- Descarga de grabaciones con validación de nombre (sin path traversal).
- Textos que vienen del Arduino se insertan con `textContent` (sin XSS).

## Pendientes

- [ ] Definir sensores y escalas (y actualizar el firmware).
- [x] Login / roles (operador que graba vs. espectador): lo resuelve la plataforma.
- [ ] Correr como servicio de Windows (NSSM) para que arranque solo.
- [ ] Valores calculados (potencia, comparación con datos de placa) y marcas de eventos.

## Licencia

A definir (ver acuerdo con el laboratorio).
