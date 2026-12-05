# Contexto del proyecto: experiencia remota de laboratorio

Documento vivo. Se actualiza con cada avance. Lo más nuevo va primero en la Bitácora.

## Objetivo

Que alumnos de otras sedes hagan una práctica de programación de motores con el banco del laboratorio
(variador WEG CFW500) desde el navegador, sin instalar nada. Detalle completo en `Propuesta experiencia remota.pdf`.

## Piezas y carpetas

| Carpeta | Qué es | Estado |
|---|---|---|
| `banco/` | **Versión mínima para publicar (desde 2026-12-03):** una página sin login con datos del motor, parámetros del CFW500 por Modbus (leer/escribir), descarga del CSV, cámara y tablero. FastAPI :8200. | Probada con el simulador; falta el CFW500 real |
| `plataforma/` | Web principal: login, turno (un usuario a la vez), portal con apps + cámara + telemetría. FastAPI. | v1 funcionando, probada desde el celular |
| `plataforma/guacamole/` | Guacamole en Docker, sin base de datos (login único vía guacamole-auth-json). | Funcionando |
| `plataforma/windows/` | Scripts para publicar apps (RemoteApp), cerrar sesiones colgadas y restringir el usuario de Windows. | Probado con Word |
| `lab-telemetria/` | App que lee el Arduino por USB, grafica en vivo y graba CSV. La plataforma la sirve en `/telemetria/` detrás del login. | v1 con simulador |
| `prueba-word/` | Prueba de concepto original de Guacamole + Word (con PostgreSQL). La reemplaza `plataforma/guacamole/`; se conservan la guía y el `.reg`. | Histórico |

```mermaid
flowchart LR
  A["Celular / PC del alumno"] --> P["Plataforma :8100<br/>login · turno · tablero · archivos"]
  P -- "token cifrado" --> G["Guacamole :8080"]
  G -- "RDP RemoteApp" --> W["Windows · usuario estándar<br/>SuperDrive G2 / WPS"]
  P -- "proxy /telemetria" --> T["Telemetría 127.0.0.1:8000<br/>Arduino o simulador"]
  C["Cámara IP (pendiente)"] -.-> A
```

Más diagramas en [`docs/DIAGRAMAS.md`](docs/DIAGRAMAS.md).

## Decisiones tomadas (y por qué)

- **Cambio de rumbo (2026-12-03, pedido del profesor): versión mínima en `banco/`.** El alumno tiene que conectarse
  al variador, **leer y modificar parámetros y leer las variables de funcionamiento**, sin usar SuperDrive G2 ni WPS.
  Por eso: sin escritorio remoto (Guacamole/RemoteApp), sin acceso a la computadora, sin login y sin turnos (los da
  la plataforma de CONFEDI/UBA). El CSV se descarga directo desde la página. Objetivo: publicar algo funcionando y
  pedir la IP pública. `plataforma/` y `lab-telemetria/` quedan como estaban, pero no se usan en este camino.
  - **Modbus RTU propio** (`banco/app/variador.py`, ~60 líneas: funciones 03 y 06 con CRC) por el conversor USB-RS485
    que antes usaba SuperDrive. Sin dependencias nuevas (pyserial ya estaba). Las variables salen del propio
    variador (P0001..P0009), no del Arduino.
  - **Seguridad sin login:** solo se escriben los parámetros de la lista de `banco/app/parametros.py` y dentro de su
    rango (el variador valida además el rango exacto); chequeo de origen contra CSRF; cada escritura queda en el log
    con la IP. **Riesgo aceptado por ahora:** quien tenga la dirección puede escribir parámetros; antes de la IP
    pública hay que decidir cómo se cierra (link con clave desde la plataforma de turnos o Cloudflare Access).
  - El **tablero digital sigue simulado**: con el CFW500 real no mueve nada (la pantalla del CFW500 dibujado sí muestra
    las variables reales).
- **Plataforma como app aparte** de la telemetría. La telemetría se ve dentro del portal en un iframe.
- **La telemetría no tiene login propio: la plataforma hace de puerta.** La sirve en `/telemetria/` (HTTP + WebSocket)
  solo a usuarios logueados; la telemetría escucha solo en `127.0.0.1`. Así hay un solo login, un solo origen
  (simplifica Cloudflare en la Etapa 2) y el código de la telemetría no cambia. Ver: cualquier logueado;
  grabar: quien tiene el turno o un docente.
- **Login único con Guacamole** mediante la extensión oficial guacamole-auth-json. El alumno entra solo a la plataforma,
  la contraseña de Windows queda en el servidor y nunca llega al navegador, y Guacamole no necesita PostgreSQL.
- **Cuentas creadas por un admin** (`python -m app usuario crear ...`), roles alumno y docente. Más adelante,
  Cloudflare Access con mail institucional por delante.
- **Turno:** lo toma el primero que llega. Se libera solo si el navegador deja de dar señales por 5 min (antes 90 s; cambiado el 2026-11-27). El docente puede
  tomar el control. Al liberarse, se cierra la sesión de Guacamole y se corta el RDP.
- **Usuario remoto en la MiniPC: `UTNAdmin`, sin contraseña** (decisión del usuario, 2026-11-27, después de
  advertirle los riesgos; antes era `lab-remoto`, estándar con contraseña). Windows bloquea el RDP de cuentas sin
  contraseña (`LimitBlankPasswordUse=1`): `preparar-remoteapp.ps1 -PermitirSinContrasena` lo desactiva para toda la PC.
  Costos: cualquiera que llegue al 3389 entra como `UTNAdmin`; si es administrador, el alumno tiene control total
  (capas 3 y 4 de `RESTRICCIONES.md` no lo frenan, puede leer los `.env`); `restringir-usuario.ps1` también le
  bloquearía la consola al que administra con esa cuenta; "Mis archivos" mueve todo lo de sus Documentos al terminar
  cada turno. En la PC de desarrollo la prueba sigue con `prueba-remota`. El inicio rápido (`INICIAR.cmd`, para
  probar en cualquier PC) sigue creando `lab-remoto` con contraseña aleatoria.
- **Solo ciertas apps:** se arma en capas (ver `plataforma/windows/RESTRICCIONES.md`).
- **Gemelo digital del tablero** (panel "Tablero" del portal), según [`docs/img/foto-tablero.jpg`](docs/img/foto-tablero.jpg) con las correcciones del
  2026-11-07: **4 llaves** (2x2; el CFW500 tiene 4 entradas digitales DI1..DI4), 3 testigos rojos que en el gemelo son
  **botones táctiles**, **potenciómetro en la perforación junto a los testigos** y el CFW500 al centro.
  Sin el punto blanco de arriba, el conversor USB ni el conector. El estado vive en el servidor (`/api/tablero`): todos ven lo
  mismo y solo quien tiene el turno (o un docente) lo cambia. **Hoy es simulado: no mueve nada físico.** Para que actúe
  sobre el tablero real hace falta hardware (relés/salidas) y una revisión de seguridad (parada de emergencia,
  enclavamientos, qué pasa si se corta la conexión).
- **Potenciómetro → motor simulado:** con `LAB_FUENTE=simulador`, el potenciómetro fija la velocidad de referencia
  (0-100 % de 1450 rpm) y el motor simulado acelera/frena con una rampa (`LAB_SIMULADOR_RAMPA_S`, 1 s por
  defecto; el CFW500 real usa P0100/P0101). **El valor se manda mientras se arrastra la perilla** (hasta 10 por
  segundo), no al soltar: permite "dibujar" formas de onda en la velocidad. La plataforma se lo
  manda a la telemetría por `POST /api/simulador/referencia` (solo existe con el simulador; con el Arduino real la
  telemetría sigue siendo de solo lectura).
- **Pantalla del CFW500 navegable** con el dial central (▲/▼), **solo lectura** (no se tocan parámetros: a confirmar
  con el profesor si los alumnos deberían poder). Muestra los parámetros de lectura reales del CFW500: P0001
  referencia, P0002 velocidad, P0003 corriente, P0005 frecuencia, P0007 tensión. Cada usuario navega su propia
  pantalla. La frecuencia se calcula de la velocidad (no se mide).
- **La telemetría ya no muestra frecuencia** (el simulador dejó de mandarla).
- **Al terminar un turno el tablero vuelve a cero** (llaves abiertas, botones apagados, potenciómetro en 0 → motor
  detenido), sea por el botón, por cerrar sesión, por 5 min sin señales del navegador o porque lo toma un docente.
  Es el "perro guardián": si se corta la conexión del alumno, el motor se para solo.
