# Plan de pendientes (2026-11-27)

En qué orden atacar lo que falta y cómo hacerlo con el menor esfuerzo. El criterio es **qué bloquea a qué**:
primero lo que se puede probar ya en la PC de desarrollo, en paralelo pedir las decisiones del laboratorio
(tardan y frenan el hardware), después la MiniPC, después el hardware y al final Internet.

| # | Fase | Pendiente | Depende de | Esfuerzo | Quién |
|---|---|---|---|---|---|
| 1 | A. Ya, en esta PC | Probar lo no probado (checklist abajo) | nada | 1-2 h | vos |
| 2 | B. En paralelo | Pedir decisiones del laboratorio (sección 7 de la propuesta) | nada | un mail | vos → laboratorio |
| 3 | C. MiniPC | Instalar todo + RemoteApp con SuperDrive G2 y WPS | 2 (licencias, acceso a la MiniPC) | una tarde | vos, con `INSTALACION-MINIPC.md` |
| 4 | D. Hardware | Arduino real | 2 (sensores) | 1-2 h si el firmware alcanza | vos |
| 5 | D. Hardware | Cámara IP | 2 (presupuesto) | 30 min si da MJPEG | vos |
| 6 | E. Antes de Internet | Lista blanca de ejecutables (App Control) | 3 | medio día | vos |
| 7 | E. Antes de Internet | Cámara pasando por la plataforma | 5 | código, ~1 h | Claude |
| 8 | E. Internet | Cloudflare Tunnel + Access | 2 (Sistemas, dominio), 6, 7 | medio día | vos + Sistemas |
| 9 | F. Cuando haga falta | ~~Reserva de turnos por horario~~ ✅ hecho 2026-11-27 | — | — | — |
| 10 | F. Etapa 3 | Valores calculados (potencia, comparación con datos de placa) | 4 (Arduino real) | código, ~medio día | Claude |
| 11 | F. Etapa 3 | ~~Historial de sesiones por alumno~~ ✅ hecho 2026-11-27 | — | — | — |
| 12 | F. Último | Tablero real (que mueva el banco) | hardware + revisión de seguridad | semanas | laboratorio |

## Pendientes de código

Sacado del mapa del proyecto (README: "Estado actual" y "Limitaciones conocidas"). Lo demás es prueba,
configuración, decisión del laboratorio o hardware.

| Qué | Etapa del mapa | Bloqueado por |
|---|---|---|
| Cámara servida por la plataforma en `/camara` (el túnel de Cloudflare solo lleva a la plataforma y a `/guacamole`) | 2 | la cámara |
| Script de lista blanca de ejecutables (App Control, auditoría → aplicada) | 2 | la MiniPC |
| ✅ Reserva de turnos (2026-11-27) | 3 | — |
| Valores calculados: potencia y comparación con datos de placa | 3 | qué mide el Arduino real |
| ✅ Historial de sesiones por alumno (2026-11-27) | 3 | — |
| Tablero conectado al hardware real | 3 | hardware + seguridad |
| ✅ Sesiones, turno y tablero en la base: sobreviven un reinicio (2026-11-27) | limitación | — |
| Escalas y campos del firmware del Arduino | 1 | sensores |

## Fase A: probar lo que ya está hecho (esta PC)

Nada de esto necesita la MiniPC ni hardware. Si algo falla, avisame con la salida y lo corrijo.

### A1. Redirección de carpetas de `restringir-usuario.ps1`
PowerShell como administrador, en `plataforma\windows`:
```powershell
powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario prueba-remota
```
- [ ] Entrar por la plataforma con Word (o escritorio) como `prueba-remota`.
- [ ] Guardar un archivo en **Escritorio** y otro en **Descargas** → los dos aparecen en `C:\Users\prueba-remota\Documents`.
- [ ] Intentar guardar en `C:\Users\Public\Documents` → **acceso denegado**.
- [ ] Desde Abrir: `C:\Windows\System32\cmd.exe` → sigue **bloqueado**.
- [ ] Deshacer al final si querés: el mismo comando con `-Quitar`.

### A2. "Mis archivos" con el perfil real
En la PC de desarrollo la plataforma corre con tu usuario y no puede leer el perfil de `prueba-remota`
(por eso se probó con una carpeta de prueba). Para probarlo de verdad hay que correr la plataforma como administrador:
- [ ] `PLAT_CARPETA_DOCUMENTOS=C:\Users\prueba-remota\Documents` en `plataforma\.env`.
- [ ] Levantar la plataforma desde una consola de administrador.
- [ ] Guardar algo desde Word → **Terminar turno** → aparece en **Mis archivos**, se descarga y `Documents` queda vacío.
- [ ] Con un archivo **abierto** en Word al terminar el turno → se mueve en el reintento (30 s / 1,5 min / 3,5 min).
- [ ] Volver `PLAT_CARPETA_DOCUMENTOS` a como estaba.

### A3. Pantalla completa con una app abierta
- [ ] Tomar el banco → abrir la app → botón de pantalla completa → la app ocupa toda la pantalla y se puede usar.
- [ ] `Esc` sale y el layout queda como estaba. Probar también en el celular.

