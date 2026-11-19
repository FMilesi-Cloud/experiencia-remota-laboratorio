# Instala la plataforma y la telemetría para que arranquen solas con Windows (sin nadie logueado),
# usando el Programador de tareas. Correr COMO ADMINISTRADOR, desde la carpeta del proyecto ya copiada
# en la MiniPC (recomendado: C:\lab-remoto, sin espacios) y con los .env completos.
#
#   powershell -ExecutionPolicy Bypass -File instalar-servicios.ps1
#   powershell -ExecutionPolicy Bypass -File instalar-servicios.ps1 -Quitar
#   -SinProtegerCarpeta   solo para probar en una PC de desarrollo (ver más abajo por qué no en la MiniPC)
#   -Python "C:\Program Files\Python312\python.exe"   si "py" no está en el PATH
#
# ponytail: las tareas corren como SYSTEM (puede leer el puerto COM y cualquier instalación de Python).
# Antes de abrir a Internet, evaluar una cuenta de servicio con menos permisos.

param(
    [switch] $Quitar,
    [switch] $SinProtegerCarpeta,
    [string] $Python = "py"
)
$ErrorActionPreference = "Stop"

$raiz = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$servicios = @(
    @{ Nombre = "Plataforma"; Dir = Join-Path $raiz "plataforma"; Puerto = 8100; Prueba = "login.html" },
    @{ Nombre = "Telemetria"; Dir = Join-Path $raiz "lab-telemetria"; Puerto = 8000; Prueba = "" }
)
$carpetaTareas = "\Laboratorio remoto\"

if ($Quitar) {
    foreach ($sv in $servicios) {
        $t = Get-ScheduledTask -TaskPath $carpetaTareas -TaskName $sv.Nombre -ErrorAction SilentlyContinue
        if ($t) {
            Stop-ScheduledTask -InputObject $t
            Unregister-ScheduledTask -InputObject $t -Confirm:$false
            Write-Host "Quitado: $($sv.Nombre)"
        }
    }
    return
}

if (-not $SinProtegerCarpeta) {
    # Los .env tienen la contraseña de Windows del usuario remoto y la clave de Guacamole. Si el alumno
    # pudiera leerlos (p. ej. desde el diálogo Abrir de WPS), podría fabricarse accesos. Solo
    # Administradores y SYSTEM pueden leer la carpeta.
    cmd /c "icacls `"$raiz`" /inheritance:r /grant:r *S-1-5-32-544:(OI)(CI)F *S-1-5-18:(OI)(CI)F >nul 2>&1"
    if ($LASTEXITCODE) { throw "No se pudieron cambiar los permisos de $raiz" }
    Write-Host "Carpeta protegida: solo Administradores y SYSTEM."
}

foreach ($sv in $servicios) {
    $dir = $sv.Dir
    if (-not (Test-Path (Join-Path $dir ".env"))) {
        throw "Falta $dir\.env: copiá .env.example como .env y completalo (ver INSTALACION-MINIPC.md)."
    }
    $py = Join-Path $dir ".venv\Scripts\python.exe"
    if (-not (Test-Path $py)) {
        Write-Host "Creando entorno de Python en $dir ..."
        & $Python -m venv (Join-Path $dir ".venv")
        if ($LASTEXITCODE) { throw "No se pudo crear el entorno con '$Python'. ¿Está instalado Python 3.11+?" }
    }
    Write-Host "Instalando dependencias de $($sv.Nombre) ..."
    & $py -m pip install --disable-pip-version-check -q -r (Join-Path $dir "requirements.txt")
    if ($LASTEXITCODE) { throw "Falló pip install en $dir (¿hay Internet?)" }

    New-Item (Join-Path $dir "logs") -ItemType Directory -Force | Out-Null
    $log = Join-Path $dir "logs\servicio.log"
    # cmd /c para guardar la salida en un log (el Programador de tareas no la guarda).
    $accion = New-ScheduledTaskAction -Execute "cmd.exe" -WorkingDirectory $dir `
        -Argument "/c `"`"$py`" -m app >> `"$log`" 2>&1`""
    $cuando = New-ScheduledTaskTrigger -AtStartup
    $quien = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
    $config = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable `
        -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskPath $carpetaTareas -TaskName $sv.Nombre -Action $accion -Trigger $cuando `
        -Principal $quien -Settings $config -Force | Out-Null
    Start-ScheduledTask -TaskPath $carpetaTareas -TaskName $sv.Nombre
    Write-Host "Tarea '$($sv.Nombre)' instalada y arrancada. Log: $log"
}

# Verificación: cada servicio tiene que responder en esta PC.
foreach ($sv in $servicios) {
    $url = "http://127.0.0.1:$($sv.Puerto)/$($sv.Prueba)"
    $ok = $false
    for ($i = 0; $i -lt 30 -and -not $ok; $i++) {
        try { $ok = (Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { Start-Sleep 1 }
    }
    if ($ok) { Write-Host "OK  $($sv.Nombre) responde en $url" }
    else { Write-Warning "$($sv.Nombre) no responde en $url. Revisá $($sv.Dir)\logs\servicio.log" }
}