- **Archivos del alumno ("Mis archivos") en vez de OneDrive.** Todos usan el mismo usuario de Windows
  (`lab-remoto`), así que con OneDrive cada uno vería lo de todos. En cambio: (1) `restringir-usuario.ps1` redirige
  Escritorio, Descargas, Imágenes, Música y Videos a Documentos y le quita escritura en la carpeta Pública;
  (2) al terminar el turno la plataforma **mueve** Documentos de `lab-remoto` a `archivos/<alumno>/<AAAA-MM-DD_HHMM>/`
  (fuera de su alcance) y Documentos queda vacío para el siguiente; los archivos abiertos se reintentan a los
  30 s, 1,5 min y 3,5 min (la sesión de Windows se cierra al minuto); (3) las grabaciones de telemetría que hizo en su
  turno se cortan y se copian a `.../telemetria/`; (4) el panel **Mis archivos** del portal las lista y descarga;
  el docente puede ver las de cualquier alumno. Config: `PLAT_CARPETA_DOCUMENTOS` (vacía = desactivado).
  En la versión final hosteada cambia solo dónde se guardan (la MiniPC los sube al servidor al terminar el turno).
- **Para que el potenciómetro maneje el variador real** (pendiente de hardware): la referencia tiene que llegar al
  CFW500 por la entrada analógica AI1 (0-10 V generada por la MiniPC/Arduino) o por Modbus (pero el RS485 lo usan
  SuperDrive/WPS). La latencia esperable en red local es de décimas de segundo, más la rampa del propio variador.
  **Seguridad:** si se corta la conexión con la perilla arriba, la referencia queda en el último valor; hace falta un
  "perro guardián" que la lleve a 0 si deja de llegar el latido del navegador.
- **Layout personalizable** (se recuerda por navegador): divisor arrastrable entre la app y la columna derecha
  (o flechas del teclado; doble clic restablece), minimizar/maximizar cada panel, pantalla completa para la app
  remota y botón "Restablecer vista".

## Cómo está armada la prueba en la PC de desarrollo (noviembre 2026)

- IP en la wifi: `<IP de la PC>` (red marcada como privada).
- Se entra a la plataforma en `http://<IP de la PC>:8100` con el usuario `prueba` (docente). Su contraseña está en el
  comentario de `plataforma/.env`.
- RDP: usuario de Windows `prueba-remota` (estándar, en el grupo "Usuarios de escritorio remoto").
- Firewall: regla "Plataforma lab prueba" para los puertos 8000, 8080 y 8100, solo en redes privadas.
- Archivos `.env` (no van a git): `plataforma/.env`, `plataforma/guacamole/.env`, `lab-telemetria/.env`.
- Windows Pro admite una sola sesión: al conectar desde el celular, la sesión local se bloquea.

**Al terminar las pruebas:** `Remove-NetFirewallRule -DisplayName "Plataforma lab prueba"` (como admin), volver
`PLAT_HOST`, `LAB_HOST` y `GUAC_ESCUCHAR` a `127.0.0.1`, y `docker compose down` en `plataforma/guacamole`.

## Bitácora

### 2026-11-06
- Se creó `plataforma/` (login, turno, portal, integración Guacamole). Tests: 3 en plataforma y 27 en telemetría, todos pasan.
- Se probó contra Guacamole real en Docker: token, revocación y apertura sin segundo login, todo OK.
- Prueba desde el celular por wifi conectando por RDP como `prueba-remota`: **funciona**, se ve el escritorio completo.
- Se empezó a limitar a ciertas apps: plataforma configurada para abrir solo Word como RemoteApp (`||Word`),
  y se creó `plataforma/windows/restringir-usuario.ps1`. Falta: aplicar `word-remoteapp.reg`, probar, y luego
  correr el script sobre `prueba-remota`.
- **Se volvió atrás** a escritorio completo, sin limitar a una app (`PLAT_APPS=[{"nombre": "Escritorio", "remote_app": ""}]`),
  a pedido del usuario. El script y `RESTRICCIONES.md` quedan en la carpeta para retomarlo; no se aplicaron.
- **Se retomó la versión con Word.** La prueba anterior había dado pantalla negra por dos causas: Word no estaba
  publicado (el `.reg` no se había aplicado) y `prueba-remota` tenía 2 sesiones de escritorio desconectadas
  (IDs 15 y 16) a las que RemoteApp se enganchaba. Se creó `plataforma/windows/preparar-remoteapp.ps1`, que publica
  los `.reg`, configura Windows para cerrar las sesiones desconectadas al minuto (`MaxDisconnectionTime`) y cierra
  las sesiones colgadas. Falta correrlo y probar.
- Primera corrida del script: publicó Word pero se cortó ahí (bug: `reg import` escribe en stderr y Windows
  PowerShell 5.1 con `ErrorActionPreference=Stop` lo toma como error). Corregido llamándolo por `cmd /c`.
  Hay que volver a correrlo para que configure `MaxDisconnectionTime` y cierre las sesiones 15 y 16.
- Segunda corrida OK: Word publicado, `MaxDisconnectionTime=60000` (1 min), sesiones viejas cerradas.
  Verificado con `query user`.
- **Prueba desde el celular: se abre solo Word (RemoteApp), sin escritorio. Funciona.** Capas 1 y 2 de
  `RESTRICCIONES.md` probadas. Próximo: capa 3 (`restringir-usuario.ps1`).
- Se detectó que `MaxDisconnectionTime` no se aplicaba: la sesión 17 de `prueba-remota` siguió desconectada más de
  4 min. Causa probable: el servicio de Escritorio Remoto no relee una política escrita directo en el registro hasta
  que corre `gpupdate`. Se agregó `gpupdate /target:computer /force` a `preparar-remoteapp.ps1`.
  `restringir-usuario.ps1` ahora cierra la sesión del usuario si está abierta (antes frenaba). Hay que correr ambos.
- Se corrieron ambos (18:57). **Probado desde el celular:** desde Word → Abrir → `C:\Windows\System32\cmd.exe`
  queda **bloqueado**. Word sigue funcionando. Al terminar el turno, la sesión de `prueba-remota` se cerró sola
  a los 71 s (desconexión 19:01:41 → cierre 19:02:52), así que `gpupdate` fue la solución. Capas 1 a 5 probadas en esta PC.
- Fin de la prueba por wifi: se borró la regla del firewall y los tres servicios volvieron a escuchar solo en
  `127.0.0.1` (verificado). Siguen activos en esta PC: Escritorio Remoto, `prueba-remota` en el grupo RDP, Word
  publicado como RemoteApp, cierre de sesiones al minuto y restricciones sobre `prueba-remota`.
- **Telemetría detrás del login de la plataforma.** Proxy `/telemetria/` (páginas, API y WebSocket) en
  `plataforma/app/main.py`; la telemetría pasó sus rutas a relativas (`app.js`) y usa `LAB_EMBEBER_EN=["'self'"]`.
  Grabar solo con turno o rol docente. Config nueva: `PLAT_TELEMETRIA_URL_INTERNA` (reemplaza `PLAT_TELEMETRIA_URL`).
  Test nuevo `tests/test_telemetria_proxy.py` (4 tests plataforma + 27 telemetría, todos pasan). Probado en el
  navegador: sin login → 401; con login el portal muestra "Recibiendo datos" vía proxy.
- Bug encontrado al probar: Chrome cacheaba el portal sin revalidar y seguía usando la CSP vieja. Se agregó
  `Cache-Control: no-cache` a todas las respuestas de la plataforma.
- Kit para la MiniPC: `INSTALACION-MINIPC.md` (guía paso a paso), `plataforma/windows/instalar-servicios.ps1`
  (tareas al inicio de Windows como SYSTEM, protege la carpeta: los `.env` tienen secretos que el alumno no debe
  poder leer) y `preparar-remoteapp.ps1 -App "Alias=ruta.exe"`. Falta la prueba en seco del instalador.
- Demo para el profesor desde una PC del laboratorio: plataforma y Guacamole abiertos de nuevo a la wifi de la facultad
  (`<IP de la PC>`). La telemetría queda en `127.0.0.1` (pasa por la plataforma), así que el firewall solo necesita
  los puertos 8100 y 8080. Al terminar: borrar la regla y volver `PLAT_HOST`/`GUAC_ESCUCHAR` a `127.0.0.1`.
  **Funcionó:** se entró a la plataforma desde la computadora del laboratorio.
  Cerrado después de la demo: regla del firewall borrada y los tres servicios en `127.0.0.1` (verificado).

### 2026-11-07
- **Gemelo digital del tablero** (`plataforma/app/static/tablero.js`, SVG) y **layout personalizable**
  (`portal.js`, `styles.css`). Backend: `GET/POST /api/tablero` en `main.py` (en memoria, modo simulado);
  `puede_grabar` pasó a llamarse `puede_operar` (turno o docente). Test nuevo `test_tablero_solo_con_turno`
  (5 tests plataforma pasan). Probado en el navegador: llaves, botones, potenciómetro (arrastre/rueda/flechas),
  display con frecuencia en vivo, maximizar, minimizar, divisor y que la vista se recuerde al recargar.
  No probado todavía: la pantalla completa con una app abierta.
