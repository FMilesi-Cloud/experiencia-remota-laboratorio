# Revisa una instalación del laboratorio remoto y dice qué está bien y qué falta, con cómo arreglarlo.
# Solo mira: no cambia nada. Se ejecuta con doble clic en DIAGNOSTICO.cmd (pide administrador para ver todo).
# Deja una copia del informe en logs\diagnostico-AAAA-MM-DD_HHMM.txt para poder mandarla.

$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$Raiz = Split-Path $PSScriptRoot -Parent
$Plat = Join-Path $Raiz "plataforma"
$Tel = Join-Path $Raiz "lab-telemetria"
$informe = New-Object System.Collections.Generic.List[string]
$cuenta = @{ OK = 0; AVISO = 0; FALTA = 0 }

function Linea($t, $color = "White") { Write-Host $t -ForegroundColor $color; $script:informe.Add($t) }
function Seccion($t) { Linea ""; Linea "== $t" Cyan }
function Ok($t) { Linea "   OK     $t" Green; $script:cuenta.OK++ }
function Aviso($t, $arreglo = "") { Linea "   AVISO  $t" Yellow; if ($arreglo) { Linea "          -> $arreglo" Yellow }; $script:cuenta.AVISO++ }
function Falta($t, $arreglo = "") { Linea "   FALTA  $t" Red; if ($arreglo) { Linea "          -> $arreglo" Red }; $script:cuenta.FALTA++ }
function Info($t) { Linea "          $t" Gray }
function Responde($url) {
    try { return (Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 5).StatusCode -eq 200 } catch { return $false }
}
function Leer-Env($ruta) {
    $d = @{}
    if (Test-Path $ruta) { foreach ($l in Get-Content $ruta -Encoding UTF8 -ErrorAction SilentlyContinue) { if ($l -match '^\s*([A-Z_]+)=(.*)$') { $d[$Matches[1]] = $Matches[2].Trim() } } }
    return $d
}

$esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
$tareas = @(Get-ScheduledTask -TaskPath "\Laboratorio remoto\" -ErrorAction SilentlyContinue)
$tareasServicio = @($tareas | Where-Object TaskName -in "Plataforma", "Telemetria")
$modo = if ($tareasServicio.Count) { "servicio (MiniPC)" } else { "prueba (INICIAR.cmd)" }

Linea "Laboratorio remoto - diagnóstico  ·  $(Get-Date -Format 'dd/MM/yyyy HH:mm')" White
Linea "Carpeta: $Raiz  ·  modo: $modo  ·  $(if ($esAdmin) { 'con administrador' } else { 'SIN administrador (algunas pruebas se saltean)' })"

# ------------------------------------------------------------------ Windows
Seccion "Windows"
$so = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ($so.EditionID -match "Core") { Falta "Windows $($so.EditionID) (Home): no acepta Escritorio Remoto" "Hace falta Windows Pro para abrir apps remotas" }
else { Ok "Windows $($so.EditionID) $($so.DisplayVersion)" }
$disco = Get-PSDrive ($Raiz.Substring(0, 1))
$libreGB = [math]::Round($disco.Free / 1GB, 1)
if ($libreGB -lt 5) { Falta "Quedan $libreGB GB libres en el disco $($disco.Name):" "Liberar espacio; las grabaciones de video de Guacamole crecen con cada sesión (ver mantenimiento.ps1)" }
elseif ($libreGB -lt 15) { Aviso "Quedan $libreGB GB libres en el disco $($disco.Name):" "Revisar grabaciones de Guacamole y respaldos viejos" }
else { Ok "Espacio libre en $($disco.Name): $libreGB GB" }
$fisicas = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq "Up" | ForEach-Object ifIndex)
$red = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $fisicas -contains $_.InterfaceIndex }) | Select-Object -First 1
if ($red) {
    $perfil = (Get-NetConnectionProfile -InterfaceIndex $red.InterfaceIndex -ErrorAction SilentlyContinue).NetworkCategory
    $ip = $red.IPv4Address[0].IPAddress
    if ("$perfil" -eq "Public") { Aviso "Red $($red.InterfaceAlias) ($ip) marcada como PÚBLICA: otras PCs no van a poder entrar" "Configuración > Red e Internet > la conexión > Tipo de perfil de red: Privada" }
    else { Ok "Red $($red.InterfaceAlias): $ip ($perfil)" }
} else { Aviso "No hay conexión de red con salida" }

