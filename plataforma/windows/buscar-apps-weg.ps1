# Busca dónde están instalados SuperDrive G2 y WPS (WEG) y arma el comando de preparar-remoteapp.ps1.
# Sin -Publicar solo mira, no cambia nada y no hace falta administrador.
#
#   powershell -ExecutionPolicy Bypass -File buscar-apps-weg.ps1
#   powershell -ExecutionPolicy Bypass -File buscar-apps-weg.ps1 -Patron "WEG|SuperDrive|WPS|CFW"   # otro filtro
#   powershell -ExecutionPolicy Bypass -File buscar-apps-weg.ps1 -Publicar    # (administrador) las publica y la
#       plataforma las muestra en vez del "Escritorio de prueba". Es lo que hace PUBLICAR-APPS-WEG.cmd.
#
# Busca en tres lugares: los accesos directos del menú Inicio y del Escritorio (de todos los usuarios), los
# programas instalados (Panel de control) y las carpetas de Archivos de programa cuyo nombre coincide.

param([string] $Patron = "WEG|SuperDrive|WPS", [switch] $Publicar)
$ErrorActionPreference = "SilentlyContinue"
$encontrados = New-Object System.Collections.Generic.List[object]
function Agregar($exe, $origen) {
    if ($exe -and $exe -match '\.exe$' -and (Test-Path $exe -PathType Leaf) -and -not ($encontrados.Exe -contains $exe)) {
        $encontrados.Add([pscustomobject]@{ Exe = $exe; Origen = $origen })
    }
}

# 1. Accesos directos (menú Inicio y Escritorio, de todos los usuarios)
$shell = New-Object -ComObject WScript.Shell
$carpetas = "$env:ProgramData\Microsoft\Windows\Start Menu", "$env:PUBLIC\Desktop",
            "$env:SystemDrive\Users\*\AppData\Roaming\Microsoft\Windows\Start Menu", "$env:SystemDrive\Users\*\Desktop"
# Primero se resuelven los comodines (Users\*) y después se busca en cada carpeta: con el comodín y -Recurse
# juntos, una sola carpeta sin permiso corta toda la búsqueda ("Acceso denegado") y no aparece nada.
$lnks = Get-Item $carpetas | ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter *.lnk }
foreach ($lnk in $lnks) {
    if ($lnk.FullName -match $Patron) { Agregar $shell.CreateShortcut($lnk.FullName).TargetPath "acceso directo: $($lnk.Name)" }
}

# 2. Programas instalados
$claves = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
          "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
          "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
foreach ($p in Get-ItemProperty $claves | Where-Object { "$($_.DisplayName) $($_.Publisher)" -match $Patron }) {
    Write-Host "Instalado: $($p.DisplayName) $($p.DisplayVersion) ($($p.Publisher)) en $($p.InstallLocation)"
    Agregar (($p.DisplayIcon -split ',')[0].Trim('"')) "programa instalado: $($p.DisplayName)"
    if ($p.InstallLocation) {
        Get-ChildItem $p.InstallLocation -Filter *.exe -Recurse -Depth 2 |
            Where-Object { $_.Name -notmatch 'unins|setup|update' } | ForEach-Object { Agregar $_.FullName "carpeta de $($p.DisplayName)" }
    }
}

# 3. Carpetas de Archivos de programa con nombre parecido
foreach ($base in $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
    foreach ($dir in Get-ChildItem $base -Directory | Where-Object Name -match $Patron) {
        Get-ChildItem $dir.FullName -Filter *.exe -Recurse -Depth 3 |
            Where-Object { $_.Name -notmatch 'unins|setup|update' } | ForEach-Object { Agregar $_.FullName "carpeta $($dir.Name)" }
    }
}

if (-not $encontrados.Count) {
    Write-Host "`nNo encontré nada que coincida con '$Patron'. Buscar a mano: Inicio -> la app -> clic derecho ->" -ForegroundColor Yellow
    Write-Host "Abrir ubicación de archivo (dos veces si es un acceso directo)." -ForegroundColor Yellow
    return
}
Write-Host "`nProgramas encontrados:" -ForegroundColor Cyan
$encontrados | Format-Table -AutoSize -Wrap

# Comando listo para copiar: un candidato por app (los accesos directos primero, son los que abre el usuario).
$sd = $encontrados | Where-Object { $_.Exe -match 'SuperDrive' } | Select-Object -First 1
$wps = $encontrados | Where-Object { (Split-Path $_.Exe -Leaf) -match '^WPS' -or $_.Origen -match 'WPS' } | Select-Object -First 1
$apps = @()
if ($sd) { $apps += "`"SuperDriveG2=$($sd.Exe)`"" }
if ($wps) { $apps += "`"WPS=$($wps.Exe)`"" }
if ($apps) {
    Write-Host "Comando para publicarlas (revisar que las rutas sean las correctas):" -ForegroundColor Cyan
    Write-Host "powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario UTNAdmin -PermitirSinContrasena -App $($apps -join ', ')"
}
if (-not $sd) { Write-Host "No identifiqué el .exe de SuperDrive G2: elegirlo de la lista." -ForegroundColor Yellow }
if (-not $wps) { Write-Host "No identifiqué el .exe de WPS: elegirlo de la lista." -ForegroundColor Yellow }
if (-not $Publicar) { return }

# ------------------------------------------------------------------ -Publicar
# 1) RemoteApp en Windows (preparar-remoteapp.ps1), 2) PLAT_APPS en plataforma\.env, 3) reiniciar la plataforma.
$ErrorActionPreference = "Continue"
$esAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $esAdmin) { Write-Host "`nPara publicar hace falta administrador (usar PUBLICAR-APPS-WEG.cmd)." -ForegroundColor Red; exit 1 }
if (-not $apps) { Write-Host "`nNo hay nada para publicar." -ForegroundColor Red; exit 1 }