- Bugs encontrados al probar: (1) la CSP bloquea atributos `style` en el SVG → las palancas giraban mal; se usa
  `transform` de SVG. (2) Un panel minimizado seguía ocupando lugar por especificidad CSS; corregido.
- Correcciones al tablero pedidas: 4 llaves, potenciómetro en la perforación junto a los testigos, sin punto
  blanco ni USB. El potenciómetro ahora maneja el motor simulado (antes el simulador repetía un ciclo fijo de 20 s
  e ignoraba el potenciómetro). Pantalla del CFW500 navegable (P0001/2/3/5/7). Telemetría sin frecuencia.
  Tests: 28 telemetría (nuevo `test_simulador_sigue_al_potenciometro`) y 5 plataforma (el de integración verifica
  que la referencia llega a la telemetría). Probado en el navegador: pot 100 % → 1448 rpm; pot 0 → 728 rpm a los 2 s
  y 0 a los 5 s; el dial recorre los 5 parámetros.
- Sin el conector en el tablero. Potenciómetro **en vivo mientras se arrastra** (máx. 10 envíos/s; log del
  potenciómetro en debug). Rampa del simulador configurable, 1 s por defecto (con 5 s cualquier movimiento quedaba
  como un pico). Corriente simulada al acelerar escalada (con rampa corta daba ~11 A; ahora ≤ ~4 A).
  Probado: arrastrando una onda de 2 s de período durante 4 s sin soltar, la telemetría registró 65 muestras
  siguiendo la onda (picos ~1140-1400 rpm, valles ~260-350 rpm). Tests: 28 telemetría + 5 plataforma.
- **Mis archivos** (`plataforma/app/archivos.py`, endpoints `/api/archivos`, panel en el portal) y redirección de
  carpetas en `restringir-usuario.ps1`. Seguridad: los nombres de usuario ahora deben empezar con letra o número
  (son nombres de carpeta: nada de `..`); `PLAT_CARPETA_DOCUMENTOS` vacía se interpretaba como la carpeta actual
  (¡movería la plataforma!): ahora vacía = desactivado y exige ruta absoluta. Tests: 8 plataforma (nuevos:
  `test_archivos.py` con archivo abierto/bloqueado, `test_mis_archivos`, grabación copiada al terminar el turno).
  Probado en el navegador con una carpeta de prueba como Documentos (`plataforma/prueba-documentos`, porque en la
  PC de desarrollo la plataforma no tiene permiso sobre el perfil de `prueba-remota`; en la MiniPC corre como SYSTEM).
  No probado: `restringir-usuario.ps1` con la redirección de carpetas (requiere correrlo como administrador).
- Bug encontrado al probar: al terminar el turno el motor seguía girando (potenciómetro en 70 %). Ahora el
  tablero vuelve a cero al liberar el turno; verificado: 1156 rpm → 0 en 2 s.
- Bug de layout: un panel de la derecha maximizado no ocupaba toda la altura (especificidad CSS); corregido.

### 2026-11-19
- **Publicado en GitHub (repositorio público)** con documentación completa: `README.md` (estado, arquitectura,
  recorrido de una sesión, piezas, seguridad, limitaciones), 9 diagramas en `docs/DIAGRAMAS.md` y
  `docs/diagrams/*.html` (se regeneran con `python docs/diagrams/generar.py`) y capturas reales en `docs/img/`.
  Los diagramas ASCII de los README se reemplazaron por Mermaid. Las imágenes se movieron a `docs/img/`.
  No se suben: `.env`, `*.db`, `archivos/`, grabaciones, logs ni entornos de Python (`.gitignore` en la raíz).
- Hallazgo al sacar las capturas: con un usuario logueado en la consola, al conectar por RDP Windows 11 Pro pregunta
  "Otro usuario ya inició sesión... ¿desea iniciar sesión de todas maneras?" (una sola sesión a la vez). En la
  MiniPC nadie debe quedar logueado en la consola. Captura en `docs/img/limite-una-sesion.png`.
- **Inicio rápido para que lo pruebe el profesor:** `INICIAR.cmd` / `DETENER.cmd` en la raíz y los scripts en
  `inicio-rapido/` (`iniciar.ps1`, `configurar-windows.ps1` con la parte de administrador, `detener.ps1`). Detecta o
  instala Python (3.12 por usuario, con winget o desde python.org), crea entornos e instala dependencias, genera los
  `.env` y la clave de Guacamole, crea los usuarios `profe`/`alumno1`/`alumno2` (contraseñas en
  `CREDENCIALES-PRUEBA.txt`, fuera de git), arranca Docker si está apagado (ofrece instalarlo si falta), opcionalmente
  abre el firewall y crea `lab-remoto` con Escritorio Remoto, levanta todo y termina con un resumen de direcciones,
  usuarios y tareas manuales. En una instalación nueva usa el escritorio completo (no hace falta publicar apps) y deja
  `PLAT_CARPETA_DOCUMENTOS` vacío (una PC común no puede leer el perfil de otro usuario).
  Probado en esta PC con `-SinPreguntas`: todo OK de punta a punta (login de `profe`, turno, potenciómetro → 1448 rpm,
  Guacamole responde) y `DETENER` apaga todo. Bugs encontrados al probar: (1) el lanzador `py` de Python 3.14 se
  quedaba esperando respuesta al pedirle una versión no instalada (`py -3.12`): ahora usa `py -3`/`python` con
  entrada vacía; (2) elegía la IP de la VPN Radmin en vez del wifi: ahora prefiere placas físicas.
  **No probado:** la instalación de Python y de Docker en una PC que no los tenga, y la parte de administrador
  (`configurar-windows.ps1`: firewall y usuario `lab-remoto`), para no crear usuarios en esta PC.

### 2026-11-27
- Revisión del estado: repo limpio y al día con GitHub; tests 8 plataforma + 28 telemetría, todos pasan.
- **Plan de pendientes** en [`PLAN-PENDIENTES.md`](PLAN-PENDIENTES.md): orden por dependencias (probar lo hecho en
  esta PC → decisiones del laboratorio en paralelo → MiniPC → Arduino y cámara → App Control, cámara por la
  plataforma y Cloudflare → reserva de turnos y tablero real) y checklist de pruebas de la fase A.
  Hallazgo: la cámara hoy se pide directo desde el navegador del alumno; para la Etapa 2 tiene que pasar por la
  plataforma (`/camara`), como la telemetría.
- **Reserva de turnos, historial y reinicio sin cortes** (pendientes de código 1, 2 y 8 del plan).
  - `plataforma/app/datos.py` (nuevo): sesiones (la cookie se guarda como hash SHA-256), turno, tablero, grabaciones
    en curso, historial y reservas en `plataforma.db`. Un reinicio del servidor ya no desloguea a nadie ni le saca el
    turno; el que lo tenía vuelve a tener 90 s para dar señales. **Sin turno, el tablero arranca en cero.**
  - **Reservas:** solo el docente las crea/borra (panel **Turnos**). Durante la franja solo ese usuario o un docente
    toma el banco; si otro lo tenía, su turno se cierra al empezar ("empezó otra reserva") y el portal le muestra
    desde antes "Tenés el banco hasta las HH:MM". El alumno ve las franjas pero no de quién son. No se superponen.
    Las horas viajan como segundos epoch (el navegador convierte su hora local).
  - **Historial:** cada turno terminado (quién, inicio, fin, motivo, grabaciones). El alumno ve los suyos; el docente
    todos.
  - Bug de raíz corregido de paso: si un turno vencía y otro lo tomaba antes de que pasara el vigilante (cada 5 s),
    el turno viejo se pisaba sin cortar Guacamole ni guardar sus archivos. Ahora `tomar` lo cierra bien primero.
  - El chequeo de `Origin` (CSRF) pasó de solo POST a todo lo que no sea GET/HEAD (por el DELETE de reservas).
  - Tests: 11 plataforma (nuevo `tests/test_turnos.py`: reinicio, historial, reservas). Probado en el navegador con
    una base aparte: reservar desde el formulario, aviso de superposición, vista del alumno y reinicio del servidor
    con un alumno en turno (sigue logueado y con el banco).
