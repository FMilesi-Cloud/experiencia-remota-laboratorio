# Experiencia remota de laboratorio

Plataforma web para que alumnos de la facultad, o de otras sedes, hagan **a distancia** una práctica de programación de
motores con el banco del laboratorio (variador **WEG CFW500**, motor y tablero), **desde el navegador y sin instalar
nada**.

El alumno inicia sesión, toma el turno del banco y usa en la misma página:

- **SuperDrive G2 / WPS**, los programas de WEG que corren en la MiniPC del laboratorio, a través de Guacamole;
- el **tablero digital**, un gemelo del tablero físico con llaves, botones, potenciómetro y la pantalla del variador;
- la **telemetría del motor** en vivo (velocidad, corriente, tensión), que se puede grabar a CSV;
- la **cámara** del banco (webcam Logitech C922 enchufada en la MiniPC);
- **Mis archivos**, donde descarga lo que guardó durante su turno.

![Portal del laboratorio remoto](docs/img/portal.png)

> **¿Querés probarlo ya?** Descargá el proyecto y hacé doble clic en **`INICIAR.cmd`**: instala lo que falte, lo
> levanta y te muestra cómo entrar. Ver [Probarlo en una PC](#probarlo-en-una-pc).

> **Estado (27 de noviembre de 2026): Etapa 1, red local.** El software de la etapa está hecho y probado de punta a
> punta en una PC de desarrollo, con el motor simulado, Word en lugar de SuperDrive G2 / WPS y la cámara real
> (Logitech C922). También están las reservas de turnos, el historial y las herramientas para operar la MiniPC
> (actualizar, diagnosticar, respaldar). **Falta instalarlo en la MiniPC del laboratorio** y conectar el Arduino con
> sus sensores. Detalle en [Estado actual](#estado-actual).

---

## Índice

1. [Estado actual](#estado-actual)
2. [Cómo funciona](#cómo-funciona)
3. [Las piezas, una por una](#las-piezas-una-por-una)
4. [Seguridad](#seguridad)
5. [Probarlo en una PC](#probarlo-en-una-pc)
6. [Instalarlo en el laboratorio](#instalarlo-en-el-laboratorio)
7. [Limitaciones conocidas](#limitaciones-conocidas)
8. [Decisiones de diseño](#decisiones-de-diseño)
9. [Estructura del repositorio](#estructura-del-repositorio)
10. [Documentación](#documentación)

---

## Estado actual

```mermaid
timeline
  title ✅ hecho · 🟡 a medias · ⬜ pendiente
  section Etapa 0
    Definiciones del laboratorio : ⬜ Fenómenos a mostrar y sensores : ⬜ Parámetros del CFW500 a bloquear : ⬜ Turnos y responsable presencial
  section Etapa 1
    Red local : ✅ Plataforma web con login y turno : ✅ Login único con Guacamole : ✅ RemoteApp y restricciones, probado con Word : ✅ Telemetría con simulador : ✅ Tablero digital simulado : ✅ Mis archivos : ✅ Cámara Logitech C922 : 🟡 Kit de instalación y operación de la MiniPC : ⬜ Instalar en la MiniPC con SuperDrive G2 y WPS : ⬜ Arduino real y sensores
  section Etapa 2
    Otras sedes : 🟡 Lista blanca de ejecutables : ⬜ Cloudflare Tunnel y Access : ⬜ Prueba piloto con alumnos
  section Etapa 3
    Mejoras : ✅ Reserva de turnos : ✅ Historial de turnos : ⬜ Tablero conectado al hardware real : ⬜ Valores calculados
```

| Componente | Estado | Cómo se probó |
|---|---|---|
| Plataforma web (login, turno de a uno, portal) | ✅ Funciona | Tests automáticos y navegador; desde otra PC y desde un celular por la red local. El turno se libera a los 5 min sin señales del navegador |
| Login único con Guacamole | ✅ Funciona | Contra Guacamole real en Docker: token, apertura sin segundo login y revocación |
| Apps remotas por RemoteApp | ✅ Funciona con Word | Desde el celular se abre solo Word, sin escritorio. **Falta con SuperDrive G2 / WPS en la MiniPC** |
| Restricciones del usuario de Windows | ✅ Funciona | Desde el diálogo "Abrir" de Word, `cmd.exe` queda bloqueado; la sesión se cierra sola al minuto |
| Redirección de carpetas a Documentos | 🟡 Escrito | Falta correr el script actualizado y probarlo |
| Telemetría | ✅ Con simulador | 28 tests; el motor simulado sigue al potenciómetro en vivo. **Falta el Arduino real** (los sensores los define el laboratorio) |
| Tablero digital | ✅ Simulado | Funciona en el portal; **no mueve nada físico**: falta hardware y una revisión de seguridad |
| Mis archivos | ✅ Funciona | Tests (incluye archivo abierto/bloqueado) y prueba en el navegador con una carpeta que hace de Documentos |
| Reservas e historial de turnos | ✅ Funciona | Tests y navegador: el docente reserva franjas, el turno de otro se corta al empezar la reserva, el historial registra cada turno |
| Reinicio del servidor | ✅ Sin cortes | Sesiones, turno y tablero quedan en la base: probado reiniciando con un alumno en turno |
| Kit de instalación de la MiniPC | 🟡 Escrito | Guía y scripts listos; falta la prueba en seco del instalador de servicios |
| Operación: actualizar, diagnosticar, respaldar | 🟡 Probado en desarrollo | `ACTUALIZAR.cmd` (vuelve sola a la versión anterior si la nueva falla), `DIAGNOSTICO.cmd` y respaldo y limpieza diarios: probados en la PC de desarrollo. Falta el modo servicio en la MiniPC. Ver [`OPERACION.md`](OPERACION.md) |
| Cámara (Logitech C922, USB) | ✅ Funciona | Probada con la C922 real en la PC de desarrollo: 10 cuadros/s a 864x480, ~3,8 Mbit/s por espectador, una sola captura para todos y se apaga sola cuando nadie mira. Falta probarla en la MiniPC, con la plataforma como servicio |
| Lista blanca de ejecutables (App Control) | 🟡 Script listo | `lista-blanca.ps1`: probado que arma la política en esta PC; falta instalarla en la MiniPC (auditoría y después aplicada) |
| Acceso desde otras sedes (Cloudflare) | ⬜ Etapa 2 | Requiere dominio y coordinar con Sistemas de la facultad |

Tests automáticos: **14 de la plataforma** y **28 de la telemetría**, todos pasan.

La bitácora completa, con cada decisión y cada problema encontrado, está en [`CONTEXTO.md`](CONTEXTO.md).

---

## Cómo funciona

### Arquitectura

```mermaid
flowchart TB
  subgraph Alumno["Alumno (desde cualquier lugar)"]
    NAV["Navegador<br/>PC o celular"]
  end
  subgraph Lab["Laboratorio"]
    subgraph MiniPC["MiniPC · Windows 11 Pro"]
      PLAT["Plataforma web<br/>FastAPI :8100<br/>login · turno · tablero · archivos"]
      TEL["Telemetría<br/>FastAPI :8000 (solo local)"]
      APPS["SuperDrive G2 / WPS<br/>RemoteApp · usuario UTNAdmin"]
      DOCS[("Documentos<br/>de UTNAdmin")]
      ARCH[("archivos/alumno/turno/")]
    end
    GUAC["Guacamole<br/>Docker :8080"]
    VAR["Variador<br/>WEG CFW500"]
    MOTOR(("Motor"))
    ARD["Arduino<br/>sensores"]
    CAM["Webcam USB<br/>Logitech C922"]
  end
  NAV -- "HTTP(S) · etapa 2: Cloudflare Tunnel" --> PLAT
  NAV -- "imagen de la app" --> GUAC
  PLAT -- "token cifrado" --> GUAC
  GUAC -- "RDP RemoteApp" --> APPS
  APPS -- "USB-RS485" --> VAR
  VAR --> MOTOR
  MOTOR -. "velocidad, corriente" .-> ARD
  ARD -- "USB serie · solo lectura" --> TEL
  PLAT -- "proxy /telemetria" --> TEL
  APPS -- "guarda" --> DOCS
  DOCS -- "al terminar el turno" --> ARCH
  CAM -. "USB" .-> PLAT
  PLAT -- "/camara" --> NAV
```

La idea central: **la MiniPC queda conectada físicamente al banco** y por Internet solo viaja la imagen. SuperDrive G2 y
WPS hablan con el variador localmente por RS485, igual que si el alumno estuviera sentado en el laboratorio.

### Una sesión, paso a paso

```mermaid
sequenceDiagram
  autonumber
  actor A as Alumno
  participant P as Plataforma
  participant G as Guacamole
  participant W as MiniPC (Windows)
  participant T as Telemetría
  A->>P: Inicia sesión (usuario y contraseña)
  P-->>A: Cookie de sesión
  A->>P: Tomar el banco
  P-->>A: Turno asignado (nadie más puede operar)
  A->>P: Abrir SuperDrive G2
  P->>P: Arma la conexión RDP, la firma y la cifra
  P->>G: Pide un token con ese JSON cifrado
  G-->>P: authToken
  P-->>A: Dirección de Guacamole con el token
  A->>G: Ve la app dentro del portal
  G->>W: RDP RemoteApp como UTNAdmin
  loop Cada 30 segundos
    A->>P: Latido (sigo conectado)
  end
  A->>P: Mueve el potenciómetro del tablero digital
  P->>T: Referencia de velocidad
  T-->>A: Datos del motor en vivo (WebSocket)
  A->>P: Terminar turno
  P->>G: Revoca el token (se corta el RDP)
  P->>P: Tablero a cero (motor detenido)
  P->>W: Mueve Documentos a los archivos del alumno
  P-->>A: Aparecen en Mis archivos
```

### El turno: un alumno a la vez

```mermaid
stateDiagram-v2
  state "Banco libre" as Libre
  state "En uso por un alumno" as EnUso
  state "Cierre del turno" as Cierre {
    state "Cortar la conexión RDP" as Cortar
    state "Tablero a cero (motor detenido)" as Cero
    state "Guardar sus archivos y grabaciones" as Guardar
    [*] --> Cortar
    Cortar --> Cero
    Cero --> Guardar
  }
  [*] --> Libre
  Libre --> EnUso: el alumno toma el banco
  EnUso --> EnUso: latido cada 30 s
  EnUso --> Cierre: Terminar turno o Salir
  EnUso --> Cierre: 5 min sin latido (se cortó la conexión)
  EnUso --> Cierre: un docente toma el control
  EnUso --> Cierre: empieza la reserva de otro
  Cierre --> Libre
```

Todas las formas de terminar un turno pasan por el mismo cierre. Así, si al alumno se le corta Internet con el motor
andando, a los 5 minutos el motor se detiene solo y el siguiente alumno encuentra el banco en un estado conocido.

**Reservas:** sin reservas, el banco es del primero que lo toma. Un docente puede reservar franjas para un usuario
(panel **Turnos**): durante esa franja solo ese usuario (o un docente) puede tomar el banco, y si otro lo tenía, su
turno se cierra al empezar la reserva (el portal le avisa desde antes hasta qué hora puede seguir). El alumno ve
cuándo está reservado, pero no por quién. Cada turno terminado queda en el **historial** (quién, cuándo, cuánto
duró, por qué terminó y qué grabó); el alumno ve los suyos y el docente los de todos.

Sesiones, turno, tablero y reservas se guardan en `plataforma.db`: si se reinicia el servidor nadie pierde la sesión
ni el turno. Sin turno, el tablero siempre arranca en cero.

---

## Las piezas, una por una

### 1. Portal y layout

<table>
<tr>
<td width="65%"><img src="docs/img/portal.png" alt="Portal en escritorio"></td>
<td width="35%"><img src="docs/img/celular.png" alt="Portal en celular"></td>
</tr>
<tr><td>En escritorio: la app remota a la izquierda; tablero, cámara, telemetría y archivos a la derecha.</td>
<td>En celular las ventanas se apilan.</td></tr>
</table>

- **Cada ventana se minimiza (–) o se maximiza (▢)**, y el divisor central se arrastra para darle más espacio a la app
  o a la columna derecha. El navegador recuerda la disposición de cada usuario.
- **Pantalla completa (⛶)** para la app remota.
- Los roles son **alumno** y **docente**. El docente ve quién tiene el banco, puede tomar el control y ve los archivos de
  todos.

<p align="center"><img src="docs/img/login.png" alt="Pantalla de ingreso" width="600"></p>

### 2. Apps remotas con login único (Guacamole)

El alumno **no inicia sesión dos veces** y **nunca conoce la contraseña de Windows**. La plataforma arma la conexión
y se la pasa a Guacamole cifrada, usando la extensión oficial `guacamole-auth-json`:

```mermaid
flowchart TB
  J["JSON con el usuario,<br/>la conexión RDP y la contraseña de Windows<br/>vence en 60 s"] --> H["Firma HMAC-SHA256<br/>con la clave compartida"]
  H --> C["Cifrado AES-128-CBC"]
  C --> B["Base64"]
  B -- "lo envía el servidor,<br/>no el navegador" --> G["Guacamole<br/>extensión guacamole-auth-json"]
  G --> TK["authToken"]
  TK --> N["Navegador del alumno<br/>solo recibe el token"]
  N -- "al terminar el turno" --> R["La plataforma revoca el token<br/>y se corta la sesión"]
```

Con **RemoteApp**, Windows muestra solo la ventana de la app, sin escritorio ni menú Inicio. Guacamole además graba
cada sesión en video, para auditoría o evaluación.

### 3. Tablero digital (gemelo del tablero físico)

<table>
<tr>
<td width="50%"><img src="docs/img/foto-tablero.jpg" alt="Tablero físico"></td>
<td width="50%"><img src="docs/img/tablero.png" alt="Tablero digital"></td>
</tr>
<tr><td>Tablero físico del laboratorio</td><td>Tablero digital en el portal</td></tr>
</table>

- **4 llaves**, porque el CFW500 tiene 4 entradas digitales (DI1 a DI4).
- **3 testigos**, que en el gemelo son botones táctiles.
- **Potenciómetro**: manda la referencia de velocidad **mientras se arrastra**, hasta 10 veces por segundo, para poder
  "dibujar" formas de onda en la velocidad del motor.
- **Pantalla del CFW500** navegable con el dial central (▲/▼), **solo lectura**. Muestra los parámetros de lectura
  reales del variador:

| Parámetro | Qué muestra |
|---|---|
| P0001 | Referencia de velocidad (según el potenciómetro) |
| P0002 | Velocidad del motor (rpm) |
| P0003 | Corriente del motor (A) |
| P0005 | Frecuencia de salida (Hz) |
| P0007 | Tensión de salida (V) |

El estado del tablero vive en el servidor: todos ven lo mismo y **solo quien tiene el turno (o un docente) lo cambia**.
**Hoy es simulado: maneja el motor del simulador, no el banco real** (ver [Limitaciones](#limitaciones-conocidas)).

### 4. Telemetría del motor

![Telemetría con una forma de onda dibujada con el potenciómetro](docs/img/telemetria.png)

```mermaid
flowchart TB
  subgraph Fuente["Fuente de datos (una de las dos)"]
    ARD["Arduino real<br/>LAB_FUENTE=serial"]
    SIM["Simulador de motor<br/>LAB_FUENTE=simulador<br/>sigue la referencia con rampa"]
  end
  ARD -- "líneas con checksum<br/>115200 baudios" --> HUB
  SIM --> HUB
  HUB["Telemetría<br/>valida · historial · reparte"] --> CSV[("CSV de la grabación")]
  HUB -- "WebSocket" --> PX["Plataforma /telemetria<br/>con login"]
  PX --> GRAF["Panel Datos del motor<br/>valores y gráficos"]
  PX --> HMI["Pantalla del CFW500<br/>en el tablero digital<br/>P0001 a P0007"]
  POT["Potenciómetro<br/>del tablero digital"] -- "hasta 10 envíos/s<br/>mientras se arrastra" --> API["Plataforma /api/tablero<br/>solo quien tiene el turno"]
  API -- "referencia %" --> SIM
```

- **Es de solo lectura por diseño**: la app nunca le escribe al Arduino.
- Cada línea que manda el Arduino lleva un **checksum**, y las corruptas por ruido eléctrico se descartan.
- La grabación genera un **CSV compatible con Excel en español**.
- El **simulador** imita un motor con variador, con rampa de aceleración y corriente que sube al acelerar. Permite
  desarrollar y probar todo sin el banco.
- **Protocolo con el Arduino** y detalles: [`lab-telemetria/README.md`](lab-telemetria/README.md).

### 5. Mis archivos

<p align="center"><img src="docs/img/mis-archivos.png" alt="Panel Mis archivos" width="800"></p>

Todos los alumnos usan el **mismo usuario de Windows** (`UTNAdmin`). Por eso no sirve una nube compartida, como
OneDrive: cada alumno vería los archivos de todos. La plataforma, en cambio, separa los archivos de cada uno:

```mermaid
flowchart TD
  A["El alumno guarda en Documentos<br/>Escritorio, Descargas, Imágenes: redirigidos a Documentos"] --> B["Termina el turno<br/>botón, inactividad o docente"]
  B --> C["La plataforma mueve Documentos de UTNAdmin<br/>a archivos/alumno/AAAA-MM-DD_HHMM/"]
  B --> D["Corta su grabación de telemetría<br/>y la copia a .../telemetria/"]
  C --> E{"¿Algún archivo<br/>sigue abierto?"}
  E -- No --> F["Documentos queda vacío<br/>para el siguiente alumno"]
  E -- Sí --> G["Reintenta a los 30 s, 1,5 min y 3,5 min<br/>Windows cierra la sesión al minuto"]
  G --> F
  C --> H["Panel Mis archivos<br/>cada alumno descarga lo suyo<br/>el docente ve los de todos"]
  D --> H
```

En la versión final hosteada en un servidor solo cambia **dónde** se guardan: al terminar el turno, la MiniPC los sube
al servidor. Para el alumno no cambia nada.

---

## Seguridad

```mermaid
flowchart TB
  L0["Internet · etapa 2<br/>Cloudflare Access con mail institucional y HTTPS"]
  L1["Plataforma<br/>login, bloqueo tras 5 intentos, un turno a la vez, CSRF, CSP"]
  L2["La plataforma arma la conexión<br/>el alumno no elige qué abrir ni ve contraseñas"]
  L3["RemoteApp<br/>solo la ventana de la app, sin escritorio"]
  L4["Usuario de Windows restringido<br/>sin consola, PowerShell, registro ni Explorador"]
  L5["Usuario de Windows UTNAdmin, sin contraseña<br/>si es administrador, esta capa no protege · carpeta del proyecto solo para admins"]
  L5b["Lista blanca de ejecutables · App Control<br/>solo arranca lo permitido · a instalar en la MiniPC"]
  L6["Red<br/>el puerto 3389 nunca se expone · solo Guacamole llega a la MiniPC"]
  L7["Físico<br/>parada de emergencia, límites del CFW500, tablero a cero al terminar el turno"]
  L0 --> L1 --> L2 --> L3 --> L4 --> L5 --> L5b --> L6 --> L7
```

Puntos clave:

- **El puerto de Escritorio Remoto (3389) nunca se abre a Internet.** Solo Guacamole llega a la MiniPC.
- **Contraseñas** guardadas con scrypt, **bloqueo de 5 minutos** después de 5 intentos fallidos, cookie `HttpOnly` y
  `SameSite=Strict`, chequeo de `Origin` contra CSRF y una política de contenido (CSP) estricta.
- **Los secretos** (clave de Guacamole y, si tuviera, contraseña del usuario de Windows) viven en archivos `.env` que **no están en este
  repositorio**. En la MiniPC, el instalador deja la carpeta legible solo para administradores, así el alumno no puede
  leerlos desde el diálogo "Abrir" de una app.
- **La telemetría no tiene login propio**: escucha solo en la propia PC y se accede a través de la plataforma.
- Detalle de las restricciones de Windows: [`plataforma/windows/RESTRICCIONES.md`](plataforma/windows/RESTRICCIONES.md).

---

## Probarlo en una PC

Funciona con el **motor simulado**, así que no hace falta el banco.

### Opción rápida: doble clic en `INICIAR.cmd` (recomendada)

1. Descargar el proyecto: botón verde **Code → Download ZIP** y descomprimirlo, o `git clone`.
2. Doble clic en **`INICIAR.cmd`**.

El script hace todo solo:

| Paso | Qué hace |
|---|---|
| Python | Si no hay Python 3.11 o superior, instala Python 3.12 solo para tu usuario (no pide administrador) |
| Dependencias | Crea los entornos de Python e instala lo necesario (la primera vez tarda unos minutos) |
| Configuración | Genera los `.env`, la clave compartida con Guacamole y los usuarios de prueba `profe`, `alumno1` y `alumno2` |
| Docker | Si está apagado lo arranca; si no está instalado, ofrece instalarlo |
| Red (opcional) | Con permiso de administrador, abre los puertos 8100 y 8080 en el firewall (solo redes privadas) para entrar desde otra PC |
| Apps (opcional) | Con permiso de administrador, crea el usuario estándar `lab-remoto` y habilita Escritorio Remoto, para que se puedan abrir apps |
| Arranque | Levanta la telemetría, la plataforma y Guacamole |

Al final muestra **las direcciones para entrar** (desde esa PC y desde otra de la red), **los usuarios y contraseñas**
(también quedan en `CREDENCIALES-PRUEBA.txt`) y **la lista de lo que haya que hacer a mano**, por ejemplo cambiar la
red de "Pública" a "Privada".

Para apagar todo: **`DETENER.cmd`**. También ofrece deshacer la configuración de Windows.

> En Windows **Home** se puede probar todo menos abrir las apps remotas, porque Home no acepta Escritorio Remoto.
> En Windows **Pro**, abrir una app puede pedir desconectar a quien esté usando esa PC: admite una sola sesión a la vez.

### Opción manual

Requisitos: Windows, Python 3.11 o superior y Docker Desktop (para Guacamole).

**1. Telemetría**, con el motor simulado:

```powershell
cd lab-telemetria
py -m venv .venv; .venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
python -m app
```

**2. Guacamole.** Primero generá la clave compartida:

```powershell
cd plataforma
py -m venv .venv; .venv\Scripts\activate
pip install -r requirements.txt
python -m app clave
```

Poné esa clave en `plataforma\guacamole\.env` como `JSON_SECRET_KEY=<la clave>` y levantá Guacamole:

```powershell
cd guacamole; docker compose up -d; cd ..
```

**3. Plataforma.** Copiá `.env.example` como `.env` y completá `PLAT_GUACAMOLE_CLAVE` (la misma clave), el usuario y la
contraseña de Windows para RDP y las apps:

```powershell
python -m app usuario crear profe --rol docente
python -m app
```

Abrir **http://localhost:8100**. Para probar sin SuperDrive G2 / WPS se puede publicar Word o el escritorio entero; ver
[`plataforma/README.md`](plataforma/README.md) y [`prueba-word/GUIA.md`](prueba-word/GUIA.md).

**Tests:** `pytest`, dentro de `plataforma` y de `lab-telemetria`.

---

## Instalarlo en el laboratorio

```mermaid
flowchart TB
  subgraph Internet
    AL["Alumnos de otras sedes"]
    CF["Cloudflare Access + Tunnel<br/>etapa 2"]
  end
  subgraph Red["Red de la facultad"]
    ALI["PCs de la facultad<br/>etapa 1"]
    subgraph MP["MiniPC · Windows 11 Pro"]
      SVC["Tareas al inicio de Windows<br/>Plataforma :8100 · Telemetría :8000"]
      RDP["Escritorio Remoto :3389<br/>usuario UTNAdmin"]
    end
    GB["Guacamole :8080<br/>A: equipo Linux aparte<br/>B: Docker en la MiniPC"]
  end
  AL --> CF
  CF --> SVC
  CF -- "/guacamole" --> GB
  ALI -- ":8100" --> SVC
  ALI -- ":8080" --> GB
  GB -- "RDP, solo desde este equipo" --> RDP
```

La guía paso a paso, con la lista de verificación final, está en **[`INSTALACION-MINIPC.md`](INSTALACION-MINIPC.md)**.
Los scripts que usa están en [`plataforma/windows/`](plataforma/windows/):

| Script | Qué hace |
|---|---|
| `preparar-remoteapp.ps1` | Publica SuperDrive G2 y WPS como RemoteApp, configura el cierre automático de sesiones desconectadas y cierra las que hayan quedado colgadas |
| `restringir-usuario.ps1` | Bloquea consola, PowerShell, registro, Explorador, etc. para el usuario remoto y redirige sus carpetas a Documentos |
| `instalar-servicios.ps1` | Deja la plataforma y la telemetría arrancando solas con Windows y protege la carpeta del proyecto |

### Actualizar una instalación

Doble clic en **`ACTUALIZAR.cmd`**. Baja la última versión publicada en la rama **`main`** de GitHub y la instala sin
tocar la configuración (`.env`), los usuarios (`plataforma.db`) ni los archivos de los alumnos. **Si la versión nueva no
arranca, vuelve sola a la anterior.**

```mermaid
flowchart TB
  A["ACTUALIZAR.cmd"] --> B{"¿Hay versión nueva<br/>en main?"}
  B -- No --> Z["No hace nada"]
  B -- Sí --> C["Muestra los cambios<br/>y anota la versión actual"]
  C --> D["Detiene plataforma y telemetría"]
  D --> E["Baja el código nuevo<br/>git, o ZIP de GitHub si no hay git"]
  E --> F["Instala dependencias nuevas<br/>avisa de opciones nuevas en .env.example"]
  F --> G["Arranca y verifica que responda"]
  G -- Responde --> OK["Actualizado"]
  G -- No responde --> R["Vuelve a la versión anterior<br/>y la arranca"]
```

- Funciona igual en la MiniPC (servicios del Programador de tareas; pide administrador) y en una PC de prueba
  (`INICIAR.cmd`).
- Si la carpeta es un clon de git, actualiza con `git`. Si se descargó como ZIP, baja el ZIP de GitHub y guarda un
  respaldo del código en `<carpeta>-respaldo` para poder volver.
- No actualiza si alguien modificó archivos del proyecto en esa PC, para no pisarlos: muestra cuáles son.

**Cómo publicar cambios sin romper la MiniPC:** la MiniPC sigue solo a `main`. Las iteraciones se hacen en otra rama
(por ejemplo `desarrollo`), se prueban en la PC de desarrollo (tests + `INICIAR.cmd`) y recién ahí se pasan a `main`.

```mermaid
flowchart LR
  D["Rama desarrollo<br/>iteraciones en curso"] -- "probado:<br/>tests + INICIAR.cmd" --> M["Rama main<br/>versión estable"]
  M -- "ACTUALIZAR.cmd" --> P["MiniPC del laboratorio"]
  M -- "ACTUALIZAR.cmd" --> Q["PC del profesor"]
```

---

## Limitaciones conocidas

- **Windows 11 Pro admite una sola sesión a la vez.** Si hay alguien con la sesión iniciada en la MiniPC, Windows le
  pregunta al alumno si quiere desconectarlo. En la MiniPC nadie debería quedar con la sesión iniciada en la consola.

  <p align="center"><img src="docs/img/limite-una-sesion.png" alt="Aviso de Windows: otro usuario ya inició sesión" width="700"></p>

- **RemoteApp en Windows Pro funciona, pero Microsoft no lo soporta oficialmente.** Se probó con Word. La pantalla
  negra que apareció en las pruebas venía de sesiones viejas que quedaban abiertas, y ya está resuelta: ver
  [`RESTRICCIONES.md`](plataforma/windows/RESTRICCIONES.md).
- **Las restricciones de Windows son políticas del shell.** Si un programa abre otros por su cuenta, no lo frenan.
  Para eso está la lista blanca de ejecutables (`lista-blanca.ps1`, App Control), que hay que instalar en la MiniPC
  antes de abrir a Internet. Es para toda la PC, no solo para el usuario remoto: primero va en modo auditoría.
- **SuperDrive G2 y WPS no pueden usar el puerto RS485 al mismo tiempo.** El alumno usa uno y después el otro.
- **El tablero digital no mueve el banco real.** Para eso hace falta hardware que genere 0-10 V en la entrada
  analógica del CFW500 y active sus entradas digitales, y una revisión de seguridad (parada de emergencia,
  enclavamientos, qué pasa si se corta la conexión).
- **La cámara** es una webcam USB: tiene que estar enchufada en la PC donde corre la plataforma (la MiniPC). Cada
  espectador recibe unos 3,8 Mbit/s con la configuración por defecto (864x480, 10 cuadros por segundo; 640x360 baja
  a ~2,2 Mbit/s). **`/camara` no pide login:** en la red de la facultad la ve cualquiera que sepa la dirección; desde
  Internet la cubre Cloudflare Access.
- **Si se corta la conexión del alumno, el turno se libera a los 5 minutos.** Recién ahí el tablero vuelve a cero y
  el banco queda libre para otro.
- **El usuario remoto es `UTNAdmin`, sin contraseña.** Para que Escritorio Remoto lo acepte se desactiva la
  protección de Windows contra cuentas sin contraseña en toda la MiniPC, y si `UTNAdmin` es administrador el alumno
  tiene control total de la PC (las restricciones no lo frenan). Lo más seguro sería un usuario estándar con contraseña.
- **Licencias:** falta confirmar que las de SuperDrive G2 y WPS permitan el uso remoto.

---

## Decisiones de diseño

| Decisión | Por qué |
|---|---|
| Guacamole + RemoteApp en lugar de TeamViewer o similares | Funciona en el navegador, sin instalar nada; es software libre; maneja una conexión a la vez y graba las sesiones |
| La MiniPC queda conectada al banco | Más simple y robusto que redirigir puertos serie por Internet: solo viaja la imagen |
| Windows 11 Pro, sin Windows Server | Con un solo usuario a la vez alcanza; no hace falta comprar licencias |
| Login único con `guacamole-auth-json` | Un solo login, la contraseña de Windows queda en el servidor y Guacamole no necesita base de datos |
| La telemetría detrás de la plataforma | Un solo login y una sola dirección (simplifica Cloudflare); el código de la telemetría queda simple |
| "Mis archivos" en lugar de OneDrive | Todos comparten el mismo usuario de Windows: con OneDrive cada uno vería lo de todos |
| Tablero a cero al terminar el turno | El siguiente alumno nunca encuentra el motor andando, y si se corta la conexión el motor se detiene |
| Programador de tareas de Windows para los servicios | Ya viene con Windows; no hay que instalar herramientas extra |
| Sin frameworks de frontend | HTML y JavaScript simples: menos dependencias y menos mantenimiento |

El porqué de cada una, con fecha, está en la bitácora de [`CONTEXTO.md`](CONTEXTO.md).

---

## Estructura del repositorio

| Carpeta / archivo | Qué hay |
|---|---|
| [`plataforma/`](plataforma/) | La web principal (FastAPI): login, turno, tablero digital, Mis archivos, proxy de la telemetría |
| [`plataforma/app/static/`](plataforma/app/static/) | El portal: HTML, CSS y JavaScript sin frameworks (`tablero.js` es el gemelo digital) |
| [`plataforma/guacamole/`](plataforma/guacamole/) | Guacamole en Docker, sin base de datos |
| [`plataforma/windows/`](plataforma/windows/) | Scripts de PowerShell para preparar la MiniPC |
| [`lab-telemetria/`](lab-telemetria/) | Lectura del Arduino, simulador del motor, gráficos y grabación a CSV |
| [`lab-telemetria/firmware/`](lab-telemetria/firmware/) | Sketch de ejemplo para el Arduino |
| [`prueba-word/`](prueba-word/) | Prueba de concepto original (Guacamole + Word), con su guía |
| [`docs/`](docs/) | Diagramas (`DIAGRAMAS.md` y `diagrams/*.html`) y capturas (`img/`) |
| `INICIAR.cmd` / `DETENER.cmd` | Puesta en marcha y apagado con doble clic, para probarlo en cualquier PC |
| `ACTUALIZAR.cmd` | Actualiza una instalación a la última versión de `main`, con vuelta atrás automática |
| [`inicio-rapido/`](inicio-rapido/) | Los scripts de PowerShell que usan `INICIAR.cmd` y `DETENER.cmd` |
| [`CONTEXTO.md`](CONTEXTO.md) | Bitácora del proyecto: decisiones, pruebas, problemas y pendientes |
| [`INSTALACION-MINIPC.md`](INSTALACION-MINIPC.md) | Guía de instalación en el laboratorio |
| `Propuesta experiencia remota.pdf` | Propuesta técnica original, con requisitos y plan de trabajo |

---

## Documentación

- **[`docs/DIAGRAMAS.md`](docs/DIAGRAMAS.md)**: los 9 diagramas del proyecto. También están como páginas HTML en
  [`docs/diagrams/`](docs/diagrams/) para abrir en el navegador y se regeneran con
  `python docs/diagrams/generar.py`.
- **[`CONTEXTO.md`](CONTEXTO.md)**: bitácora con el contexto completo.
- **[`INSTALACION-MINIPC.md`](INSTALACION-MINIPC.md)**: instalación en el laboratorio.
- **[`plataforma/README.md`](plataforma/README.md)** y **[`lab-telemetria/README.md`](lab-telemetria/README.md)**:
  detalle técnico de cada parte.
- **[`plataforma/windows/RESTRICCIONES.md`](plataforma/windows/RESTRICCIONES.md)**: cómo se limita al alumno a ciertas
  apps.
- **[`Propuesta experiencia remota.pdf`](Propuesta%20experiencia%20remota.pdf)**: propuesta presentada al laboratorio.

## Tecnologías

Python 3 · FastAPI · Uvicorn · SQLite · Apache Guacamole (Docker) · RDP / RemoteApp · uPlot · HTML/CSS/JS sin
frameworks · PowerShell · Arduino · Mermaid (diagramas).

## Autoría y licencia

Desarrollado por **Fran Milesi**. La licencia y las condiciones de uso y difusión están **a definir con el
laboratorio**. Mientras tanto, todos los derechos quedan reservados.
