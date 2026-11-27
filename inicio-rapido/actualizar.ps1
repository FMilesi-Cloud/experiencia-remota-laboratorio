# Actualiza esta instalación a la última versión publicada en GitHub (rama main) sin tocar la configuración
# (.env), los usuarios (plataforma.db) ni los datos (archivos de alumnos, grabaciones, logs).
# Se ejecuta con doble clic en ACTUALIZAR.cmd.
#
#  1. Anota la versión actual (para poder volver).
#  2. Detiene la plataforma y la telemetría.
#  3. Baja el código nuevo: con git si la carpeta es un clon, si no descargando el ZIP de GitHub.
#  4. Instala las dependencias nuevas y avisa si hay opciones de configuración nuevas.
#  5. Vuelve a arrancar y verifica que responda. Si NO arranca, vuelve sola a la versión anterior.
#
# Sirve para los dos modos de instalación:
#  - MiniPC (instalar-servicios.ps1): reinicia las tareas del Programador de tareas. Pide administrador.
#  - Prueba (INICIAR.cmd): vuelve a levantar todo como INICIAR.cmd.

param([string] $Rama = "main")

$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$Raiz = Split-Path $PSScriptRoot -Parent
$Repo = "FMilesi-Cloud/experiencia-remota-laboratorio"
$Plat = Join-Path $Raiz "plataforma"
$Tel = Join-Path $Raiz "lab-telemetria"
$CarpetaTareas = "\Laboratorio remoto\"

function Paso($t) { Write-Host ""; Write-Host "== $t" -ForegroundColor Cyan }
function Ok($t) { Write-Host "   OK  $t" -ForegroundColor Green }
function Info($t) { Write-Host "       $t" }
function Aviso($t) { Write-Host "   !!  $t" -ForegroundColor Yellow }
function Fallar($t) { Write-Host ""; Write-Host "   ERROR: $t" -ForegroundColor Red; exit 1 }

# Solo los servicios: en la misma carpeta vive la tarea de Mantenimiento, que no hay que arrancar al actualizar.
$tareas = @(Get-ScheduledTask -TaskPath $CarpetaTareas -ErrorAction SilentlyContinue | Where-Object TaskName -in "Plataforma", "Telemetria")
$modo = if ($tareas.Count) { "servicio" } else { "prueba" }
$esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if ($modo -eq "servicio" -and -not $esAdmin) {
    # La instalación de la MiniPC deja la carpeta solo para administradores (los .env tienen secretos).
    Write-Host "Esta instalación corre como servicio: hace falta permiso de administrador. Pidiéndolo..."
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-NoExit", "-File",
        "`"$PSCommandPath`"", "-Rama", $Rama
    exit 0
}

$conGit = (Test-Path (Join-Path $Raiz ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)
# safe.directory: si la carpeta quedó a nombre de "Administradores" (instalar-servicios.ps1), git se niega a usarla.
function G { & git -c "safe.directory=$($Raiz -replace '\\', '/')" -C $Raiz @args }

function Detener {
    foreach ($t in $tareas) { Stop-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue }
    foreach ($puerto in 8000, 8100) {
        Get-NetTCPConnection -State Listen -LocalPort $puerto -ErrorAction SilentlyContinue |
            ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    }
    Start-Sleep 2
}

function Responde($puerto, $ruta) {
    for ($i = 0; $i -lt 45; $i++) {
        try { if ((Invoke-WebRequest "http://127.0.0.1:$puerto/$ruta" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { return $true } }
        catch { Start-Sleep 1 }
    }
    return $false
}

function Instalar-Y-Arrancar {
    # Devuelve $true si quedó andando.
    foreach ($dir in $Tel, $Plat) {
        $py = Join-Path $dir ".venv\Scripts\python.exe"
        if (-not (Test-Path $py)) { Aviso "Falta el entorno de Python en $dir (instalar primero con INICIAR.cmd o instalar-servicios.ps1)"; return $false }
        # Todo lo que imprimen los comandos va a la pantalla (Out-Host): si quedara en la salida de la función,
        # el resultado sería una lista "verdadera" aunque la verificación diera falso (pasó en la prueba).
        & $py -m pip install -q --disable-pip-version-check -r (Join-Path $dir "requirements.txt") | Out-Host
        if ($LASTEXITCODE -ne 0) { Aviso "Falló pip install en $dir"; return $false }
    }
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        cmd /c "docker info >nul 2>&1"
        if ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $Plat "guacamole\.env"))) {
            Push-Location (Join-Path $Plat "guacamole"); cmd /c "docker compose up -d 2>&1" | Out-Host; Pop-Location
        }
    }
    if ($modo -eq "servicio") {
        foreach ($t in $tareas) { Start-ScheduledTask -InputObject $t }
        return (Responde 8100 "login.html") -and (Responde 8000 "")
    }
    & (Join-Path $PSScriptRoot "iniciar.ps1") -SinPreguntas | Out-Host
    return ($LASTEXITCODE -eq 0) -and (Responde 8100 "login.html")
}

function Version-Instalada {
    if ($conGit) { return (G log -1 --format="%h · %ad · %s" --date=format:"%d/%m/%Y %H:%M") }
    $f = Join-Path $Raiz ".version-instalada"
    if (Test-Path $f) { return (Get-Content $f -Raw).Trim() } else { return "desconocida (instalada desde un ZIP)" }
}

Write-Host "Laboratorio remoto - actualización" -ForegroundColor White
Write-Host "Carpeta: $Raiz  ·  modo: $modo  ·  método: $(if ($conGit) { 'git' } else { 'ZIP de GitHub' })"
Write-Host "Versión instalada: $(Version-Instalada)"

# ---------------------------------------------------------------- 1. Versión actual y novedades
Paso "1/4 Buscando la versión nueva (rama $Rama)"
if ($conGit) {
    $antes = G rev-parse HEAD
    G fetch -q origin $Rama
    if ($LASTEXITCODE -ne 0) { Fallar "No se pudo consultar GitHub. ¿Hay Internet?" }
    $nueva = G rev-parse "origin/$Rama"
    if ($antes -eq $nueva) { Ok "Ya está en la última versión. No hay nada que actualizar."; exit 0 }
    $cambiosLocales = G status --porcelain --untracked-files=no
    if ($cambiosLocales) {
        Fallar "Hay archivos del proyecto modificados en esta PC (no se actualiza para no pisarlos):`n$($cambiosLocales -join "`n")`n   Si son cambios de prueba que se pueden perder: git checkout -- . y volver a abrir ACTUALIZAR.cmd."
    }
    Info "Cambios que se van a instalar:"
    G log --format="         %h  %ad  %s" --date=format:"%d/%m" "$antes..origin/$Rama" | Out-Host
} else {
    $info = Invoke-RestMethod "https://api.github.com/repos/$Repo/commits/$Rama" -UseBasicParsing
    $nuevaVersion = "$($info.sha.Substring(0, 7)) · $(([datetime]$info.commit.author.date).ToLocalTime().ToString('dd/MM/yyyy HH:mm')) · $(($info.commit.message -split "`n")[0])"
    if ((Version-Instalada) -eq $nuevaVersion) { Ok "Ya está en la última versión. No hay nada que actualizar."; exit 0 }
    Info "Versión nueva: $nuevaVersion"
    # Respaldo del código actual para poder volver (sin los entornos de Python, que son grandes).
    $respaldo = "$Raiz-respaldo"
    robocopy $Raiz $respaldo /MIR /XD .venv __pycache__ /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Fallar "No se pudo hacer el respaldo en $respaldo" }
    Ok "Respaldo de la versión actual en $respaldo"
}

