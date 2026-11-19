# Apaga la plataforma, la telemetría y Guacamole. Se ejecuta con doble clic en DETENER.cmd.
# Al final ofrece deshacer la configuración de Windows que haya hecho INICIAR.cmd (firewall y Escritorio Remoto).

$ErrorActionPreference = "Continue"
$Raiz = Split-Path $PSScriptRoot -Parent

foreach ($puerto in 8000, 8100) {
    Get-NetTCPConnection -State Listen -LocalPort $puerto -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
}
Write-Host "Plataforma y telemetría detenidas."

if (Get-Command docker -ErrorAction SilentlyContinue) {
    cmd /c "docker info >nul 2>&1"
    if ($LASTEXITCODE -eq 0) {
        Push-Location (Join-Path $Raiz "plataforma\guacamole")
        cmd /c "docker compose down 2>&1"
        Pop-Location
        Write-Host "Guacamole detenido."
    }
}

$regla = Get-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -ErrorAction SilentlyContinue
$usuario = Get-LocalUser lab-remoto -ErrorAction SilentlyContinue
if ($regla -or $usuario) {
    Write-Host ""
    $r = Read-Host "¿Quitar también la configuración de Windows (regla del firewall y usuario lab-remoto)? (s/n)"
    if ($r -match '^\s*s') {
        $comando = "Get-NetFirewallRule -DisplayName 'Laboratorio remoto (prueba)' -ErrorAction SilentlyContinue | Remove-NetFirewallRule; " +
                   "if (Get-LocalUser lab-remoto -ErrorAction SilentlyContinue) { Remove-LocalUser lab-remoto }"
        try {
            Start-Process powershell -ArgumentList "-NoProfile", "-Command", $comando -Verb RunAs -Wait
            Write-Host "Configuración de Windows quitada. (Escritorio Remoto sigue habilitado: se desactiva en Configuración > Sistema > Escritorio remoto.)"
        } catch { Write-Host "No se dio permiso de administrador: no se quitó nada." }
    }
}
Write-Host ""
Write-Host "Listo."