- **Actualizar una instalación: `ACTUALIZAR.cmd`** (`inicio-rapido/actualizar.ps1`). Baja la última versión de `main`
  (con git si la carpeta es un clon; si no, el ZIP de GitHub con respaldo del código en `<carpeta>-respaldo`), detiene,
  instala dependencias, avisa de opciones nuevas en `.env.example`, arranca y verifica; **si la versión nueva no
  responde, vuelve sola a la anterior**. No toca `.env`, `plataforma.db` ni archivos de alumnos; no actualiza si hay
  archivos del proyecto modificados en esa PC. Modo servicio (MiniPC, pide admin y usa `safe.directory` porque la
  carpeta queda a nombre de Administradores) o modo prueba (vuelve a correr `iniciar.ps1`). A `iniciar.ps1` se le agregó
  `exit 0` explícito (si no, el código de salida podía ser el de un comando anterior).
  Probado con un repo remoto de prueba: v1 → v2 OK con `.env` y base intactos; v3 rota → **bug**: dijo "ACTUALIZADO"
  sin volver atrás (la salida de `docker compose` contaminaba el valor de retorno de la función: una lista es
  "verdadera" en PowerShell); corregido con `Out-Host`; con el arreglo, v5 rota → volvió sola a v4 y quedó andando.
  No probado todavía: el modo ZIP y el modo servicio (MiniPC).
- **Cámara detrás del login** (`/camara`, `main.py`): la plataforma pide el stream a la cámara y lo pasa tal cual
  (MJPEG o foto), solo a usuarios logueados. El navegador nunca habla con la cámara: `PLAT_CAMARA_URL` pasa a ser la
  dirección que ve el servidor (admite usuario y contraseña en la URL) y la CSP ya no incluye su origen. Así funciona
  igual por Cloudflare sin exponerla. Límite (`ponytail`): una conexión a la cámara por espectador; las cámaras
  admiten 4 a 10. Test nuevo `test_camara.py` con una cámara MJPEG falsa con autenticación (12 tests plataforma).
  Probado en el navegador con una cámara falsa que alterna dos imágenes: el panel muestra el video en vivo y el
  navegador no hizo ningún pedido a la cámara.
- **Lista blanca de ejecutables:** `plataforma/windows/lista-blanca.ps1` (App Control for Business; en esta PC con
  Windows 11 Pro están `ConfigCI` y `CiTool`). Base `DefaultWindows_Audit` + drivers instalados (por firmante) +
  reglas por carpeta (Archivos de programa, carpeta del proyecto, Python de los `.venv`, `-Permitir`). Modos:
  auditoría (por defecto), `-Revisar` (eventos 3076/3077), `-Aplicar`, `-Quitar`. Vale para toda la PC.
  Probado sin instalar (no corre como admin acá): arma la política, la convierte a `.cip`; el escaneo de drivers tarda
  ~70 s. Bug encontrado al probar: `New-CIPolicy -Rules` no acepta un arreglo de arreglos (cada
  `New-CIPolicyRule` devuelve uno); se arma la lista con `+=`. **No probado:** instalarla con `CiTool` ni el bloqueo
  real (MiniPC). En esta PC el Python es por usuario (`AppData`): ahí la regla por carpeta no valdría; el script avisa.
- **La cámara es una Logitech C922 (webcam USB, no IP).** No transmite por la red: la lee la plataforma en la PC donde
  está enchufada (la MiniPC). `app/camara.py`: una sola captura con OpenCV (`opencv-python-headless`, DirectShow,
  pidiéndole MJPEG a la cámara) compartida por todos los que miran, reencodada a JPEG y servida en el mismo `/camara`
  detrás del login. La cámara se prende solo mientras alguien mira (sin espectadores se suelta y se apaga la luz).
  Config: `PLAT_CAMARA_USB=0` (tiene prioridad sobre `PLAT_CAMARA_URL`), `PLAT_CAMARA_ANCHO/ALTO/FPS` (864x480 a 10 fps
  por defecto, ~3,5 Mbit/s por espectador). Tests: 14 plataforma (webcam falsa: apagada sin espectadores, JPEG reales,
  corta si la cámara deja de mandar).
  **Probado con la C922 real** enchufada en esta PC (índice 1; el 0 es la cámara integrada de la notebook):
  - Bug encontrado: con el orden MJPEG → resolución → FPS, la C922 quedaba en YUY2 a 5,5 fps en 1080p. El orden
    correcto es resolución → MJPEG y no pedirle FPS (eso la vuelve a YUY2); el ritmo lo maneja la plataforma.
  - 960x540 no es un modo nativo (entregaba 1024x576 a 17 fps): el valor por defecto pasó a 864x480.
  - Medido en vivo por `/camara`: 10 cuadros/s, 46 KB por cuadro, 3,8 Mbit/s por espectador; el video se ve en el
    portal; sin cookie da 401; la cámara se prende al abrir el portal y se apaga ~2 s después de salir.
  - De paso, bug previo corregido: al cerrar la página, el proxy de la telemetría tiraba una traza
    (`WebSocketDisconnect` al cerrar un WebSocket ya cerrado). Queda un `ConnectionResetError 10054` de asyncio al
    cortar el video: ruido conocido de Python en Windows, sin efecto.
  - Tests: 14 plataforma + 28 telemetría, todos pasan.
  - **Decisión: `/camara` sin login** (pedido del usuario: igual hay que estar logueado para usar la plataforma).
    Advertido el costo: en la red local cualquiera que sepa la dirección ve la cámara sin usuario; desde Internet la
    cubre Cloudflare Access. Para volver atrás: `sesion_actual(request)` en `ver_camara`.
  **No probado:** que el servicio como SYSTEM pueda abrir la webcam en la MiniPC (hay que permitir el acceso a la
  cámara a aplicaciones de escritorio en la privacidad de Windows).
- **Flujo de trabajo:** la MiniPC sigue solo a `main`; las iteraciones van en otra rama (`desarrollo`) y pasan a `main`
  cuando están probadas.
- **Corte por inactividad: de 90 s a 5 min** (`PLAT_TURNO_EXPIRA_S=300` por defecto), a pedido. Es el tiempo sin
  señales del navegador (pestaña cerrada o conexión cortada), no sin uso. El latido sigue cada 30 s. Costo: si se corta
  la conexión con el motor andando, el tablero vuelve a cero recién a los 5 min (antes 90 s).
- **README: estado del proyecto actualizado** (aviso de estado, línea de tiempo, tabla y limitaciones): cámara C922
  probada, operación de la MiniPC (actualizar, diagnosticar, respaldar), lista blanca en la Etapa 2, turno de 5 min,
  `/camara` sin login, 14 + 28 tests. Diagrama `estado-del-proyecto` regenerado y verificado que Mermaid lo dibuja.
- **`plataforma/windows/buscar-apps-weg.ps1`**: encuentra los `.exe` de SuperDrive G2 y WPS (accesos directos de
  todos los usuarios, programas instalados y Archivos de programa) y arma el comando de `preparar-remoteapp.ps1`.
  Solo mira. Probado en esta PC con `-Patron "Word|Office"` (no hay programas de WEG): encuentra `WINWORD.EXE`.
  Los accesos directos de Office no se pueden seguir (son "anunciados"); los de WEG deberían ser comunes.
- **Pendientes:** se sacaron las decisiones del laboratorio de la lista (pedido del usuario).
- **Usuario remoto `UTNAdmin` sin contraseña** (ver Decisiones): `rdp_usuario` por defecto, `.env.example`, guía de la
  MiniPC, diagramas y docs. `preparar-remoteapp.ps1 -PermitirSinContrasena` (pone `LimitBlankPasswordUse=0`) y ya no
  cierra la sesión desde la que se corre (antes cerraba todas las del usuario, incluida la propia si era el mismo).
  `restringir-usuario.ps1` se niega a restringir la cuenta con la que se corre. `DIAGNOSTICO`: sin contraseña o
  administrador pasan de falla a aviso. **No probado:** RDP con contraseña vacía desde Guacamole (puede hacer falta
  `PLAT_RDP_SEGURIDAD=tls`).
- **A1 (restricciones) falló en esta PC:** `reg load` del registro de `prueba-remota` da "El nombre del archivo o la
  extensión es demasiado largo" (sin sesión ni colmena cargada). Causa sin encontrar; `restringir-usuario.ps1` ahora
  muestra el mensaje de `reg`. A2 no llegó a correr.
- **Fase A (pruebas en esta PC)**, mientras el usuario instala la MiniPC:
  - A3 pantalla completa: el código del portal funciona (el clic llega con gesto del usuario y pide pantalla completa al
    marco de la app), pero el panel del navegador de Claude no la concede (el pedido queda sin respuesta). No se abrió
    una app real: el Escritorio Remoto como `prueba-remota` desconectaría la sesión de la consola (Windows Pro, una sola
    sesión). Falta probarlo en Chrome y en el celular.
  - A4 inicio rápido en PC limpia: no se puede en esta PC (sin Windows Sandbox; activarlo pide administrador).
  - A1 y A2 piden administrador: script de prueba que hace las dos solo y deja un informe (registro de
    `prueba-remota`, permiso en Pública, un proceso que corre como `prueba-remota` guarda en el Escritorio y tiene que
    quedar en Documents, y `recolectar()` mueve ese Documents real). Sin sesión de Escritorio Remoto. Pendiente de correr.