# ------------------------------------------------------------------ Proyecto
Seccion "Proyecto"
if (Test-Path (Join-Path $Raiz ".git")) {
    $g = { & git -c "safe.directory=$($Raiz -replace '\\', '/')" -C $Raiz @args }
    Info "Versión: $(& $g log -1 --format='%h · %ad · %s' --date=format:'%d/%m/%Y') (rama $(& $g branch --show-current))"
    $modificados = & $g status --porcelain --untracked-files=no
    if ($modificados) { Aviso "Hay archivos del proyecto modificados en esta PC: ACTUALIZAR.cmd no va a actualizar" ($modificados -join ", ") }
} elseif (Test-Path (Join-Path $Raiz ".version-instalada")) { Info "Versión: $((Get-Content (Join-Path $Raiz '.version-instalada') -Raw).Trim())" }
foreach ($par in @(@($Plat, "plataforma"), @($Tel, "lab-telemetria"))) {
    $py = Join-Path $par[0] ".venv\Scripts\python.exe"
    if (-not (Test-Path $py)) { Falta "$($par[1]): no hay entorno de Python" "Abrir INICIAR.cmd (prueba) o instalar-servicios.ps1 (MiniPC)"; continue }
    & $py -c "import fastapi, uvicorn" *> $null
    if ($LASTEXITCODE -eq 0) { Ok "$($par[1]): entorno de Python y dependencias" }
    else { Falta "$($par[1]): el entorno de Python no funciona" "Borrar $($par[1])\.venv y volver a abrir INICIAR.cmd / instalar-servicios.ps1" }
    if (-not (Test-Path (Join-Path $par[0] ".env"))) { Falta "$($par[1]): falta el archivo .env" "Copiar .env.example como .env y completarlo" }
}
if ($modo -like "servicio*") {
    $acl = (Get-Acl $Raiz).Access | Where-Object { $_.IdentityReference -match "Usuarios|Users|Todos|Everyone|Usuarios autentificados|Authenticated" }
    if ($acl) { Falta "La carpeta del proyecto la pueden leer usuarios comunes: el usuario remoto podría leer los .env (contraseñas)" "Volver a correr instalar-servicios.ps1 (sin -SinProtegerCarpeta)" }
    else { Ok "Carpeta del proyecto protegida (solo administradores)" }
}

# ------------------------------------------------------------------ Configuración de la plataforma
Seccion "Configuración de la plataforma"
$cfg = $null
$pyPlat = Join-Path $Plat ".venv\Scripts\python.exe"
if ((Test-Path $pyPlat) -and (Test-Path (Join-Path $Plat ".env"))) {
    Push-Location $Plat
    $json = & $pyPlat (Join-Path $PSScriptRoot "diagnostico_plataforma.py") 2>$null
    Pop-Location
    try { $cfg = $json | ConvertFrom-Json } catch { Falta "No se pudo leer la configuración de la plataforma" ($json -join " ") }
}
if ($cfg.error_config) { Falta "plataforma\.env tiene un error" $cfg.error_config; $cfg = $null }
elseif ($cfg) {
    if ($cfg.clave_ok) { Ok "Clave de Guacamole presente" } else { Falta "PLAT_GUACAMOLE_CLAVE vacía o inválida (32 caracteres hexadecimales)" "Generarla con: plataforma\.venv\Scripts\python -m app clave" }
    if ($null -ne $cfg.clave_igual_guacamole) {
        if ($cfg.clave_igual_guacamole) { Ok "La clave coincide con plataforma\guacamole\.env" }
        else { Falta "La clave NO coincide con JSON_SECRET_KEY de plataforma\guacamole\.env" "Poner la misma en los dos archivos y reiniciar Guacamole (docker compose up -d)" }
    }
    if ($cfg.rdp_password_cargada) { Ok "Usuario de Windows para las apps: $($cfg.rdp_usuario) (contraseña cargada)" }
    elseif ((Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -ErrorAction SilentlyContinue).LimitBlankPasswordUse -eq 0) {
        Aviso "Usuario de Windows para las apps: $($cfg.rdp_usuario), SIN contraseña (Windows acepta cuentas sin contraseña por la red)" "Ponerle contraseña y cargarla en PLAT_RDP_PASSWORD"
    }
    else { Falta "PLAT_RDP_PASSWORD vacía y Windows no deja entrar sin contraseña: las apps no van a abrir" "Cargar la contraseña de $($cfg.rdp_usuario) en plataforma\.env, o preparar-remoteapp.ps1 -PermitirSinContrasena" }
    Info "Apps: $(($cfg.apps | ForEach-Object { "$($_.nombre) ($(if ($_.remote_app) { $_.remote_app } else { 'escritorio completo' }))" }) -join ', ')"
    $docentes = if ($cfg.usuarios) { $cfg.usuarios.docente } else { 0 }
    $alumnos = if ($cfg.usuarios) { $cfg.usuarios.alumno } else { 0 }
    if ($docentes) { Ok "Usuarios de la plataforma: $docentes docente(s), $([int]$alumnos) alumno(s)" }
    else { Falta "No hay ningún docente en la plataforma" "plataforma\.venv\Scripts\python -m app usuario crear profe --rol docente" }
    if ($cfg.carpeta_documentos) {
        if ($cfg.carpeta_documentos_existe) { Ok "Mis archivos: recolecta $($cfg.carpeta_documentos)" }
        else { Aviso "PLAT_CARPETA_DOCUMENTOS apunta a una carpeta que no existe: $($cfg.carpeta_documentos)" "Iniciar sesión una vez con el usuario remoto (crea su perfil) o corregir la ruta" }
    } else { Info "Mis archivos: sin recolectar Documentos (PLAT_CARPETA_DOCUMENTOS vacía); solo grabaciones de telemetría" }
    if (-not $cfg.camara_url -and -not $cfg.camara_usb) { Info "Cámara: no configurada" }
}