### A4. Inicio rápido en una PC "limpia"
Lo más rápido es **Windows Sandbox** (Windows Pro, viene incluido: *Activar o desactivar características de Windows*
→ *Espacio aislado de Windows*). Es un Windows nuevo que se borra al cerrarlo: sirve para probar la instalación de
Python sin ensuciar nada. **Docker no corre adentro del Sandbox**, así que esa parte se prueba en otra PC real.
- [ ] Copiar la carpeta del repo (sin `.venv`, `.env`, `*.db`) al Sandbox → `INICIAR.cmd`.
- [ ] Instala Python solo y llega hasta el paso de Docker con un mensaje claro.
- [ ] En otra PC real sin Python ni Docker (la del profesor, por ejemplo): `INICIAR.cmd` de punta a punta.
- [ ] La parte de administrador (`configurar-windows.ps1`: firewall + usuario `lab-remoto`): probarla en el Sandbox
      o en esa otra PC, no en esta. Verificar con `Get-LocalUser lab-remoto` y
      `Get-NetFirewallRule -DisplayName "*lab*"`.
- [ ] `DETENER.cmd` apaga todo.

## Fase B: decisiones del laboratorio (mandarlas ya)

Son las que frenan la fase D y la E. Conviene un solo mail con las 5 preguntas de la sección 7 de la propuesta,
priorizando:
1. **Licencias de SuperDrive G2 y WPS para uso remoto** (sin esto no hay fase C).
2. **Sensores y presupuesto** (Arduino, cámara, conversor USB-RS485).
3. **Parámetros del CFW500 a bloquear y responsable presencial** (sin esto no se abre a nadie de afuera).
4. **Autorización para hablar con Sistemas y usar un dominio** (fase E).
5. Autoría y difusión.

## Fase C: MiniPC

Ya está todo escrito en [`INSTALACION-MINIPC.md`](INSTALACION-MINIPC.md), incluida la checklist final (paso 7).
Lo único nuevo respecto de esta PC es publicar SuperDrive G2 y WPS, que el script ya soporta sin `.reg`:
```powershell
powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario lab-remoto `
    -App "SuperDriveG2=C:\RUTA\REAL\SuperDriveG2.exe", "WPS=C:\RUTA\REAL\WPS.exe"
```
Riesgos a mirar ese día:
- Que SuperDrive G2 / WPS **vean el puerto COM** con el usuario estándar `lab-remoto` (probarlo antes de RemoteApp).
- Que abran bien como RemoteApp (algunas apps viejas abren ventanas raras). Plan B: escritorio completo + restricciones.
- Guacamole con Docker Desktop (opción B) depende de que haya un administrador con sesión iniciada; verificar que no
  la cierre el `MaxDisconnectionTime`.

## Fase D: hardware

**Arduino real.** El firmware de ejemplo ya manda velocidad y corriente leyendo las salidas analógicas del CFW500.
Lo rápido: configurar AO1 = velocidad y AO2 = corriente en el variador, divisor 10k/10k a A0/A1, ajustar las escalas
del `.ino` (`RPM_A_10V`, `AMPERES_A_10V`), y en `lab-telemetria\.env` poner `LAB_FUENTE=serial` y el `COM`.
Si se agregan sensores, solo cambia la línea `ENCABEZADO`: la app arma los gráficos sola.

**Cámara IP.** Comprar una que entregue **MJPEG por HTTP** (no solo RTSP): así alcanza con
`PLAT_CAMARA_URL=http://<ip-camara>/<ruta-mjpeg>` y no hay que programar nada. Si solo da RTSP hace falta un
conversor (go2rtc), que es un servicio más.

## Fase E: antes de abrir a Internet

**Cámara por la plataforma (código, lo hago yo cuando esté la cámara).** Hoy el navegador del alumno pide el video
directo a la cámara. En la red local anda, pero desde afuera la cámara no se ve (y no hay que exponerla). Solución:
que la plataforma la sirva en `/camara` detrás del login, igual que la telemetría.

**Lista blanca de ejecutables.** AppLocker no se aplica oficialmente en Windows Pro; **App Control for Business sí**.
Lo rápido: armar una política que permita Windows, Archivos de programa y las carpetas de SuperDrive G2 / WPS,
probarla primero en **modo auditoría** (solo registra) y recién después aplicarla. Hacerlo en la MiniPC.

**Cloudflare Tunnel + Access.** Sin tocar código, como en el diagrama de despliegue del README: un solo nombre
(`lab.<dominio>`) con dos reglas en el túnel, `/guacamole` → `localhost:8080` y el resto → `localhost:8100`, Access con
mail institucional, y en `plataforma\.env` `PLAT_GUACAMOLE_URL_PUBLICA=https://lab.<dominio>/guacamole`.
Para una demo sin dominio existe el túnel rápido (`cloudflared tunnel --url http://localhost:8100`), pero no tiene
Access ni la regla de `/guacamole`: solo para mostrar la plataforma, no para alumnos.

## Fase F: cuando haga falta

**Reserva de turnos.** Hoy el turno es del primero que llega y el docente puede tomar el control: para la MiniPC y
el piloto alcanza. Cuando haya alumnos de otras sedes compitiendo por el banco: el docente carga franjas
(alumno, desde, hasta) y "Tomar el banco" solo deja si la franja es tuya o no hay ninguna activa.

**Tablero real.** Lo último. Necesita hardware (relés o salida 0-10 V a la AI1 del CFW500) y una revisión de
seguridad con el laboratorio: parada de emergencia, enclavamientos y llevar la referencia a 0 si se corta la
conexión. El "perro guardián" ya existe del lado del software (el tablero vuelve a cero al terminar el turno o a los
90 s sin señales).