- **Operación** (guía nueva [`OPERACION.md`](OPERACION.md)):
  - **`DIAGNOSTICO.cmd`** (`inicio-rapido/diagnostico.ps1` + `diagnostico_plataforma.py`): revisa Windows, proyecto,
    configuración (incluye clave de Guacamole igual en los dos `.env`), servicios (Arduino sin datos → lista puertos
    COM), Guacamole con **prueba real del login único** (pide y revoca un token), Escritorio Remoto (usuario estándar,
    perfil, apps publicadas y su ruta, sesión en la consola) y seguridad. Solo mira; guarda el informe en `logs\`.
    Probado en esta PC: con servicios apagados detecta las 4 fallas; con todo arriba 21 OK / 0 fallas; simulando una
    clave distinta detecta el 403. Bug al probar: el ayudante de Python no encontraba `app` (Python busca en la
    carpeta del script, no en la de trabajo) → `sys.path`.
  - **`plataforma/windows/mantenimiento.ps1`** (`-Instalar`: tarea diaria 3:30 como SYSTEM): copia diaria de la base con
    la API de SQLite, espejo de los archivos de los alumnos (nunca borra), copia de los `.env`; borra videos de
    Guacamole > 30 días (antes nada los borraba y el disco se iba a llenar), CSV > 90 días y copias de la base > 30 días
    (quedan siempre 7); rota logs > 20 MB reiniciando el servicio. Carpeta de respaldos solo para administradores.
    Probado con archivos de prueba fechados: borra solo lo viejo; la copia de la base pasa `integrity_check`.
    **No probado:** como tarea programada (SYSTEM) en la MiniPC.
  - `actualizar.ps1` ahora reinicia solo las tareas Plataforma y Telemetria (la de Mantenimiento vive en la misma carpeta).
- **Apps de WEG en el portal en vez del "Escritorio de prueba":** en la MiniPC el portal mostraba el escritorio de prueba
  porque `INICIAR.cmd` lo pone en `PLAT_APPS` al crear el `.env`. Nuevo **`PUBLICAR-APPS-WEG.cmd`** →
  `buscar-apps-weg.ps1 -Publicar`: busca SuperDrive G2 y WPS, pide confirmación, las publica como RemoteApp para
  `PLAT_RDP_USUARIO` (con `-PermitirSinContrasena` si `PLAT_RDP_PASSWORD` está vacía, el caso UTNAdmin), cambia solo la
  línea `PLAT_APPS` y reinicia la tarea Plataforma. `INICIAR.cmd` ahora avisa si encuentra apps de WEG y la plataforma
  sigue con el escritorio de prueba, y ya no marca "Escritorio Remoto sin configurar" cuando la contraseña está vacía a
  propósito (`LimitBlankPasswordUse=0`).
  **Bug encontrado en el buscador:** no encontraba accesos directos del menú Inicio de cada usuario: con el comodín
  `Users\*` y `-Recurse` juntos, una carpeta sin permiso corta toda la búsqueda ("Acceso denegado"). Se resuelve el
  comodín primero. Probado con accesos directos falsos "SuperDrive G2" y "WPS": los encuentra, `-Publicar` sin admin se
  frena sin cambiar nada, y el cambio del `.env` deja la plataforma leyendo las dos apps (sin BOM, resto intacto).
  **No probado:** la publicación real como administrador en la MiniPC.
- **Error en la MiniPC al correr `PUBLICAR-APPS-WEG.cmd`:** "El término '?#' no se reconoce...". Causa:
  `preparar-remoteapp.ps1` tenía el **BOM de UTF-8 duplicado** (entró en el commit de UTNAdmin): PowerShell se saltea
  uno y el otro queda pegado al primer `#`, que intenta ejecutar. El chequeo de sintaxis (`Parser.ParseFile`) **no lo
  detecta** (es sintaxis válida). Corregido y agregado `plataforma/tests/test_scripts_windows.py`: todos los `.ps1`
  con exactamente un BOM y los `.cmd` con CRLF (verificado que falla con el BOM duplicado). Reproducido: la versión
  vieja da el error del reporte, la corregida no. 16 tests plataforma.
- **El Escritorio Remoto seguía entrando como `lab-remoto` en la MiniPC:** `INICIAR.cmd` forzaba
  `PLAT_RDP_USUARIO=lab-remoto` al crear el `.env` (ignorando `UTNAdmin` de `.env.example`) y su pregunta de Escritorio
  Remoto creaba `lab-remoto`. Ahora: si existe `UTNAdmin` en la PC se usa `UTNAdmin` sin contraseña (también pasa un
  `.env` viejo con `lab-remoto` a `UTNAdmin`); si no existe -PC de prueba- sigue `lab-remoto`. `configurar-windows.ps1
  -Usuario UTNAdmin` habilita Escritorio Remoto y acepta cuentas sin contraseña **sin crear el usuario ni tocar su
  contraseña** (antes se la habría cambiado a cualquier usuario llamado así). `PUBLICAR-APPS-WEG.cmd` también pasa la
  instalación a `UTNAdmin` si existe. Probado simulando: el `.env` de la MiniPC queda `UTNAdmin`, sin contraseña, con
  SuperDrive G2 y WPS, y la plataforma lo lee así. **No probado** en la MiniPC real (requiere administrador y UTNAdmin).
  **Riesgos de usar `UTNAdmin` (la cuenta con la que también se usa la MiniPC), para revisar en la prueba:**
  (1) si `UTNAdmin` tiene una sesión abierta en la consola, la RemoteApp se engancha a ese escritorio y puede quedar en
  negro (lo vimos con `prueba-remota` el 2026-11-06): nadie debería quedar logueado como `UTNAdmin` en la MiniPC;
  (2) con Guacamole en Docker Desktop (opción B) corriendo en la sesión de `UTNAdmin`, al terminar un turno esa sesión
  queda desconectada y Windows la cierra al minuto (`MaxDisconnectionTime`): se cae Docker y con él Guacamole.
  Con un usuario dedicado (`lab-remoto`) ninguno de los dos pasa.

### 2026-12-03
- Revisión de la cámara: estaba configurada (`PLAT_CAMARA_USB=1`) pero no abría ("No se pudo abrir la webcam 1").
  Windows muestra la **C922 con estado "Unknown"** (no presente o problema de driver); la integrada de la notebook
  está OK. Hay que revisar el cable/puerto. Lección: dos instancias de la plataforma con el mismo `.env` pelean por
  la misma webcam.
- **`banco/`: versión mínima sin login** (ver Decisiones). Archivos: `app/variador.py` (Modbus RTU + CFW500
  simulado con rampas P0100/P0101 y límites P0133/P0134), `app/parametros.py` (catálogo: 7 variables graficadas,
  4 lecturas, 23 escribibles con rango), `app/main.py` (página, `/ws`, `/api/parametros`, grabaciones, tablero,
  `/camara`), `app/grabador.py` y `app/camara.py` (copiados de la telemetría y la plataforma), página
  `app/static/` (datos con gráficos que se muestran/ocultan tocando la variable, parámetros en tabla con "Escribir",
  "Leer otro" por número, cámara, tablero), `INICIAR.cmd`, `README.md` y diagrama `docs/diagrams/banco-sin-login.html`.
  Tests: 7 (`banco/tests/test_banco.py`, incluye un CFW500 falso por puerto serie). Probado en el navegador con el
  simulador: potenciómetro al 80 % → 1200 rpm siguiendo la rampa, la pantalla del CFW500 dibujado muestra 1200,
  grabación → CSV descargable con columnas `P0001_referencia_rpm;...`, escribir P0100 = 1,0 s lo lee de vuelta.
  **No probado:** con el CFW500 real (configuración serie P0308/P0310/P0311/P0312, y los números, decimales y rangos
  del catálogo contra el manual del equipo) ni con la cámara (C922 sin detectar).