# ------------------------------------------------------------------ Servicios
Seccion "Servicios"
foreach ($t in $tareasServicio) {
    $info = Get-ScheduledTaskInfo -InputObject $t
    if ($t.State -eq "Running") { Ok "Tarea $($t.TaskName): corriendo" }
    else { Falta "Tarea $($t.TaskName): $($t.State) (último resultado $($info.LastTaskResult))" "Start-ScheduledTask -TaskPath '\Laboratorio remoto\' -TaskName $($t.TaskName), o revisar el log" }
}
if (Responde "http://127.0.0.1:8100/login.html") { Ok "Plataforma responde en el puerto 8100" }
else {
    $log = Join-Path $Plat "logs\servicio.log"
    Falta "La plataforma no responde en el puerto 8100" $(if (Test-Path $log) { "Últimas líneas del log: $((Get-Content $log -Tail 3) -join ' | ')" } else { "Abrir INICIAR.cmd o arrancar la tarea Plataforma" })
}
try {
    $tel = Invoke-RestMethod "http://127.0.0.1:8000/api/estado" -TimeoutSec 5
    if ($tel.recibiendo_datos) { Ok "Telemetría recibiendo datos ($($tel.fuente))" }
    elseif ($tel.fuente -eq "serial") {
        $envTel = Leer-Env (Join-Path $Tel ".env")
        $puertos = [System.IO.Ports.SerialPort]::GetPortNames()
        Falta "Telemetría sin datos del Arduino (enlace: $($tel.enlace), puerto configurado: $($envTel['LAB_PUERTO_SERIE']))" "Puertos COM de esta PC: $(if ($puertos) { $puertos -join ', ' } else { 'ninguno' }). Revisar cable y LAB_PUERTO_SERIE en lab-telemetria\.env"
    } else { Aviso "Telemetría sin datos ($($tel.fuente), enlace $($tel.enlace))" }
} catch { Falta "La telemetría no responde en el puerto 8000" "Abrir INICIAR.cmd o arrancar la tarea Telemetria" }
$mant = $tareas | Where-Object TaskName -eq "Mantenimiento"
if ($modo -like "servicio*") {
    if ($mant) { Ok "Respaldo y limpieza diarios programados (última vez: $((Get-ScheduledTaskInfo -InputObject $mant).LastRunTime))" }
    else { Aviso "Sin respaldo ni limpieza automáticos" "powershell -ExecutionPolicy Bypass -File plataforma\windows\mantenimiento.ps1 -Instalar" }
}