$Plat = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$envPlat = Join-Path $Plat ".env"
if (-not (Test-Path $envPlat)) { Write-Host "`nFalta $envPlat (instalar primero con INICIAR.cmd o la guía de la MiniPC)." -ForegroundColor Red; exit 1 }
$cfg = @{}
foreach ($l in [IO.File]::ReadAllLines($envPlat)) { if ($l -match '^\s*([A-Z_]+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2].Trim() } }
$usuario = if ($cfg["PLAT_RDP_USUARIO"]) { $cfg["PLAT_RDP_USUARIO"] } else { "UTNAdmin" }
# Decisión del proyecto: en la MiniPC las apps se abren con UTNAdmin (sin contraseña). Si la instalación quedó con
# otro usuario (lab-remoto, de INICIAR.cmd), se pasa a UTNAdmin.
$cambiarUsuario = $usuario -ne "UTNAdmin" -and (Get-LocalUser UTNAdmin -ErrorAction SilentlyContinue)
if ($cambiarUsuario) { $cfg["PLAT_RDP_PASSWORD"] = "" }

Write-Host ""
if ($sd) { Write-Host "  SuperDrive G2: $($sd.Exe)" -ForegroundColor White }
if ($wps) { Write-Host "  WPS:           $($wps.Exe)" -ForegroundColor White }
if ($cambiarUsuario) {
    Write-Host "  Usuario de Windows que las abre: UTNAdmin, sin contraseña (antes: $usuario)" -ForegroundColor Yellow
    $usuario = "UTNAdmin"
} else {
    Write-Host "  Usuario de Windows que las abre: $usuario$(if (-not $cfg['PLAT_RDP_PASSWORD']) { ' (sin contraseña)' })"
}
$r = Read-Host "¿Publicar estas apps y mostrarlas en la plataforma? (s/n)"
if ($r -notmatch '^\s*s') { Write-Host "No se cambió nada."; exit 0 }

# 1) Publicar como RemoteApp. Sin contraseña cargada, Escritorio Remoto tiene que aceptar cuentas sin contraseña.
$parametros = @{ Usuario = $usuario; App = @($apps | ForEach-Object { $_.Trim('"') }) }
if (-not $cfg["PLAT_RDP_PASSWORD"]) { $parametros.PermitirSinContrasena = $true }
try { & (Join-Path $PSScriptRoot "preparar-remoteapp.ps1") @parametros }
catch { Write-Host "`nNo se pudieron publicar: $_" -ForegroundColor Red; exit 1 }

# 2) La plataforma muestra estas apps (cambia solo la línea PLAT_APPS; el .env queda sin BOM).
$lista = @()
if ($sd) { $lista += '{"nombre": "SuperDrive G2", "remote_app": "||SuperDriveG2"}' }
if ($wps) { $lista += '{"nombre": "WPS", "remote_app": "||WPS"}' }
$lineas = [System.Collections.Generic.List[string]][IO.File]::ReadAllLines($envPlat)
$i = -1
for ($j = 0; $j -lt $lineas.Count; $j++) { if ($lineas[$j] -match '^\s*PLAT_APPS=') { $i = $j } }
$nueva = "PLAT_APPS=[$($lista -join ', ')]"
if ($i -ge 0) { $lineas[$i] = $nueva } else { $lineas.Add($nueva) }
if ($cambiarUsuario) {
    for ($j = 0; $j -lt $lineas.Count; $j++) {
        if ($lineas[$j] -match '^\s*PLAT_RDP_USUARIO=') { $lineas[$j] = "PLAT_RDP_USUARIO=UTNAdmin" }
        if ($lineas[$j] -match '^\s*PLAT_RDP_PASSWORD=') { $lineas[$j] = "PLAT_RDP_PASSWORD=" }
    }
    Write-Host "plataforma\.env: PLAT_RDP_USUARIO=UTNAdmin (sin contraseña)" -ForegroundColor Green
}
[IO.File]::WriteAllText($envPlat, ($lineas -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding $false))
Write-Host "plataforma\.env: $nueva" -ForegroundColor Green

# 3) Reiniciar la plataforma para que lea el .env.
$tarea = Get-ScheduledTask -TaskPath "\Laboratorio remoto\" -TaskName Plataforma -ErrorAction SilentlyContinue
if ($tarea) {
    Stop-ScheduledTask -InputObject $tarea; Start-Sleep 2; Start-ScheduledTask -InputObject $tarea
    Write-Host "Plataforma reiniciada. Listo: al tomar el banco aparecen las apps de WEG." -ForegroundColor Green
} else {
    Get-NetTCPConnection -State Listen -LocalPort 8100 -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    Write-Host "Listo. Volvé a abrir INICIAR.cmd para que la plataforma arranque con las apps de WEG." -ForegroundColor Green
}