- **Panel de parámetros como el prototipo que le gustó al profesor** (una maqueta "CFW500 – Parameter Manager" hecha
  con ChatGPT): insignia "✓ Conectado" + "Modbus RTU · ID n" (o "Simulador"), tres recuadros grandes en vivo
  (frecuencia, corriente, velocidad), tabla Parámetro / Descripción [unidad] / Valor con un campo por parámetro
  escribible y **un solo botón "Aplicar parámetros"** que escribe solo los cambiados (marcados en naranja; verde =
  aplicado y leído de vuelta; rojo = rechazado, con el motivo). Si alguno está fuera de rango no se aplica nada.
  Las lecturas (estado, DI, alarma, falla) y "Leer otro" quedaron en "Otras lecturas del variador". El panel pasó a
  ocupar la columna izquierda arriba; los gráficos, abajo a lo ancho. Diferencia con la maqueta: P0133/P0134 van en
  rpm (así son en el CFW500), no en Hz. Probado en el navegador: P0134 = 9000 → "Fuera de rango... No se aplicó
  nada"; P0100 = 2, P0101 = 8, P0134 = 1800 → "Aplicados 3 parámetros". 7 tests pasan.
- **Ajustes pedidos sobre `banco/`:**
  1. **Parámetros escribibles revisados para que no puedan dañar el variador ni el motor:** rampas P0100/P0101 de 1 a
     60 s (más cortas: picos de corriente y sobretensión al frenar, no hay resistencia de frenado); velocidades
     P0121/P0133/P0134 hasta 1500 rpm (sincrónica del motor de 4 polos, 50 Hz: sin sobrevelocidad; `VEL_MAX` en
     `parametros.py`); origen de comandos (P0220-P0227) y funciones de DI1-DI4 siguen escribibles (cambian quién
     manda, no exigen al equipo). **Pasan a solo lectura** los datos del motor (P0400-P0403) y el tipo de control
     (P0202): con ellos el variador calcula la protección por sobrecarga. Fuera de la lista: P0135, P0156-P0159,
     P0204, P0296, P0297.
  2. Tablero digital **sin los cables** de abajo del CFW500.
  3. **Los testigos son luces, no botones:** ya no se pueden tocar (el servidor rechaza "botones"); muestran las
     salidas digitales del variador (P0013, bit 0 = testigo 1). **A confirmar en el tablero real** qué salida enciende
     cada testigo. En el simulador DO1 = motor girando.
  4. **Segunda cámara para el motor:** `BANCO_CAMARA_MOTOR_USB` y `BANCO_CAMARA_TABLERO_USB` (reemplazan
     `BANCO_CAMARA_USB`); rutas `/camara/motor` y `/camara/tablero`.
  5. **Layout nuevo, de arriba hacia abajo:** variables en vivo (una fila de recuadros; tocarlos muestra u oculta su
     gráfico) → "Vista del banco" (cámara del motor, cámara del tablero y tablero digital, mismo alto) → fila de
     trabajo (parámetros a la izquierda, gráficos y grabaciones CSV a la derecha). En celular, todo en una columna.
  6. **Identidad UTN FRRA:** franja índigo "Universidad Tecnológica Nacional · Facultad Regional Rafaela", encabezado
     con logo, título del banco y estado, pie de página; paleta tomada del sitio de la facultad (utnrafaela.com.ar:
     índigo #3C4196, blanco, grises; tipografía Montserrat si está instalada). Tema claro siempre. Logo oficial bajado
     (con permiso del usuario) de `utnrafaela.com.ar/files/logo_utn_frra.png` a `banco/app/static/img/logo-utn-frra.png`
     (PNG 255x98); si falta, se ve "UTN Regional Rafaela" en texto.
  Tests: 7 (ampliados: rangos seguros, P0400-P0403 y P0202 de solo lectura, testigos no se pueden tocar, dos cámaras).
  Probado en el navegador con el simulador a 1440 px: testigo 1 encendido con el motor girando, sin cables, layout
  ordenado en tres bloques.
- Retoques visuales: los gráficos arrancan el eje vertical en 0 (antes uPlot ajustaba al rango de los datos y ±3 rpm
  de ruido parecían un serrucho) y la franja y el encabezado quedan alineados con el contenido centrado (1440 px máx.)
  en pantallas anchas. Verificado a 1920 px.

- **Proyectos open source parecidos (investigación):** no hay nada público que haga lo mismo con un CFW500. Lo más
  cercano: gestores de laboratorios remotos (WebLab-Deusto, BSD-2, con turnos/cola y Moodle; practable; edrys-labs
  con WebRTC/WebSerial; ReLab de Hannover), SCADA/HMI web con Modbus RTU (FUXA, MIT) y herramientas Modbus/VFD
  sueltas (modbus-webui por Web Serial, vfdmod de LinuxCNC, VFD_Commander). Conclusión: seguir con `banco/`
  (más chico y específico); si hiciera falta cola de turnos propia, mirar WebLab-Deusto/weblablib antes de escribirla.

- **`banco/` en su propio repositorio:** https://github.com/FMilesi-Cloud/banco-remoto-cfw500 (**privado**, rama
  `main`). Se agregaron `banco/.gitignore` y la documentación del repo: `README.md` (qué es, inicio rápido, estructura,
  estado), `docs/INSTALACION.md` (PC del laboratorio: Modbus del CFW500, cámaras, abrirlo a la red),
  `docs/SEGURIDAD.md` (qué parámetros se escriben y por qué, riesgos sin login) y `docs/arquitectura.html` (copia del
  diagrama).
  - **`banco/ACTUALIZAR.cmd`** (va en el repo, para la PC del laboratorio): baja la última versión de `main` con
    git (`fetch` + `merge --ff-only`), reinstala dependencias, avisa opciones nuevas de `.env.example`, no toca `.env`
    ni grabaciones; si el banco estaba andando (puerto 8200) lo apaga y reabre `INICIAR.cmd`. No actualiza si hay
    archivos del programa modificados. Probado con un clon atrasado un commit. La PC tiene que tener Git y sesión de
    GitHub (el repo es privado); por eso la instalación es con `git clone` y no con ZIP.
  - Primero había armado un `PUBLICAR-BANCO.cmd` que subía `banco/` al repo; el usuario aclaró que el .cmd tenía que
    **actualizar desde el repo, no subir**, así que se borró. Los cambios se suben a mano (copiar `banco/` al clon
    `..\banco-remoto-cfw500`, correr los tests, revisar que no vaya ningún `.env`, commit y push).
- **Bug al arrancar con `.env`:** `BANCO_BITS_PARADA=1` daba `Input should be 1 or 2` (pydantic no convierte el
  texto del `.env` a número en un `Literal[1, 2]`); quedó `int` entre 1 y 2. Test nuevo que carga `.env.example`
  (falla sin el arreglo). 8 tests.

## Pendientes generales

- [ ] `banco/`: conectar el CFW500 real por Modbus y verificar el catálogo de parámetros contra su manual.
- [ ] `banco/`: decidir cómo se protege sin login antes de la IP pública (link con clave o Cloudflare Access) y pedir la IP.
- [ ] `banco/`: dejarlo como servicio en la MiniPC (arranque con Windows).

Orden y forma de encararlos: [`PLAN-PENDIENTES.md`](PLAN-PENDIENTES.md).

- [x] RemoteApp con Word en esta PC.
- [ ] RemoteApp con SuperDrive G2 y WPS en la MiniPC (un `.reg` por app + `preparar-remoteapp.ps1`).
- [x] Probar `restringir-usuario.ps1` (cmd bloqueado desde el diálogo Abrir) y el cierre automático de sesiones.
- [ ] Instalar la lista blanca de ejecutables en la MiniPC (`lista-blanca.ps1`: auditoría → aplicar) antes de abrir a Internet.
- [ ] Definir sensores (laboratorio) y conectar el Arduino real.
- [ ] Cámara: enchufar la Logitech C922 en la MiniPC y probarla con la plataforma como servicio.
- [x] Login en la telemetría (vía plataforma).
- [ ] Etapa 2: Cloudflare Tunnel + Access, HTTPS.
- [x] Reserva de turnos por horario.
- [x] Historial de turnos por alumno.
- [x] Sesiones y turno persistentes (un reinicio no corta a nadie).
- [x] Archivos del alumno accesibles en forma remota ("Mis archivos").
- [ ] Correr `restringir-usuario.ps1` de nuevo sobre `prueba-remota` para probar la redirección a Documentos.
- [ ] Tablero real: hardware para actuar (relés/salidas) + revisión de seguridad.
- [x] Cámara servida por la plataforma (`/camara` detrás del login).
- [ ] Probar pantalla completa con una app abierta y el inicio rápido en una PC sin Python/Docker.

