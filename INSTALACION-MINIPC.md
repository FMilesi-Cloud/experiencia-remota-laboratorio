# Instalación en la MiniPC del laboratorio (Etapa 1: red local)

Guía para dejar todo funcionando en la MiniPC (Windows 11 Pro): SuperDrive G2 y WPS por RemoteApp,
la plataforma y la telemetría arrancando solas con Windows. Todo lo que dice "PowerShell como administrador":
menú Inicio → escribir PowerShell → clic derecho → **Ejecutar como administrador**.

Tiempo estimado: una tarde. Lo probado en la PC de desarrollo está en `CONTEXTO.md`.

## 0. Antes de ir

- [ ] Decisiones del laboratorio (sección 7 de la propuesta): sensores, parámetros del CFW500 a bloquear,
      responsable presencial, licencias de SuperDrive G2 / WPS para uso remoto.
- [ ] Usuario administrador de la MiniPC e Internet en la MiniPC (para instalar Python y dependencias).
- [ ] **Dónde corre Guacamole** (ver paso 4). Para la primera prueba alcanza con la opción B.
- [ ] Esta carpeta en un pendrive, **sin** `.venv`, `.env`, `*.db`, `logs`, `grabaciones` ni `guacamole/grabaciones`
      (esos son de la PC de desarrollo).

## 1. Windows y el usuario remoto

1. Instalar **Python 3.12** desde python.org. En el instalador: *Customize installation* → tildar
   **Install Python for all users** y **Add Python to environment variables**.
2. Copiar la carpeta del proyecto a **`C:\lab-remoto`** (sin espacios en la ruta).
3. El usuario remoto es **`UTNAdmin`**, la cuenta que ya tiene la MiniPC, **sin contraseña** (decisión del
   2026-11-27). Habilitar Escritorio Remoto (PowerShell como administrador):
   ```powershell
   Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0
   Enable-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP
   ```
   **Lo que implica** (ver `CONTEXTO.md`):
   - Windows no deja entrar por Escritorio Remoto sin contraseña: en el paso 2 se desactiva esa protección para
     toda la PC (`-PermitirSinContrasena`). Cualquiera en la red puede entrar a la MiniPC como `UTNAdmin`: el
     puerto 3389 no se tiene que abrir a nada más que a Guacamole (paso 6).
   - Si `UTNAdmin` es administrador, el alumno tiene control total de la PC: puede leer los `.env`, saltear las
     restricciones e instalar programas.
   - Si Guacamole muestra una pantalla pidiendo usuario y contraseña o no conecta, probar
     `PLAT_RDP_SEGURIDAD=tls` en `plataforma\.env` (a verificar en la MiniPC).
4. Verificar que SuperDrive G2 y WPS abren y **se comunican con el variador** desde `UTNAdmin` (el puerto COM del
   USB-RS485 tiene que ser accesible). Anotar dónde guardan/abren archivos de parámetros.
5. **Cámara (Logitech C922):** enchufarla en la MiniPC, apuntando al banco. En Configuración → Privacidad y
   seguridad → Cámara, dejar activado **Acceso a la cámara** y **Permitir que las aplicaciones de escritorio accedan a
   la cámara** (la plataforma corre como servicio y la abre con OpenCV). Ningún otro programa tiene que tenerla abierta.
6. Encontrar la ruta de cada `.exe` (no hace falta administrador):
   ```powershell
   powershell -ExecutionPolicy Bypass -File C:\lab-remoto\plataforma\windows\buscar-apps-weg.ps1
   ```
   Busca en los accesos directos, los programas instalados y Archivos de programa, y arma el comando de
   `preparar-remoteapp.ps1` del paso 2 (revisar que las rutas sean las correctas). Si no encuentra nada: Inicio →
   buscar la app → clic derecho → *Abrir ubicación de archivo* (dos veces si es un acceso directo).

## 2. Publicar las apps y restringir el usuario

**Lo más simple: doble clic en `PUBLICAR-APPS-WEG.cmd`** (en la carpeta del proyecto; pide administrador). Busca
SuperDrive G2 y WPS, muestra lo que encontró y pide confirmación, las publica como RemoteApp para el usuario de
`PLAT_RDP_USUARIO`, cambia `PLAT_APPS` en `plataforma\.env` (así el portal deja de mostrar el "Escritorio de prueba")
y reinicia la plataforma. Se puede repetir sin problema (por ejemplo, después de reinstalar una app).

A mano, si el buscador no las encuentra, PowerShell como administrador en `C:\lab-remoto\plataforma\windows`:

```powershell
powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario UTNAdmin -PermitirSinContrasena `
    -App "SuperDriveG2=C:\RUTA\REAL\SuperDriveG2.exe", "WPS=C:\RUTA\REAL\WPS.exe"
