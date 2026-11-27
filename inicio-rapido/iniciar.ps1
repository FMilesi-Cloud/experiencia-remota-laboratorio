# Pone a andar la plataforma del laboratorio remoto en ESTA PC, para probarla (con el motor simulado).
# Se ejecuta con doble clic en INICIAR.cmd (en la carpeta principal del proyecto).
#
#  1. Python 3.11+ (si no está, instala Python 3.12 solo para este usuario).
#  2. Docker (para Guacamole, que muestra las apps remotas). Si está apagado, lo arranca.
#  3. Configuración (.env), claves y usuarios de prueba.
#  4. Opcional, con permiso de administrador: firewall (para entrar desde otra PC de la red) y
#     Escritorio Remoto con un usuario de prueba (para que se puedan abrir apps).
#  5. Arranca telemetría, plataforma y Guacamole, y muestra lo que hay que saber.
#
#   -SinPreguntas   usa las respuestas por defecto (no instala Docker ni pide administrador)

param([switch] $SinPreguntas)

$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }  # acentos bien en la consola
$Raiz = Split-Path $PSScriptRoot -Parent
$Plat = Join-Path $Raiz "plataforma"
$Tel = Join-Path $Raiz "lab-telemetria"
$Guac = Join-Path $Plat "guacamole"
$Pendientes = New-Object System.Collections.Generic.List[string]
$Utf8 = New-Object System.Text.UTF8Encoding $false  # sin BOM: Python lee mal el primer renglón si hay BOM

function Paso($t) { Write-Host ""; Write-Host "== $t" -ForegroundColor Cyan }
function Ok($t) { Write-Host "   OK  $t" -ForegroundColor Green }
function Info($t) { Write-Host "       $t" }
function Pendiente($t) { Write-Host "   !!  $t" -ForegroundColor Yellow; $script:Pendientes.Add($t) }
function Fallar($t) {
    Write-Host ""; Write-Host "   ERROR: $t" -ForegroundColor Red
    Write-Host "   Si no se resuelve, mandá una captura de esta ventana." -ForegroundColor Red
    exit 1
}
function Preguntar($pregunta, $porDefecto) {
    if ($SinPreguntas) { return $porDefecto }
    $r = Read-Host "   $pregunta (s/n)"
    return $r -match '^\s*s'
}
function Clave($bytes) {
    $b = New-Object byte[] $bytes
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    return -join ($b | ForEach-Object { $_.ToString("x2") })
}
function Leer-Env($ruta) {
    $d = [ordered]@{}
    if (Test-Path $ruta) {
        foreach ($l in [IO.File]::ReadAllLines($ruta)) {
            if ($l -match '^\s*([A-Z_][A-Z0-9_]*)=(.*)$') { $d[$Matches[1]] = $Matches[2] }
        }
    }
    return $d
}
function Poner-Env($ruta, $valores) {
    # Cambia (o agrega) solo estas claves; el resto del archivo queda igual.
    $lineas = New-Object System.Collections.Generic.List[string]
    if (Test-Path $ruta) { $lineas.AddRange([IO.File]::ReadAllLines($ruta)) }
    foreach ($k in $valores.Keys) {
        $i = -1
        for ($j = 0; $j -lt $lineas.Count; $j++) { if ($lineas[$j] -match "^\s*$k=") { $i = $j } }
        if ($i -ge 0) { $lineas[$i] = "$k=$($valores[$k])" } else { $lineas.Add("$k=$($valores[$k])") }
    }
    [IO.File]::WriteAllText($ruta, ($lineas -join "`r`n") + "`r`n", $Utf8)
}
function Python-Valido($exe, $argumentos) {
    try {
        # Entrada vacía: el lanzador "py" nuevo pregunta si instalar una versión que falta y se quedaría esperando.
        $salida = $null | & $exe @argumentos -c "import sys; print(sys.version_info >= (3, 11)); print(sys.executable)" 2>$null
        if ($LASTEXITCODE -eq 0 -and $salida -and $salida[0] -eq "True") { return $salida[1] }
    } catch { }
    return $null
}
function Docker-Responde { cmd /c "docker info >nul 2>&1"; return $LASTEXITCODE -eq 0 }