- **Backend del banco con los scripts del laboratorio (`prueba1.py` / `prueba 2.py`, pymodbus):** confirman la
  configuración real del CFW500: **COM7, 19200, 8E1, ID 1**, y que el número de parámetro es el registro (P0100 =
  registro 100, 4,5 s viaja como 45). El backend de `banco/` ya hacía lo mismo con su cliente Modbus propio (funciones
  03 y 06), así que no hizo falta pymodbus. Cambios: `.env.example` con `COM7`; test nuevo que aprieta "Aplicar"
  (P0100 = 4,5) y "Leer otro" (P0023) por la API con `fuente=modbus` y verifica que salen exactamente las mismas tramas
  que los scripts. 9 tests. En la PC del laboratorio: `.env` con `BANCO_FUENTE=modbus` y `BANCO_PUERTO_SERIE=COM7`.
  Nota: `prueba1.py` llama "tiempo de aceleración" a P0023; en el CFW500 es P0100 (P0023 es la versión de software).
  El tablero digital sigue simulado (no arranca el motor): para que mande de verdad haría falta escribir la palabra de
  control (P0682) y la referencia por serie (P0683) con P0220-P0227 en "serie"; pendiente de decidir por seguridad.
- **Tablero digital manda el motor real por Modbus** (pedido del usuario, "con seguridad"): llave 1 = gira/para,
  llave 2 = sentido (cerrada = antihorario), llave 3 sin función, llave 4 = reset de falla, potenciómetro = referencia
  (P0683 = % de 8192 = velocidad nominal). El hilo de sondeo escribe P0683 y P0682 en cada ciclo (además de
  aplicar el cambio, sirve de "latido" para el watchdog serie del variador). Paradas: nadie con la página abierta
  5 s (`BANCO_PARAR_SIN_CLIENTES_S`), P0682 = 0 al apagar el servidor, y el watchdog P0313/P0314 del variador si se
  cae la PC (configurarlo a mano: si no, un corte deja el motor girando). P0682/P0683 no se pueden escribir por
  `/api/parametros`. El simulador ahora obedece la misma palabra de control (sin la llave 1 no gira). Si el variador
  rechaza el mando, el tablero muestra "Sin mando". Bits de P0682 y escala de P0683 tomados del manual general:
  **verificar con el del equipo y probar con el motor desacoplado** (pasos en `banco/docs/INSTALACION.md`).
  10 tests; probado en el navegador con el simulador (0 rpm con la llave abierta, rampa hasta el 62 % al cerrarla).
- **Botón "Restablecer valores de base"** (panel de parámetros, con confirmación): `POST /api/parametros/restablecer`
  escribe el `defecto` de cada parámetro escribible que lo tiene (rampas 5 s, P0121/P0133 = 90, P0134 = 1500 rpm) y
  sigue aunque alguno falle. `defecto` pasó a ser opcional: los que no tienen (P0000, P0220-P0227, P0263-P0266) no
  se restablecen; cargarlos en `app/parametros.py` si el banco necesita que vuelvan a un valor fijo. **"Aplicar
  parámetros" queda oculto** hasta la primera lectura correcta de los parámetros. Test ampliado (10) y probado en el
  navegador con el simulador (P0134 1000 → 1500 al restablecer).
- **Subido al repo del banco** (`banco-remoto-cfw500`, `main`, commit `bf3436a`): COM7, tablero por Modbus con
  paradas, restablecer valores de base y Aplicar oculto hasta leer. Copiado con robocopy sin `.venv`/`.env`/
  grabaciones, 10 tests en el clon, sin secretos en el diff. En la PC del laboratorio se baja con `ACTUALIZAR.cmd`.
- **"Fallo en FastAPI" reportado por el compañero:** sin el mensaje exacto. Revisado: `pip check` limpio, 17
  llamadas de la página contra el servidor real (simulador) con las respuestas esperadas y sin errores en el log. Lo
  único que aparecía era el aviso de Starlette 1.10 `Using httpx with starlette.testclient is deprecated; install
  httpx2` al correr los tests: `requirements.txt` pasa de `httpx` a `httpx2==2.18.0` y fija `starlette==1.10.0`
  (antes no estaba fijado y podía cambiar con una instalación nueva). Tests con `-W error`: 10 OK. Pendiente: el
  texto del error del compañero si era otra cosa. El usuario confirmó que era ese aviso; subido al repo del banco
  (`main`, commit `fe412bf`).
- **Telemetría del variador en el banco** (para ver si hace falta la placa Arduino): nuevas variables por Modbus
  P0010 potencia (kW), P0011 cos φ, P0030 temperatura de los IGBT (°C) y P0037 sobrecarga del motor (%), con tile,
  gráfico y columna en el CSV (11 en total). La placa de `lab-telemetria` solo lee velocidad y corriente desde las
  salidas analógicas del mismo CFW500 (= P0002/P0003), así que sería redundante salvo que se agreguen sensores
  propios o se necesiten muestras más rápidas; cómo compararlo está en `banco/docs/INSTALACION.md`. Arreglo de paso
  en el cliente Modbus: la respuesta de excepción (5 bytes) ya no espera el timeout entero (antes, un parámetro
  inexistente costaba 0,3 s en cada ciclo). Números de parámetro del manual general: verificar con el equipo.
  10 tests (`-W error`); probado en el navegador con el simulador. Subido al repo del banco (`main`, `28625ce`).