```
y en `plataforma\.env`:
`PLAT_APPS=[{"nombre": "SuperDrive G2", "remote_app": "||SuperDriveG2"}, {"nombre": "WPS", "remote_app": "||WPS"}]`.

Qué hace cada uno: `plataforma/windows/RESTRICCIONES.md`.

**`restringir-usuario.ps1` sobre `UTNAdmin`, pensarlo antes:** bloquea consola, PowerShell, registro, Administrador
de tareas, Panel de control y Explorador **también cuando se usa `UTNAdmin` en la MiniPC**, y redirige su
Escritorio y Descargas a Documentos. Hay que correrlo desde **otra** cuenta de administrador (el script se niega a
restringir la cuenta con la que se corre). Si `UTNAdmin` es la única cuenta para administrar la MiniPC, no
correrlo, o crear antes otra cuenta de administrador:
```powershell
powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario UTNAdmin
```

## 3. Configuración (`.env`)

Generar la clave compartida con Guacamole (anotarla, se usa en dos lugares):
```powershell
py -c "import secrets; print(secrets.token_hex(16))"
```

**`C:\lab-remoto\plataforma\.env`** (copiar de `.env.example`):
```
PLAT_HOST=0.0.0.0                      # para entrar desde otras PCs de la red
PLAT_GUACAMOLE_CLAVE=<la clave>
PLAT_GUACAMOLE_URL_INTERNA=http://<equipo-guacamole>:8080/guacamole
PLAT_GUACAMOLE_URL_PUBLICA=http://<equipo-guacamole>:8080/guacamole
PLAT_RDP_HOST=<IP de la MiniPC>        # opción B: host.docker.internal
PLAT_RDP_USUARIO=UTNAdmin
PLAT_RDP_PASSWORD=                     # vacía: UTNAdmin no tiene contraseña
PLAT_APPS=[{"nombre": "SuperDrive G2", "remote_app": "||SuperDriveG2"}, {"nombre": "WPS", "remote_app": "||WPS"}]
PLAT_CAMARA_USB=0                      # la webcam USB (Logitech C922) enchufada en la MiniPC
PLAT_CAMARA_URL=                       # solo si fuera una cámara IP: MJPEG, ej. http://usuario:clave@<ip>/video.mjpg
PLAT_CARPETA_DOCUMENTOS=C:\Users\UTNAdmin\Documents   # "Mis archivos"
```
**Ojo con `PLAT_CARPETA_DOCUMENTOS`:** al terminar cada turno se **mueve todo** lo que haya en Documentos de
`UTNAdmin` a los archivos del alumno. Si alguien usa `UTNAdmin` para otra cosa y guarda en Documentos, sus archivos
terminan en "Mis archivos" del alumno de turno. Dejarlo vacío si no se puede garantizar.

**`C:\lab-remoto\lab-telemetria\.env`** (copiar de `.env.example`):
```
LAB_FUENTE=serial                      # "simulador" si el Arduino todavía no está
LAB_PUERTO_SERIE=COM?                  # Administrador de dispositivos → Puertos (COM y LPT)
LAB_HOST=127.0.0.1                     # NO cambiar: se entra por la plataforma
LAB_EMBEBER_EN=["'self'"]
```

## 4. Guacamole

Necesita Docker. Dos opciones:

| | A. Equipo Linux aparte (recomendada a futuro) | B. Docker Desktop en la MiniPC (para la primera prueba) |
|---|---|---|
| Qué es | Un equipo chico con Linux (otra mini PC o Raspberry Pi 4/5 de 4 GB) en la misma red | Docker Desktop instalado en la misma MiniPC |
| A favor | Arranca solo, no depende de sesiones de Windows, separa el acceso web de la MiniPC | No hay que comprar nada |
| En contra | Un equipo más | Docker Desktop solo corre con un administrador con sesión iniciada en la MiniPC; si esa sesión se cierra, se cae Guacamole. **A verificar:** si el cierre automático de sesiones desconectadas (1 min) afecta la sesión del administrador. Revisar licencia de Docker Desktop para la facultad. |

En cualquiera de las dos, en la carpeta `plataforma/guacamole` de ese equipo:
```
# guacamole/.env
JSON_SECRET_KEY=<la misma clave>
GUAC_ESCUCHAR=0.0.0.0      # opción A (otras PCs entran). Opción B: dejar 127.0.0.1 si solo se prueba local
```
```powershell
docker compose up -d
```

## 5. Instalar los servicios

PowerShell como administrador:
```powershell
cd C:\lab-remoto\plataforma\windows
powershell -ExecutionPolicy Bypass -File instalar-servicios.ps1
```
Crea los entornos de Python, instala dependencias, **deja `C:\lab-remoto` legible solo para administradores**
(los `.env` tienen la clave de Guacamole; el alumno no tiene que poder leerlos. Si `UTNAdmin` es administrador,
esta protección no lo frena)
y registra dos tareas en el Programador de tareas (carpeta *Laboratorio remoto*) que arrancan con Windows.
Al final verifica que respondan. Logs: `plataforma\logs\servicio.log` y `lab-telemetria\logs\servicio.log`.

Crear los usuarios de la plataforma (misma consola de administrador):
```powershell
cd C:\lab-remoto\plataforma
.venv\Scripts\python -m app usuario crear profe --rol docente
.venv\Scripts\python -m app usuario crear alumno1
```

## 6. Red

```powershell
# Plataforma accesible desde la red de la facultad (no desde Internet)
New-NetFirewallRule -DisplayName "Laboratorio remoto - plataforma" -Direction Inbound -Protocol TCP -LocalPort 8100 -Profile Domain,Private -Action Allow
# Opción A: el Escritorio Remoto solo acepta conexiones del equipo de Guacamole
Set-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP -RemoteAddress <IP del equipo Guacamole>
```
Opción B: el RDP llega desde Docker en la misma PC; no abrir el 3389 a la red (Configuración → Red: perfil privado
y probar). Nunca abrir puertos en el router de la facultad: el acceso externo es la Etapa 2 (Cloudflare Tunnel).

## 7. Prueba completa (checklist)

Desde otra PC de la red, `http://<IP de la MiniPC>:8100`:

- [ ] Login con `alumno1` → **Tomar el banco** → **SuperDrive G2**: se ve solo la app, sin escritorio.
- [ ] SuperDrive G2 se comunica con el variador. Cerrarlo, abrir **WPS** y repetir (no pueden usar el puerto a la vez).
- [ ] Desde la app: Archivo → Abrir → `C:\Windows\System32\cmd.exe` → tiene que estar **bloqueado**.
- [ ] Se ve la cámara en el portal (la luz de la C922 se prende solo mientras alguien mira). **A verificar:** que el servicio
      (cuenta SYSTEM) pueda abrir la webcam; si no, ver `plataforma\logs\servicio.log`.
- [ ] Desde la app: intentar abrir `C:\lab-remoto\plataforma\.env` → **acceso denegado**.
- [ ] Telemetría con el Arduino real; **Grabar** un CSV y descargarlo.
- [ ] Con otro usuario en otro navegador: el banco figura ocupado; como `profe`: **Tomar el control** corta al alumno.
- [ ] Guardar un archivo desde SuperDrive G2 (en Documentos) → **Terminar turno** → aparece en **Mis archivos**
      y se descarga; `C:\Users\UTNAdmin\Documents` queda vacío. Con otro alumno: no ve nada del anterior.
- [ ] Con el potenciómetro arriba, **Terminar turno** → el tablero vuelve a cero.
- [ ] **Terminar turno** → en la MiniPC, `query user` deja de mostrar la sesión remota de `UTNAdmin` en ~1 min.
- [ ] **Reiniciar la MiniPC** sin iniciar sesión → la plataforma vuelve a responder sola.
- [ ] Medir la latencia percibida al mover/clickear en la app.

## 8. Lista blanca de ejecutables (antes de abrir a Internet)

Cuando todo lo anterior anda. PowerShell como administrador, en `C:\lab-remoto\plataforma\windows`:

```powershell
powershell -ExecutionPolicy Bypass -File lista-blanca.ps1            # auditoría: no bloquea, solo registra
```
Usar todo normalmente: una práctica completa con SuperDrive G2 y WPS, grabar telemetría, reiniciar la MiniPC.
Después:
```powershell
powershell -ExecutionPolicy Bypass -File lista-blanca.ps1 -Revisar   # qué se habría bloqueado
```
Si aparece algo que tiene que andar (por ejemplo SuperDrive instalado fuera de Archivos de programa), repetir el
primer paso con `-Permitir "C:\carpeta\de\eso"`. Cuando `-Revisar` no muestra nada legítimo:
```powershell
powershell -ExecutionPolicy Bypass -File lista-blanca.ps1 -Aplicar   # bloquea de verdad
```
y repetir la prueba completa del paso 7. Para sacarla: `-Quitar`. **Ojo:** vale para toda la PC, también para el
administrador.

## Mantenimiento

- **Actualizar:** doble clic en **`ACTUALIZAR.cmd`** (pide administrador). Baja la última versión de la rama `main`,
  instala dependencias, reinicia los servicios y verifica que respondan; si la versión nueva no arranca, vuelve sola
  a la anterior. No toca `.env`, `plataforma.db` ni los archivos de los alumnos.
  Recomendado: instalar con git (`winget install Git.Git` y `git clone https://github.com/FMilesi-Cloud/experiencia-remota-laboratorio.git C:\lab-remoto`)
  para que las actualizaciones sean con git. Si se instaló desde un ZIP, también funciona (baja el ZIP de GitHub).
- **Desinstalar:** `instalar-servicios.ps1 -Quitar` y `restringir-usuario.ps1 -Usuario UTNAdmin -Quitar` (si se aplicó).
- Las grabaciones de video de cada sesión quedan en `guacamole/grabaciones` del equipo de Guacamole.
