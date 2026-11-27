# Busca dónde están instalados SuperDrive G2 y WPS (WEG) y arma el comando de preparar-remoteapp.ps1.
# Solo mira, no cambia nada. No hace falta administrador.
#
#   powershell -ExecutionPolicy Bypass -File buscar-apps-weg.ps1
#   powershell -ExecutionPolicy Bypass -File buscar-apps-weg.ps1 -Patron "WEG|SuperDrive|WPS|CFW"   # otro filtro
#
# Busca en tres lugares: los accesos directos del menú Inicio y del Escritorio (de todos los usuarios), los
# programas instalados (Panel de control) y las carpetas de Archivos de programa cuyo nombre coincide.

param([string] $Patron = "WEG|SuperDrive|WPS")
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
foreach ($lnk in Get-ChildItem $carpetas -Recurse -Filter *.lnk) {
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