- **`ACTUALIZAR.cmd` instala Git** (la PC del laboratorio no lo tenía): si falta, lo instala con `winget install
  Git.Git` (puede pedir administrador) y recarga el PATH en la misma ventana; sin winget, avisa con el link de
  git-scm. Además, si la carpeta no es un clon (vino en ZIP o copiada), la conecta al repositorio: `git init`,
  `remote`, `fetch`, guarda en `respaldo-AAAAMMDD-HHMM\` los archivos del programa que difieren de GitHub y los
  reemplaza; `.env` y grabaciones intactos (`respaldo-*/` en `.gitignore`). Probado con una copia sin `.git` de la
  versión anterior: quedó en la última, con `.env`/grabaciones y el respaldo; la segunda corrida dice "Ya está en la
  última versión". La instalación con winget no se probó (esta PC ya tiene Git). Subido (`main`, `20087d5`).
- **Error en el laboratorio "el variador no responde (¿cable, dirección P0308...?)"** con los scripts de pymodbus
  andando en la misma PC. Las tramas del banco son idénticas a las de los scripts (test), así que la sospecha es el
  puerto: el `.env` de la PC del laboratorio se creó con la primera versión (`COM3`) y `ACTUALIZAR.cmd` nunca cambia
  valores que ya están en `.env` (solo avisa claves nuevas). Si COM3 existe y es otro dispositivo, abre bien pero
  nadie contesta. Cambios: los errores ahora dicen puerto y configuración ("no responde en COM3 a 19200 8E1, ID 1")
  y los puertos que tiene la PC; al no poder abrir, sugiere que lo tenga otro programa (VS Code con los scripts,
  SuperDrive, WPS). `BANCO_TIMEOUT_S` agregado a `.env.example` (los scripts usan 1 s). 10 tests. Sin subir.
- **El banco se mudó a la organización: https://github.com/LaboratorioRemotoBanco/ExperienciaRemotaBanco**
  (privado, `main`). "A partir de ahora laburamos ahí." Se subió el historial completo (11 commits, último `4f0b7b3`
  con los errores Modbus con puerto). `ACTUALIZAR.cmd` usa la dirección nueva y hace `git remote set-url origin`
  en cada corrida; ese mismo commit se subió también al repo viejo (`FMilesi-Cloud/banco-remoto-cfw500`) para que
  una PC instalada desde ahí pase sola al nuevo en el próximo ACTUALIZAR. El clon local
  `C:\PERSONAL\CoWork\banco-remoto-cfw500` ya tiene `origin` en el repo nuevo. **Permisos:** diegopollini era
  miembro de la organización pero con permiso de solo lectura en el repo (no podía subir): ahora tiene escritura.
  Pendiente: archivar el repo viejo, proteger `main`, Codex Connector en la organización.
- **Proteger `main`: no se puede con el plan gratis** (repo privado en organización Free: GitHub pide Pro/Team o
  repo público). Elegido: **rama `laboratorio`**. `main` = desarrollo; `laboratorio` = lo que instala la PC del
  banco. `ACTUALIZAR.cmd` ahora sigue `laboratorio` (`checkout -B laboratorio origin/laboratorio`, aunque la
  carpeta venga de `main`); `git clone -b laboratorio` en la instalación. Se pasa de `main` a `laboratorio` con un
  pull request en GitHub después de ver los tests en verde (regla de trabajo, no candado). **Tests en GitHub
  Actions** (`.github/workflows/tests.yml`, Windows + Python 3.14, en cada subida y PR).
- **El aviso de "logger" del compañero, encontrado** gracias a Actions: FastAPI 0.162 importa `opentelemetry._logs`
  y opentelemetry-api 1.46 lo marca obsoleto (`DeprecationWarning ... Use opentelemetry.logs instead`). Una
  instalación nueva baja 1.46; esta PC tenía 1.45.3. Fijado `opentelemetry-api==1.45.3` en `requirements.txt`.
  Reproducido y arreglado local; Actions en verde en `main` y `laboratorio` (ambas en `92536f7`).
- **Marcha atrás con la rama `laboratorio`** (pedido del usuario): "subimos todo a main y las versiones las ponemos
  como release". Se borró la rama `laboratorio` (apuntaba al mismo commit que `main`, nada perdido).
  `ACTUALIZAR.cmd` ahora instala la **última release** (tag `v*`, ordenado por versión, en detached HEAD); sin
  releases usa `main`. Acepta una versión (`ACTUALIZAR.cmd v1.0.0`, para volver atrás) o `main` (para probar lo
  último). Instrucciones para sacar una release en `banco/docs/INSTALACION.md` (Releases → Draft a new release, tag
  nuevo con target main, después de ver Actions en verde). **Primera release `v1.0.0`** en `3003b4e` (Actions en
  verde). Probado en un clon: recién clonado → "Ya está en v1.0.0"; `v0.9.0` (tag local) → instala esa; versión
  inexistente → error claro; `main` → "Ya está en main".
- **"Leo un parámetro con los scripts pero la plataforma dice que el variador no responde".** Causa probable:
  pymodbus (scripts) reintenta 3 veces cada pedido sin respuesta; el banco no reintentaba, y "leer todos" hace ~38
  pedidos seguidos (el sondeo ~15 por ciclo) y se corta en el primero perdido. Con un enlace RS485 que pierde
  respuestas de a ratos, el pedido suelto sale y la lista no. Arreglo (`8c7fc64`, en `main`): `VariadorModbus._pedir`
  reintenta hasta 3 veces si no hay respuesta o llega corrupta (no si el puerto no abre); cada reintento queda en el
  log ("Reintento N en COM… (registro X)"): si aparecen seguido, revisar terminación 120 Ω, A/B y masa. Test nuevo
  con respuestas perdidas (11 tests). Sugerido: `BANCO_TIMEOUT_S=1` en el `.env` del laboratorio, como los scripts.
  No probado con el variador real. La PC del laboratorio lo recibe recién con la próxima release.
- **Release `v1.0.1`** ("Reintentos en la comunicación Modbus") en `8c7fc64`, Actions en verde. Es la última: el
  próximo `ACTUALIZAR.cmd` de la PC del laboratorio la instala. Pendiente: probar con el variador real y mirar si
  aparecen "Reintento" en la ventana de `INICIAR.cmd`.
- **Vuelta al repositorio viejo** (pedido del usuario: "la organización no la vamos a usar"):
  `https://github.com/FMilesi-Cloud/banco-remoto-cfw500` otra vez. `ACTUALIZAR.cmd` y la instalación apuntan ahí; el
  `set-url` hace que las PCs que quedaron en la organización vuelvan solas. Historial completo y tags subidos; `main`
  igual en los dos repositorios (`5d5b78e`), Actions en verde. diegopollini ya tenía escritura en el viejo.
  **Error mío y arreglado:** al copiar `banco/` al clon se deshizo el commit `8c7fc64` (reintentos Modbus, hecho desde
  otra sesión con la cuenta del usuario, y publicado como release v1.0.1 en la organización); se restauró en
  `5d5b78e` y se copió de vuelta a `banco/`. De ahora en adelante, comparar clon y carpeta antes de sincronizar.
  Diego subió al repo viejo la rama `fix/lectura-parametros` (4105e7b, "Corrige la lectura de parámetros al
  desactivar la telemetría de FastAPI"): sin revisar ni unir.
  **Versiones emparejadas** (el usuario confirmó): en los dos repositorios v1.0.0 = `3003b4e`, v1.0.1 = `8c7fc64`
  (reintentos Modbus; en el viejo se borró y recreó la que había quedado en `5d5b78e`) y **v1.0.2 = `5d5b78e`**
  (última: vuelve a FMilesi-Cloud). Probado: un clon de la organización en v1.0.1 corre ACTUALIZAR → instala v1.0.2
  y queda con `origin` en el repositorio viejo; la segunda corrida dice "Ya está en v1.0.2".
- **Release `v1.0.3`** en `FMilesi-Cloud/banco-remoto-cfw500` (al que volvió la otra sesión; ahí están v1.0.0–v1.0.2),
  commit `b1c0436` = merge del PR #1 de diegopollini (`fix/lectura-parametros`): `FastAPI(..., telemetry={"logs":
  False, "tracing": False, "metrics": False})` para que la telemetría de FastAPI 0.162 no choque con OpenTelemetry.
  Incluye los reintentos Modbus. 11 tests local + Actions en verde. Es la última: la instala el próximo
  `ACTUALIZAR.cmd`. Pendiente: probar con el CFW500 real.
- **v1.0.3 en el laboratorio: sigue sin leer, alterna conectado / sin conexión en COM7** (`.env` correcto). Log de
  `INICIAR.cmd` (foto): "Reintento 1/2 ... (registro 5, 7, 13, 220, 221, 222, 683): el variador no responde", todo
  "no responde" y nunca "respuesta corrupta" → el CFW500 no contesta pedidos pegados (con ruido se verían respuestas
  rotas también). Diego ya había subido a `main` el silencio mínimo de Modbus RTU entre tramas (PR #3, ~2 ms, sin
  release). Encima: `BANCO_PAUSA_S` (pausa mínima entre pedidos, por defecto 20 ms; `VariadorModbus(..., pausa_s)`)
  y `probar_enlace.py` (sin reintentos, 200 lecturas con pausas de 0/20/50/100 ms, cuenta fallas) → `7fb906d` en
  `main`, 13 tests. Pedido al usuario: `ACTUALIZAR.cmd main` en el laboratorio + correr `probar_enlace.py` con
  INICIAR cerrado. Release cuando se confirme.
- **Proceso de cambios del banco (pedido del usuario): rama → PR → merge → release con CHANGELOG.** Objetivo: que
  quien mantiene el banco solo haga doble clic en `ACTUALIZAR.cmd` y nada se rompa. En
  `FMilesi-Cloud/banco-remoto-cfw500` (público, diegopollini con escritura; es al que ya apuntaba `ACTUALIZAR.cmd`):
  `AGENTS.md` (Claude lo lee vía `CLAUDE.md` con `@AGENTS.md`; Codex lo lee directo) con el flujo, versionado
  MAYOR.MENOR.PARCHE y qué no se puede romper del actualizador; `CHANGELOG.md` desde v1.0.0. `actualizar.ps1` ahora
  instala la última **release publicada** (API `releases/latest`; si falla, el tag más nuevo): un tag suelto o un
  borrador ya no llega a la PC. Se sacó el aviso de "repositorio privado". PR #5 → merge (Actions ✓) →
  **release v1.1.0** (`115ee63`): incluye PR #3, PR #4, `BANCO_PAUSA_S` y esto. Probado: un clon en v1.0.4 corre
  `ACTUALIZAR` → v1.1.0; la segunda vez "Ya está en v1.1.0". Ojo: v1.1.0 no está probada con el CFW500 físico
  (si falla en el laboratorio: `ACTUALIZAR.cmd v1.0.4`). La copia `banco/` de esta carpeta quedó atrás del repo:
  el banco se trabaja en el clon `C:\PERSONAL\CoWork\banco-remoto-cfw500`.
- **Auditoría + parámetros (PR #6 en FMilesi-Cloud/banco-remoto-cfw500, rama `fix/parametros-seguros`, sin
  mergear ni publicar).** Pedido: auditoría total, explicar la lectura vs los scripts, causas del error, errores
  latentes, menos parámetros y escritura solo de lo que no rompe nada. Informe en `docs/AUDITORIA.md` del repo del
  banco; diagrama nuevo `docs/diagrams/lectura-modbus-del-banco.html` (secuencia script vs banco). Cambios: en vivo
  solo P0001/2/3/5/7/9 (fuera P0004, P0010, P0011, P0030, P0037); "Leer del variador" = P0006, P0048, P0049,
  P0400-P0403 y escribibles (12 pedidos en vez de 38; los graficados ya no se releen; P0013 queda interno con
  `lista=False`). Escribibles: P0000, P0100/P0101 2-30 s, P0133 0-600 rpm, P0134 600-1500 rpm (`VEL_MIN_TOPE`, no se
  cruzan). Fuera de la escritura: P0121, P0220-P0227, P0263-P0266 (sacaban el mando de la página y anulaban las
  paradas). 13 tests. Hallazgos clave: cerrar la ventana de INICIAR o `ACTUALIZAR.cmd` matan el proceso sin escribir
  P0682 = 0 → solo para el watchdog P0313/P0314 (sin verificar); posible segundo maestro (SuperDrive/WPS por el USB
  del variador); `banco/` de este repo atrasado respecto del clon (borrarlo o dejar un link).