# ------------------------------------------------------------------ Guacamole
Seccion "Guacamole (apps remotas)"
$guacInterna = if ($cfg) { $cfg.guacamole_url_interna } else { "http://localhost:8080/guacamole" }
if (Get-Command docker -ErrorAction SilentlyContinue) {
    cmd /c "docker info >nul 2>&1"
    if ($LASTEXITCODE -eq 0) {
        $cont = @(docker ps --format "{{.Names}}" 2>$null | Where-Object { $_ -match "guac" })
        if ($cont.Count -ge 2) { Ok "Docker corriendo con Guacamole ($($cont -join ', '))" }
        elseif ($guacInterna -match "localhost|127\.0\.0\.1") { Falta "Docker anda pero Guacamole no está levantado" "En plataforma\guacamole: docker compose up -d" }
    } elseif ($guacInterna -match "localhost|127\.0\.0\.1") { Falta "Docker está instalado pero apagado" "Abrir Docker Desktop (con un administrador con sesión iniciada: ver limitaciones)" }
}
$guacResponde = Responde "$($guacInterna.TrimEnd('/'))/"
if ($guacResponde) { Ok "Guacamole responde en $guacInterna" }
else { Falta "Guacamole no responde en $guacInterna" "Levantarlo (docker compose up -d) o corregir PLAT_GUACAMOLE_URL_INTERNA" }
# El token solo tiene sentido probarlo si Guacamole responde (si no, el error no dice nada nuevo).
if ($guacResponde -and $cfg.token_guacamole -eq "ok") { Ok "Login único: Guacamole acepta los tokens de la plataforma" }
elseif ($guacResponde -and $cfg.token_guacamole) { Falta "Guacamole rechaza los tokens de la plataforma" "Casi siempre es la clave distinta entre plataforma\.env y guacamole\.env. Detalle: $($cfg.token_guacamole)" }

