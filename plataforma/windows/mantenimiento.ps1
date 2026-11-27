# Respaldo y limpieza del laboratorio remoto. Pensado para correr solo, todos los días (tarea programada).
#
# Respaldo (en una carpeta aparte, solo para administradores):
#   - la base de la plataforma (usuarios, reservas, historial), una copia por día;
#   - los archivos de los alumnos ("Mis archivos"): se agregan los nuevos, nunca se borra nada;
#   - los .env (sin ellos no se puede reinstalar: tienen la clave de Guacamole y la contraseña de lab-remoto).
# Limpieza (para que el disco no se llene):
#   - videos de las sesiones de Guacamole más viejos que -DiasVideos (cada sesión se graba);
#   - CSV de telemetría más viejos que -DiasGrabaciones (los de cada turno ya están en "Mis archivos" del alumno);
#   - copias viejas de la base (más de -DiasRespaldos, guardando siempre las 7 últimas);
#   - logs: si pasan de -MBLog se rotan (hay que reiniciar el servicio un instante; la plataforma no corta a nadie).
#
# Uso (PowerShell como administrador, en plataforma\windows):
#   powershell -ExecutionPolicy Bypass -File mantenimiento.ps1                 una vez, ahora
#   powershell -ExecutionPolicy Bypass -File mantenimiento.ps1 -Instalar       todos los días a las 3:30
#   powershell -ExecutionPolicy Bypass -File mantenimiento.ps1 -Quitar         deja de correr solo
#   -Destino D:\respaldos-lab   para respaldar en otro disco (recomendado: si se rompe el disco, se pierde todo)

param(
    [string] $Destino,
    [int] $DiasRespaldos = 30,
    [int] $DiasVideos = 30,
    [int] $DiasGrabaciones = 90,
    [int] $MBLog = 20,
    [switch] $Instalar,
    [switch] $Quitar
)
$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$Raiz = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Plat = Join-Path $Raiz "plataforma"
$Tel = Join-Path $Raiz "lab-telemetria"
if (-not $Destino) { $Destino = "$Raiz-respaldos" }
$Carpeta = "\Laboratorio remoto\"
$esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if ($Quitar) {
    Unregister-ScheduledTask -TaskPath $Carpeta -TaskName Mantenimiento -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Mantenimiento automático quitado. Los respaldos hechos quedan en $Destino."
    return
}
if ($Instalar) {
    if (-not $esAdmin) { throw "Para -Instalar hace falta PowerShell como administrador." }
    $argumentos = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Destino `"$Destino`" " +
                  "-DiasRespaldos $DiasRespaldos -DiasVideos $DiasVideos -DiasGrabaciones $DiasGrabaciones -MBLog $MBLog"
    Register-ScheduledTask -TaskPath $Carpeta -TaskName Mantenimiento -Force `
        -Action (New-ScheduledTaskAction -Execute "powershell.exe" -Argument $argumentos -WorkingDirectory $Raiz) `
        -Trigger (New-ScheduledTaskTrigger -Daily -At "03:30") `
        -Principal (New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest) `
        -Settings (New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2) -AllowStartIfOnBatteries) | Out-Null
    Write-Host "Mantenimiento programado todos los días a las 3:30 (si la PC estaba apagada, corre al prenderla)."
    Write-Host "Respaldos en: $Destino. Ahora se corre una vez para probarlo:"
    Write-Host ""
}

