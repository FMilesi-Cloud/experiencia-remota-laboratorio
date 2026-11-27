# Diagramas

Todos los diagramas del proyecto. GitHub los dibuja directamente; también están como páginas HTML en [`docs/diagrams/`](diagrams/) (abrirlas en el navegador). Se generan con `python docs/diagrams/generar.py`.

## Arquitectura general

Qué piezas hay, dónde corre cada una y cómo se conectan. El alumno solo necesita un navegador.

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

HTML: [`diagrams/arquitectura.html`](diagrams/arquitectura.html)

## Una sesión de laboratorio, paso a paso

Desde que el alumno inicia sesión hasta que termina su turno y descarga sus archivos.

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

HTML: [`diagrams/sesion-del-alumno.html`](diagrams/sesion-del-alumno.html)

## Estados del turno

Un solo alumno opera el banco a la vez. Todas las formas de terminar un turno dejan el banco en un estado seguro.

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

HTML: [`diagrams/estados-del-turno.html`](diagrams/estados-del-turno.html)

## Login único con Guacamole

Cómo entra el alumno a SuperDrive G2 / WPS sin un segundo login y sin conocer nunca la contraseña de Windows.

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

HTML: [`diagrams/login-unico-guacamole.html`](diagrams/login-unico-guacamole.html)

## Telemetría y tablero digital

De dónde salen los datos del motor y cómo el potenciómetro del tablero digital maneja el motor simulado.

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

HTML: [`diagrams/telemetria-y-tablero.html`](diagrams/telemetria-y-tablero.html)

## Mis archivos

Cómo llegan al alumno los archivos que guardó en la MiniPC, sin que el siguiente alumno los vea.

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

HTML: [`diagrams/mis-archivos.html`](diagrams/mis-archivos.html)

## Capas de seguridad

Ninguna capa alcanza sola: se apilan desde Internet hasta el banco físico.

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

HTML: [`diagrams/capas-de-seguridad.html`](diagrams/capas-de-seguridad.html)

## Despliegue en el laboratorio

Dónde se instala cada cosa. Etapa 1: red de la facultad. Etapa 2: acceso desde otras sedes.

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

HTML: [`diagrams/despliegue.html`](diagrams/despliegue.html)

## Estado del proyecto

Qué está hecho, qué está a medias y qué falta, por etapa del plan de trabajo.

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

HTML: [`diagrams/estado-del-proyecto.html`](diagrams/estado-del-proyecto.html)