Write-Host "Laboratorio remoto - puesta en marcha para pruebas" -ForegroundColor White
Write-Host "Carpeta: $Raiz"

# ---------------------------------------------------------------- 1. Python
Paso "1/6 Python"
$Python = $null
foreach ($c in @(@("py", "-3"), @("python", "-I"))) {
    $Python = Python-Valido $c[0] ($c | Select-Object -Skip 1)
    if ($Python) { break }
}
if (-not $Python) {
    $Python = Get-ChildItem "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe", "$env:ProgramFiles\Python3*\python.exe" -ErrorAction SilentlyContinue |
        ForEach-Object { Python-Valido $_.FullName @() } | Where-Object { $_ } | Select-Object -First 1
}
if (-not $Python) {
    Info "No hay Python 3.11 o superior. Instalando Python 3.12 (solo para este usuario, no pide administrador)..."
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install -e --id Python.Python.3.12 --scope user --silent --accept-package-agreements --accept-source-agreements
    } else {
        $instalador = Join-Path $env:TEMP "python-3.12.10-amd64.exe"
        Invoke-WebRequest "https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe" -OutFile $instalador -UseBasicParsing
        Start-Process $instalador -ArgumentList "/quiet", "InstallAllUsers=0", "PrependPath=1", "Include_launcher=1" -Wait
    }
    $Python = Python-Valido "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe" @()
    if (-not $Python) { Fallar "No se pudo instalar Python. Instalalo a mano desde python.org (3.12) y volvé a abrir INICIAR.cmd." }
}
Ok "Python: $Python"

# ---------------------------------------------------------------- 2. Dependencias
Paso "2/6 Dependencias de Python (la primera vez tarda unos minutos)"
foreach ($dir in $Tel, $Plat) {
    $venvPy = Join-Path $dir ".venv\Scripts\python.exe"
    if (Test-Path $venvPy) {
        & $venvPy -c "print(1)" *> $null
        if ($LASTEXITCODE -ne 0) {  # entorno copiado de otra PC: no sirve, se rehace
            Remove-Item (Join-Path $dir ".venv") -Recurse -Force
        }
    }
    if (-not (Test-Path $venvPy)) {
        & $Python -m venv (Join-Path $dir ".venv")
        if ($LASTEXITCODE -ne 0) { Fallar "No se pudo crear el entorno de Python en $dir" }
    }
    & $venvPy -m pip install -q --disable-pip-version-check -r (Join-Path $dir "requirements.txt")
    if ($LASTEXITCODE -ne 0) { Fallar "Falló la instalación de dependencias en $dir. ¿Hay conexión a Internet?" }
    Ok (Split-Path $dir -Leaf)
}
$PyPlat = Join-Path $Plat ".venv\Scripts\python.exe"
$PyTel = Join-Path $Tel ".venv\Scripts\python.exe"

# ---------------------------------------------------------------- 3. Red y configuración
Paso "3/6 Configuración"
# Preferir placas físicas (wifi / cable): las VPN (Radmin, Hamachi...) y las virtuales de Docker/WSL no sirven
# para que entre otra PC de la red.
$fisicas = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq "Up" | ForEach-Object ifIndex)
$conSalida = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq "Up" })
$red = @($conSalida | Where-Object { $fisicas -contains $_.InterfaceIndex }) + $conSalida | Select-Object -First 1
$IP = if ($red) { $red.IPv4Address[0].IPAddress } else { "127.0.0.1" }
$perfilRed = if ($red) { (Get-NetConnectionProfile -InterfaceIndex $red.InterfaceIndex -ErrorAction SilentlyContinue).NetworkCategory } else { $null }
Ok "IP de esta PC en la red: $IP ($perfilRed)"
if ($IP -eq "127.0.0.1") { Pendiente "No se detectó conexión de red: solo va a funcionar en esta PC." }
if ("$perfilRed" -eq "Public") {
    Pendiente "La red está marcada como PÚBLICA: desde otras PCs no se va a poder entrar. Cambiala a Privada en Configuración > Red e Internet > (tu conexión) > Tipo de perfil de red: Privada."
}

