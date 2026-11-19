﻿# Deja Windows listo para abrir apps por RemoteApp desde la plataforma:
#  1. Publica las apps en TSAppAllowList: con -App "Alias=C:\carpeta\programa.exe" (o importando .reg con -Reg).
#     En la plataforma se abren con remote_app "||Alias".
#  2. Hace que Windows CIERRE las sesiones desconectadas al minuto. Si quedan colgadas, el próximo
#     RemoteApp se engancha a ese escritorio viejo y se ve todo negro; además el siguiente alumno
#     arranca limpio.
#  3. Cierra las sesiones que el usuario remoto tenga abiertas ahora (se pierde lo no guardado).
#
# Correr como administrador:
#   powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario prueba-remota -Reg ..\..\prueba-word\word-remoteapp.reg
#   powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario lab-remoto `
#       -App "SuperDriveG2=C:\ruta\a\SuperDriveG2.exe", "WPS=C:\ruta\a\WPS.exe"

param(
    [Parameter(Mandatory)] [string] $Usuario,
    [string[]] $Reg,
    [string[]] $App,
    [int] $CerrarDesconectadasTrasMin = 1
)
$ErrorActionPreference = "Stop"

$lista = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Terminal Server\TSAppAllowList"
New-Item "$lista\Applications" -Force | Out-Null
Set-ItemProperty $lista fDisabledAllowList 0 -Type DWord  # solo las apps de la lista
foreach ($a in $App) {
    $alias, $ruta = $a -split "=", 2
    if ($alias -notmatch '^[A-Za-z0-9_-]+$') { throw "Alias inválido '$alias' (solo letras, números, - y _)" }
    if (-not (Test-Path $ruta -PathType Leaf)) { throw "No existe el programa: $ruta" }
    $k = New-Item "$lista\Applications\$alias" -Force
    Set-ItemProperty $k.PSPath Name $alias
    Set-ItemProperty $k.PSPath Path $ruta
    Set-ItemProperty $k.PSPath CommandLineSetting 0 -Type DWord  # el alumno no puede pasarle argumentos
    Write-Host "Publicado: $alias -> $ruta  (en la plataforma: remote_app `"||$alias`")"
}

foreach ($r in $Reg) {
    # Por cmd: reg.exe escribe "operación completada" en stderr y PowerShell 5.1 lo toma como error.
    cmd /c "reg import `"$(Resolve-Path $r)`" >nul 2>&1"
    if ($LASTEXITCODE) { throw "No se pudo importar $r" }
    Write-Host "Publicado: $r"
}

$ts = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services"
New-Item $ts -Force | Out-Null
Set-ItemProperty $ts MaxDisconnectionTime ($CerrarDesconectadasTrasMin * 60000) -Type DWord
# Sin esto el servicio de Escritorio Remoto no lee el valor nuevo (se probó: la sesión no se cerraba).
cmd /c "gpupdate /target:computer /force >nul 2>&1"
Write-Host "Las sesiones desconectadas se cierran a los $CerrarDesconectadasTrasMin min."

# query user: "usuario  [nombre-sesion]  ID  estado ..." (la columna nombre-sesion está vacía si está desconectada)
foreach ($linea in (query user 2>$null)) {
    if ($linea -match "^\s*>?$([regex]::Escape($Usuario))\s+(?:\S+\s+)?(\d+)\s") {
        logoff $Matches[1]
        Write-Host "Sesión $($Matches[1]) de $Usuario cerrada."
    }
}