# ------------------------------------------------------------------ Escritorio Remoto y apps
Seccion "Escritorio Remoto y apps"
$ts = Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server'
if ($ts.fDenyTSConnections -eq 0) { Ok "Escritorio Remoto habilitado" } else { Falta "Escritorio Remoto deshabilitado" "Configuración > Sistema > Escritorio remoto: Activar" }
$usuarioRdp = if ($cfg) { $cfg.rdp_usuario } else { "UTNAdmin" }
$lu = Get-LocalUser $usuarioRdp -ErrorAction SilentlyContinue
if (-not $lu) { Falta "No existe el usuario de Windows '$usuarioRdp'" "Ver INSTALACION-MINIPC.md, paso 1" }
else {
    if (-not $lu.Enabled) { Falta "El usuario '$usuarioRdp' está deshabilitado" }
    $enRdp = @(Get-LocalGroupMember -SID S-1-5-32-555 -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "\\$([regex]::Escape($usuarioRdp))$" })
    $esAdminLocal = @(Get-LocalGroupMember -SID S-1-5-32-544 -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "\\$([regex]::Escape($usuarioRdp))$" })
    # Aviso y no falla: usar la cuenta de administrador (UTNAdmin) fue una decisión tomada (ver CONTEXTO.md).
    if ($esAdminLocal) { Aviso "'$usuarioRdp' es ADMINISTRADOR: el alumno tiene control total de la PC" "Usar un usuario estándar con contraseña (ver CONTEXTO.md)" }
    elseif ($enRdp) { Ok "'$usuarioRdp' es usuario estándar y está en 'Usuarios de escritorio remoto'" }
    else { Falta "'$usuarioRdp' no está en 'Usuarios de escritorio remoto'" "Add-LocalGroupMember -SID S-1-5-32-555 -Member $usuarioRdp (como administrador)" }
    $perfil = Get-CimInstance Win32_UserProfile | Where-Object { $_.LocalPath -match "\\$([regex]::Escape($usuarioRdp))$" }
    if (-not $perfil) { Aviso "'$usuarioRdp' nunca inició sesión (no tiene perfil): las restricciones y Mis archivos lo necesitan" "Iniciar sesión una vez con ese usuario" }
}
$maxDesc = (Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services" -ErrorAction SilentlyContinue).MaxDisconnectionTime
if ($maxDesc) { Ok "Las sesiones desconectadas se cierran a los $([int]($maxDesc / 60000)) min" }
else { Aviso "Las sesiones desconectadas no se cierran solas (la siguiente conexión puede quedar en negro)" "preparar-remoteapp.ps1 -Usuario $usuarioRdp" }
$lista = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Terminal Server\TSAppAllowList\Applications"
foreach ($app in @($cfg.apps)) {
    if (-not $app -or -not $app.remote_app) { continue }
    $alias = $app.remote_app.TrimStart("|")
    $reg = Get-ItemProperty (Join-Path $lista $alias) -ErrorAction SilentlyContinue
    if (-not $reg) { Falta "La app '$($app.nombre)' ($($app.remote_app)) no está publicada como RemoteApp" "preparar-remoteapp.ps1 -Usuario $usuarioRdp -App `"$alias=C:\ruta\al\programa.exe`"" }
    elseif (-not (Test-Path $reg.Path)) { Falta "La app '$($app.nombre)' está publicada pero el programa no existe: $($reg.Path)" "Corregir la ruta con preparar-remoteapp.ps1" }
    else { Ok "App '$($app.nombre)' publicada: $($reg.Path)" }
}
$sesiones = @(query user 2>$null | Select-Object -Skip 1)
$consola = $sesiones | Where-Object { $_ -match "console" -and $_ -match "Activo|Active" }
if ($consola) { Aviso "Hay alguien con la sesión iniciada en esta PC: al abrir una app, Windows le va a pedir que se desconecte" "En la MiniPC, cerrar la sesión de la consola (Windows Pro admite una sola sesión)" }
$rdpHost = if ($cfg) { $cfg.rdp_host } else { "localhost" }
$probarHost = if ($rdpHost -eq "host.docker.internal") { "127.0.0.1" } else { $rdpHost }
if ((Test-NetConnection $probarHost -Port 3389 -WarningAction SilentlyContinue).TcpTestSucceeded) { Ok "El puerto de Escritorio Remoto (3389) responde en $probarHost" }
else { Falta "El puerto 3389 no responde en $probarHost" "Habilitar Escritorio Remoto y su regla del firewall" }

# ------------------------------------------------------------------ Seguridad
Seccion "Seguridad"
$reglaRdp = Get-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP -ErrorAction SilentlyContinue
if ($reglaRdp -and $reglaRdp.Enabled -eq "True") {
    $dirs = ($reglaRdp | Get-NetFirewallAddressFilter).RemoteAddress
    if ($dirs -contains "Any" -and $modo -like "servicio*" -and $rdpHost -ne "host.docker.internal") { Aviso "El firewall acepta Escritorio Remoto desde cualquier PC de la red" "Set-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP -RemoteAddress <IP del equipo de Guacamole>" }
    else { Ok "Regla de Escritorio Remoto: acepta desde $($dirs -join ', ')" }
}
$reglaPlat = Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "Laboratorio remoto*" -and $_.Enabled -eq "True" }
if ($reglaPlat) { Ok "Firewall: la plataforma se puede usar desde la red ($(($reglaPlat.DisplayName | Select-Object -Unique) -join ', '))" }
else { Aviso "Sin regla de firewall para la plataforma: solo se puede usar desde esta PC" "Ver INSTALACION-MINIPC.md, paso 6, o INICIAR.cmd (pregunta del firewall)" }
if ($modo -like "servicio*" -and (Get-Command CiTool -ErrorAction SilentlyContinue)) {
    $pol = CiTool -lp 2>$null | Select-String "Laboratorio remoto"
    if ($pol) { Ok "Lista blanca de ejecutables (App Control) instalada" }
    else { Aviso "Lista blanca de ejecutables sin instalar" "Antes de abrir a Internet: INSTALACION-MINIPC.md, paso 8" }
}

# ------------------------------------------------------------------ Resumen
Linea ""
$color = if ($cuenta.FALTA) { "Red" } elseif ($cuenta.AVISO) { "Yellow" } else { "Green" }
Linea "RESUMEN: $($cuenta.OK) bien · $($cuenta.AVISO) avisos · $($cuenta.FALTA) para arreglar" $color
$carpetaLogs = Join-Path $Raiz "logs"
New-Item $carpetaLogs -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
$archivo = Join-Path $carpetaLogs "diagnostico-$(Get-Date -Format 'yyyy-MM-dd_HHmm').txt"
try { $informe | Set-Content $archivo -Encoding UTF8; Linea "Informe guardado en $archivo" Gray } catch { }
exit $cuenta.FALTA