# Telemetría: motor simulado, solo accesible desde esta PC (se entra a través de la plataforma).
$envTel = Join-Path $Tel ".env"
if (-not (Test-Path $envTel)) { Copy-Item (Join-Path $Tel ".env.example") $envTel }
Poner-Env $envTel ([ordered]@{ LAB_HOST = "127.0.0.1"; LAB_EMBEBER_EN = "[`"'self'`"]" })

# Plataforma
$envPlat = Join-Path $Plat ".env"
$nuevo = -not (Test-Path $envPlat)
if ($nuevo) { Copy-Item (Join-Path $Plat ".env.example") $envPlat }
$actual = Leer-Env $envPlat
$valores = [ordered]@{
    PLAT_HOST = "0.0.0.0"  # para poder entrar desde otra PC de la red
    PLAT_GUACAMOLE_URL_INTERNA = "http://localhost:8080/guacamole"
    PLAT_GUACAMOLE_URL_PUBLICA = "http://${IP}:8080/guacamole"  # la IP puede cambiar: se actualiza siempre
    PLAT_TELEMETRIA_URL_INTERNA = "http://127.0.0.1:8000"
}
if (-not $actual["PLAT_GUACAMOLE_CLAVE"] -or $actual["PLAT_GUACAMOLE_CLAVE"].Length -ne 32) { $valores["PLAT_GUACAMOLE_CLAVE"] = Clave 16 }
# Usuario de Windows con el que se abren las apps: UTNAdmin (decisión del proyecto, sin contraseña) si existe en
# esta PC -la MiniPC-; si no -una PC de prueba cualquiera- el usuario de prueba lab-remoto.
$usuarioRdp = if (Get-LocalUser UTNAdmin -ErrorAction SilentlyContinue) { "UTNAdmin" } else { "lab-remoto" }
if ($nuevo) {
    # Prueba: escritorio completo (no hace falta publicar apps) y sin recolectar Documentos (en una PC común la
    # plataforma no puede leer el perfil de otro usuario). Las apps de WEG: PUBLICAR-APPS-WEG.cmd.
    $valores["PLAT_APPS"] = '[{"nombre": "Escritorio de prueba", "remote_app": ""}]'
    $valores["PLAT_RDP_USUARIO"] = $usuarioRdp
    $valores["PLAT_RDP_PASSWORD"] = ""
    $valores["PLAT_CARPETA_DOCUMENTOS"] = ""
} elseif ($usuarioRdp -eq "UTNAdmin" -and $actual["PLAT_RDP_USUARIO"] -ne "UTNAdmin") {
    # Instalación hecha antes de usar UTNAdmin: se pasa a UTNAdmin (sin contraseña).
    $valores["PLAT_RDP_USUARIO"] = "UTNAdmin"
    $valores["PLAT_RDP_PASSWORD"] = ""
    Info "Usuario de Windows para las apps: $($actual['PLAT_RDP_USUARIO']) -> UTNAdmin"
}
Poner-Env $envPlat $valores
$actual = Leer-Env $envPlat
$claveGuac = $actual["PLAT_GUACAMOLE_CLAVE"]
# Guacamole usa la MISMA clave; se escucha en la red para que otra PC vea las apps.
[IO.File]::WriteAllText((Join-Path $Guac ".env"), "JSON_SECRET_KEY=$claveGuac`r`nGUAC_ESCUCHAR=0.0.0.0`r`n", $Utf8)
Ok "Archivos .env listos (la clave de Guacamole está en plataforma\.env y plataforma\guacamole\.env)"

# Usuarios de la plataforma (se crean una sola vez; las contraseñas quedan en CREDENCIALES-PRUEBA.txt).
$credenciales = Join-Path $Raiz "CREDENCIALES-PRUEBA.txt"
$codigoExiste = "import sys; from app.config import Settings; from app.usuarios import Usuarios; print(any(n == sys.argv[1] for n, _, _ in Usuarios(Settings().base_datos).listar()))"
$codigoCrear = "import sys; from app.config import Settings; from app.usuarios import Usuarios; Usuarios(Settings().base_datos).guardar(sys.argv[1], sys.argv[2], sys.argv[3])"
Push-Location $Plat
foreach ($u in @(@("profe", "docente"), @("alumno1", "alumno"), @("alumno2", "alumno"))) {
    $existe = & $PyPlat -c $codigoExiste $u[0]
    if ($existe -ne "True") {
        $pw = Clave 6
        & $PyPlat -c $codigoCrear $u[0] $pw $u[1]
        Add-Content $credenciales "Plataforma  usuario: $($u[0])  contraseña: $pw  ($($u[1]))" -Encoding UTF8
        Ok "Usuario $($u[0]) ($($u[1])) creado"
    }
}
Pop-Location
if (-not (Test-Path $credenciales)) { Pendiente "Los usuarios ya existían de antes y sus contraseñas no se guardaron acá. Para cambiar una: plataforma\.venv\Scripts\python -m app usuario crear profe --rol docente" }

# ---------------------------------------------------------------- 4. Docker (Guacamole)
Paso "4/6 Docker (para ver las apps remotas)"
$hayDocker = $false
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Info "Docker Desktop no está instalado. Sin Docker todo funciona salvo abrir las apps remotas."
    if (Preguntar "¿Instalar Docker Desktop ahora? Pide administrador, descarga ~600 MB y después hay que reiniciar" $false) {
        try {
            Start-Process winget -ArgumentList "install", "-e", "--id", "Docker.DockerDesktop", "--accept-package-agreements", "--accept-source-agreements" -Verb RunAs -Wait
            Pendiente "Docker Desktop instalado: REINICIÁ la PC, abrí Docker Desktop una vez (aceptar los términos) y volvé a abrir INICIAR.cmd."
        } catch { Pendiente "No se pudo instalar Docker Desktop (¿se rechazó el permiso?). Instalalo desde docker.com y volvé a abrir INICIAR.cmd." }
    } else {
        Pendiente "Sin Docker: las apps remotas no se van a poder abrir. Instalar Docker Desktop (docker.com) y volver a abrir INICIAR.cmd."
    }
} else {
    if (-not (Docker-Responde)) {
        $exeDocker = Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"
        if (Test-Path $exeDocker) { Start-Process $exeDocker }
        Info "Arrancando Docker Desktop (puede tardar hasta 3 minutos)..."
        for ($i = 0; $i -lt 90 -and -not (Docker-Responde); $i++) { Start-Sleep 2 }
    }
    if (Docker-Responde) { $hayDocker = $true; Ok "Docker responde" }
    else { Pendiente "Docker no arrancó. Abrí Docker Desktop a mano (la primera vez pide aceptar términos) y volvé a abrir INICIAR.cmd." }
}

# ---------------------------------------------------------------- 5. Permisos de administrador (opcional)
Paso "5/6 Configuración de Windows (opcional, pide permiso de administrador)"
$edicion = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
$esHome = $edicion -match "Core"
$reglaFirewall = Get-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -ErrorAction SilentlyContinue
$envRdp = Leer-Env $envPlat
$rdpActivo = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server').fDenyTSConnections -eq 0
$sinContrasenaOk = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -ErrorAction SilentlyContinue).LimitBlankPasswordUse -eq 0
$rdpListo = if ($envRdp["PLAT_RDP_USUARIO"] -eq "UTNAdmin") { $rdpActivo -and ($envRdp["PLAT_RDP_PASSWORD"] -or $sinContrasenaOk) }
            else { [bool]$envRdp["PLAT_RDP_PASSWORD"] }
$hacerFirewall = -not $reglaFirewall -and (Preguntar "¿Permitir entrar desde otras PCs de la red (abre los puertos 8100 y 8080 en el firewall, solo en redes privadas)?" $false)
$hacerRdp = $false
if ($esHome) {
    Pendiente "Windows $edicion (Home) no acepta Escritorio Remoto: se puede ver todo menos abrir apps. Para apps hace falta Windows Pro o la MiniPC del laboratorio."
} elseif (-not $rdpListo -and $envRdp["PLAT_RDP_USUARIO"] -eq "UTNAdmin") {
    Info "Las apps se abren con el usuario de Windows UTNAdmin (sin contraseña): hay que habilitar Escritorio Remoto"
    Info "y que Windows acepte cuentas sin contraseña por Escritorio Remoto (vale para toda la PC). No se le cambia la contraseña."
    $hacerRdp = Preguntar "¿Habilitar Escritorio Remoto para UTNAdmin?" $false
} elseif (-not $rdpListo) {
    Info "Para abrir apps desde la plataforma hace falta Escritorio Remoto con un usuario de Windows aparte."
    Info "Se crearía el usuario estándar 'lab-remoto' (sin permisos de administrador) con una contraseña aleatoria."
    Info "OJO: Windows Pro admite una sola sesión a la vez; al abrir una app, Windows puede pedir desconectar a quien esté usando esta PC."
    $hacerRdp = Preguntar "¿Habilitar Escritorio Remoto con el usuario de prueba 'lab-remoto'?" $false
}
if ($hacerFirewall -or $hacerRdp) {
    $argumentos = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$(Join-Path $PSScriptRoot 'configurar-windows.ps1')`"",
                    "-EnvPlataforma", "`"$envPlat`"")
    if ($hacerFirewall) { $argumentos += "-Firewall" }
    if ($hacerRdp) { $argumentos += "-EscritorioRemoto", "-Usuario", $envRdp["PLAT_RDP_USUARIO"] }
    try {
        $p = Start-Process powershell -ArgumentList $argumentos -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -eq 0) { Ok "Configuración de Windows aplicada" }
        else { Pendiente "La configuración de Windows terminó con errores (código $($p.ExitCode))." }
    } catch { Pendiente "No se dio permiso de administrador: no se configuró el firewall ni Escritorio Remoto." }
}
if (-not $hacerFirewall -and -not (Get-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -ErrorAction SilentlyContinue)) {
    Pendiente "Firewall sin configurar: desde otras PCs no se va a poder entrar. Volvé a abrir INICIAR.cmd y respondé 's' a la pregunta del firewall."
}
# Sin contraseña solo funciona si Windows acepta cuentas sin contraseña por Escritorio Remoto (caso UTNAdmin).
$sinContrasenaPermitida = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -ErrorAction SilentlyContinue).LimitBlankPasswordUse -eq 0
if (-not $esHome -and -not (Leer-Env $envPlat)["PLAT_RDP_PASSWORD"] -and -not $sinContrasenaPermitida) {
    Pendiente "Escritorio Remoto sin configurar: las apps no se van a poder abrir. Volvé a abrir INICIAR.cmd y respondé 's' a esa pregunta (o completá PLAT_RDP_USUARIO y PLAT_RDP_PASSWORD en plataforma\.env)."
}
# Si en esta PC están las apps de WEG y la plataforma sigue con el escritorio de prueba, avisar cómo cambiarlo.
$hayWeg = Get-ChildItem "$env:ProgramData\Microsoft\Windows\Start Menu", "$env:PUBLIC\Desktop" -Recurse -Filter *.lnk -ErrorAction SilentlyContinue |
    Where-Object Name -match "SuperDrive|WPS"
if ($hayWeg -and (Leer-Env $envPlat)["PLAT_APPS"] -match "Escritorio de prueba") {
    Pendiente "En esta PC están las apps de WEG pero la plataforma muestra el 'Escritorio de prueba': doble clic en PUBLICAR-APPS-WEG.cmd para publicarlas y mostrarlas."
}

# ---------------------------------------------------------------- 6. Arranque
Paso "6/6 Arrancando"
# Si ya estaba corriendo de antes, se reinicia para tomar la configuración nueva.
foreach ($puerto in 8000, 8100) {
    Get-NetTCPConnection -State Listen -LocalPort $puerto -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
}
Start-Sleep 1
Start-Process $PyTel -ArgumentList "-m", "app" -WorkingDirectory $Tel -WindowStyle Minimized
Start-Process $PyPlat -ArgumentList "-m", "app" -WorkingDirectory $Plat -WindowStyle Minimized
if ($hayDocker) {
    Push-Location $Guac
    Info "Levantando Guacamole (la primera vez descarga ~500 MB)..."
    cmd /c "docker compose up -d --force-recreate 2>&1"
    Pop-Location
}
$listo = $false
for ($i = 0; $i -lt 30 -and -not $listo; $i++) {
    try { $listo = (Invoke-WebRequest "http://127.0.0.1:8100/login.html" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { Start-Sleep 1 }
}
if (-not $listo) { Fallar "La plataforma no arrancó. Mirá la ventana minimizada de Python para ver el error." }
Ok "Plataforma y telemetría corriendo (ventanas minimizadas de Python: no cerrarlas)"
if ($hayDocker) {
    $guacOk = $false
    for ($i = 0; $i -lt 60 -and -not $guacOk; $i++) {
        try { $guacOk = (Invoke-WebRequest "http://127.0.0.1:8080/guacamole/" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { Start-Sleep 2 }
    }
    if ($guacOk) { Ok "Guacamole corriendo" } else { Pendiente "Guacamole todavía no responde; puede tardar un poco más la primera vez." }
}

# ---------------------------------------------------------------- Resumen
Write-Host ""
Write-Host "==================================================================" -ForegroundColor Green
Write-Host " LISTO" -ForegroundColor Green
Write-Host "==================================================================" -ForegroundColor Green
Write-Host ""
Write-Host " Abrir en esta PC:           http://localhost:8100" -ForegroundColor White
Write-Host " Abrir desde otra PC de la red:  http://${IP}:8100" -ForegroundColor White
Write-Host ""
if (Test-Path $credenciales) {
    Write-Host " Usuarios (también guardados en CREDENCIALES-PRUEBA.txt):" -ForegroundColor White
    Get-Content $credenciales -Encoding UTF8 | Where-Object { $_ -match "^Plataforma" } | ForEach-Object { Write-Host "   $($_ -replace '^Plataforma\s+', '')" }
}
Write-Host ""
Write-Host " Cómo probar: entrar con 'profe' -> Tomar el banco -> mover el potenciómetro del tablero"
Write-Host " y mirar los datos del motor. Con otro navegador entrar como 'alumno1' para ver el turno."
Write-Host " El motor es SIMULADO: no hace falta ningún equipo conectado."
Write-Host ""
if ($Pendientes.Count) {
    Write-Host " Para revisar / hacer a mano:" -ForegroundColor Yellow
    $n = 1; foreach ($p in $Pendientes) { Write-Host "   $n. $p" -ForegroundColor Yellow; $n++ }
} else {
    Write-Host " No queda nada por configurar a mano." -ForegroundColor Green
}
Write-Host ""
Write-Host " Para apagar todo: doble clic en DETENER.cmd"
Write-Host ""
exit 0