# ------------------------------------------------------------------ registro
New-Item $Destino -ItemType Directory -Force | Out-Null
if ($esAdmin) {
    # Tiene copias de los .env (contraseñas): solo administradores y SYSTEM.
    cmd /c "icacls `"$Destino`" /inheritance:r /grant:r *S-1-5-32-544:(OI)(CI)F *S-1-5-18:(OI)(CI)F >nul 2>&1"
}
$registro = Join-Path $Destino "mantenimiento.log"
$problemas = 0
function Anotar($t, $color = "White") {
    $linea = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $t"
    Write-Host $linea -ForegroundColor $color
    Add-Content $registro $linea -Encoding UTF8
}
function Problema($t) { $script:problemas++; Anotar "PROBLEMA: $t" Red }
function Borrar-Viejos($carpeta, $dias, $filtro, $que) {
    if (-not (Test-Path $carpeta)) { return }
    $viejos = @(Get-ChildItem $carpeta -Recurse -File -Filter $filtro -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -lt (Get-Date).AddDays(-$dias))
    if (-not $viejos.Count) { return }
    $mb = [math]::Round(($viejos | Measure-Object Length -Sum).Sum / 1MB, 1)
    $viejos | Remove-Item -Force -ErrorAction SilentlyContinue
    Anotar "Borrados $($viejos.Count) $que de más de $dias días ($mb MB)"
}

Anotar "=== Mantenimiento ($Raiz)"

# ------------------------------------------------------------------ 1. base de datos
$pyPlat = Join-Path $Plat ".venv\Scripts\python.exe"
$rutas = $null
if (Test-Path $pyPlat) {
    New-Item (Join-Path $Destino "base") -ItemType Directory -Force | Out-Null
    $copia = Join-Path $Destino "base\plataforma-$(Get-Date -Format 'yyyy-MM-dd_HHmm').db"
    # Copia consistente con la API de SQLite (aunque la plataforma esté escribiendo en ese momento).
    $codigo = "import json, sqlite3, sys; from pathlib import Path; from app.config import Settings; s = Settings(); " +
              "db = Path(s.base_datos).resolve(); a = Path(s.carpeta_archivos).resolve(); " +
              "src = sqlite3.connect(db); dst = sqlite3.connect(sys.argv[1]); src.backup(dst); dst.close(); src.close(); " +
              "print(json.dumps({'db': str(db), 'archivos': str(a)}))"
    Push-Location $Plat
    $salida = & $pyPlat -c $codigo $copia 2>&1
    Pop-Location
    try { $rutas = ($salida | Select-Object -Last 1) | ConvertFrom-Json } catch { }
    if ($rutas -and (Test-Path $copia)) { Anotar "Base respaldada: $copia ($([math]::Round((Get-Item $copia).Length / 1KB)) KB)" Green }
    else { Problema "No se pudo respaldar la base: $($salida -join ' ')" }
} else { Problema "No hay entorno de Python en la plataforma ($pyPlat)" }

# ------------------------------------------------------------------ 2. archivos de los alumnos
if ($rutas -and (Test-Path $rutas.archivos)) {
    # /E /XO: copia lo nuevo o cambiado; nunca borra del respaldo aunque se borre del original.
    robocopy $rutas.archivos (Join-Path $Destino "archivos") /E /XO /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Problema "Falló la copia de los archivos de los alumnos (robocopy $LASTEXITCODE)" }
    else { Anotar "Archivos de los alumnos respaldados en $(Join-Path $Destino 'archivos')" Green }
}

# ------------------------------------------------------------------ 3. configuración
$conf = Join-Path $Destino "config"
New-Item $conf -ItemType Directory -Force | Out-Null
foreach ($par in @(@("$Plat\.env", "plataforma.env"), @("$Plat\guacamole\.env", "guacamole.env"), @("$Tel\.env", "lab-telemetria.env"))) {
    if (Test-Path $par[0]) { Copy-Item $par[0] (Join-Path $conf $par[1]) -Force }
}
Anotar "Configuración (.env) respaldada en $conf"

# ------------------------------------------------------------------ 4. limpieza
Borrar-Viejos (Join-Path $Plat "guacamole\grabaciones") $DiasVideos "*" "videos de sesiones de Guacamole"
$pyTel = Join-Path $Tel ".venv\Scripts\python.exe"
if (Test-Path $pyTel) {
    Push-Location $Tel
    $csvDir = & $pyTel -c "from pathlib import Path; from app.config import Settings; print(Path(Settings().carpeta_grabaciones).resolve())" 2>$null
    Pop-Location
    if ($csvDir) { Borrar-Viejos $csvDir $DiasGrabaciones "*.csv" "CSV de telemetría" }
}
# Copias de la base: más viejas que -DiasRespaldos, pero siempre quedan las 7 últimas.
$copias = @(Get-ChildItem (Join-Path $Destino "base") -Filter "plataforma-*.db" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
$sobran = @($copias | Select-Object -Skip 7 | Where-Object LastWriteTime -lt (Get-Date).AddDays(-$DiasRespaldos))
if ($sobran.Count) { $sobran | Remove-Item -Force; Anotar "Borradas $($sobran.Count) copias viejas de la base" }
Borrar-Viejos (Join-Path $Raiz "logs") $DiasRespaldos "diagnostico-*.txt" "informes de diagnóstico"

# Logs de los servicios: los tiene abiertos el servicio, así que para rotarlos se lo reinicia un instante.
foreach ($par in @(@($Plat, "Plataforma"), @($Tel, "Telemetria"))) {
    $log = Join-Path $par[0] "logs\servicio.log"
    if ((Test-Path $log) -and (Get-Item $log).Length -gt $MBLog * 1MB) {
        $tarea = Get-ScheduledTask -TaskPath $Carpeta -TaskName $par[1] -ErrorAction SilentlyContinue
        if ($tarea) { Stop-ScheduledTask -InputObject $tarea; Start-Sleep 3 }
        Move-Item $log "$log.1" -Force -ErrorAction SilentlyContinue
        if ($tarea) { Start-ScheduledTask -InputObject $tarea }
        if (Test-Path "$log.1") { Anotar "Log de $($par[1]) rotado (pasaba de $MBLog MB)" } else { Problema "No se pudo rotar $log (¿en uso?)" }
    }
}

# ------------------------------------------------------------------ 5. espacio
$disco = Get-PSDrive ($Raiz.Substring(0, 1))
$libreGB = [math]::Round($disco.Free / 1GB, 1)
if ($libreGB -lt 5) { Problema "Quedan solo $libreGB GB libres en $($disco.Name): (bajar -DiasVideos o liberar espacio)" }
else { Anotar "Espacio libre en $($disco.Name): $libreGB GB" }
if ($Destino.Substring(0, 1) -eq $Raiz.Substring(0, 1)) {
    Anotar "Ojo: los respaldos están en el mismo disco que la instalación; si el disco se rompe se pierden los dos (usar -Destino en otro disco)." Yellow
}

Anotar "=== Fin: $(if ($problemas) { "$problemas problema(s)" } else { 'todo bien' })" $(if ($problemas) { "Red" } else { "Green" })
exit $problemas