# ---------------------------------------------------------------- 2. Detener
Paso "2/4 Deteniendo la plataforma y la telemetría"
Detener
Ok "Detenidas"

# ---------------------------------------------------------------- 3. Código nuevo
Paso "3/4 Instalando el código nuevo"
if ($conGit) {
    G merge -q --ff-only "origin/$Rama"
    if ($LASTEXITCODE -ne 0) { Instalar-Y-Arrancar | Out-Null; Fallar "No se pudo aplicar la versión nueva (git merge). Se volvió a arrancar la versión anterior." }
} else {
    $zip = Join-Path $env:TEMP "lab-remoto-$Rama.zip"
    $tmp = Join-Path $env:TEMP "lab-remoto-$Rama"
    Invoke-WebRequest "https://github.com/$Repo/archive/refs/heads/$Rama.zip" -OutFile $zip -UseBasicParsing
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    Expand-Archive $zip $tmp -Force
    $origen = Get-ChildItem $tmp -Directory | Select-Object -First 1
    # Se copia encima: lo que no viene en el ZIP (.env, plataforma.db, archivos/, grabaciones/, .venv) queda intacto.
    robocopy $origen.FullName $Raiz /E /XF .env *.db CREDENCIALES-PRUEBA.txt /XD .venv archivos grabaciones logs /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Fallar "No se pudo copiar el código nuevo." }
    Set-Content (Join-Path $Raiz ".version-instalada") $nuevaVersion -Encoding UTF8
}
Ok "Código actualizado"

# Opciones de configuración nuevas: están en .env.example pero no en el .env de esta instalación.
foreach ($par in @(@($Plat, "plataforma"), @($Tel, "lab-telemetria"))) {
    $ej = Join-Path $par[0] ".env.example"; $archEnv = Join-Path $par[0] ".env"
    if ((Test-Path $ej) -and (Test-Path $archEnv)) {
        $tiene = (Get-Content $archEnv) -replace '=.*$', '' | Where-Object { $_ -match '^[A-Z_]+$' }
        $nuevas = (Get-Content $ej) | Where-Object { $_ -match '^([A-Z_]+)=' -and $tiene -notcontains ($_ -replace '=.*$', '') }
        foreach ($n in $nuevas) { Aviso "Opción nueva en $($par[1])\.env.example (se usa el valor por defecto): $n" }
    }
}

# ---------------------------------------------------------------- 4. Arrancar y verificar
Paso "4/4 Arrancando y verificando"
if (Instalar-Y-Arrancar) {
    Write-Host ""
    Write-Host "   ACTUALIZADO. Versión instalada: $(Version-Instalada)" -ForegroundColor Green
    exit 0
}

# La versión nueva no arrancó: volver a la anterior.
Aviso "La versión nueva NO arrancó. Volviendo a la versión anterior..."
Detener
if ($conGit) {
    G reset -q --hard $antes
} else {
    robocopy $respaldo $Raiz /MIR /XD .venv __pycache__ /NFL /NDL /NJH /NJS /NP | Out-Null
}
if (Instalar-Y-Arrancar) {
    Write-Host ""
    Write-Host "   Se volvió a la versión anterior y está andando: $(Version-Instalada)" -ForegroundColor Yellow
    Write-Host "   La versión nueva tiene un problema: revisar plataforma\logs\servicio.log o la ventana de Python." -ForegroundColor Yellow
    exit 2
}
Fallar "Tampoco arrancó la versión anterior. Revisar plataforma\logs\servicio.log o abrir INICIAR.cmd."
