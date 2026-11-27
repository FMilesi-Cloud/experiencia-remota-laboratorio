# Lista blanca de ejecutables con App Control for Business (WDAC). Funciona en Windows 11 Pro.
# Es la capa que cierra lo que restringir-usuario.ps1 no puede: si SuperDrive G2 o WPS lanzan otro programa
# por su cuenta, Windows no lo deja arrancar salvo que esté en la lista.
#
# Qué se permite: Windows y lo firmado por Microsoft (política de ejemplo DefaultWindows), los drivers ya
# instalados (incluido el del conversor USB-RS485 y el del Arduino), todo lo que está en Archivos de programa,
# la carpeta del proyecto (C:\lab-remoto: Python de la plataforma y la telemetría), el Python con el que se
# crearon sus entornos y las carpetas que se agreguen con -Permitir.
#
# OJO: la política es para TODA la PC, incluido el administrador (no solo para el usuario remoto).
# Por eso primero va en modo AUDITORÍA (no bloquea nada, solo registra) y recién después se aplica.
#
# Correr en PowerShell COMO ADMINISTRADOR, en la MiniPC:
#   1. powershell -ExecutionPolicy Bypass -File lista-blanca.ps1                 # auditoría
#   2. Usar todo normalmente un rato: SuperDrive G2, WPS, la plataforma, Docker, una práctica entera.
#   3. powershell -ExecutionPolicy Bypass -File lista-blanca.ps1 -Revisar        # qué se habría bloqueado
#      Si aparece algo legítimo, volver al paso 1 con -Permitir "C:\carpeta\de\eso".
#   4. powershell -ExecutionPolicy Bypass -File lista-blanca.ps1 -Aplicar        # bloquea de verdad
#   Para sacarla:  ... -File lista-blanca.ps1 -Quitar   (si algo sigue bloqueado, reiniciar)
#
# Las reglas por carpeta solo valen si la carpeta NO la puede modificar un usuario común (Windows lo controla
# al ejecutar). C:\lab-remoto lo protege instalar-servicios.ps1; Archivos de programa ya viene así.

param(
    [switch] $Aplicar,
    [string[]] $Permitir = @(),
    [switch] $Revisar,
    [switch] $Quitar
)
$ErrorActionPreference = "Stop"
$Nombre = "Laboratorio remoto"
$Raiz = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent  # carpeta del proyecto

function Get-PoliticaLab {
    $json = CiTool.exe --list-policies --json
    if ($LASTEXITCODE) { throw "CiTool falló ($LASTEXITCODE). ¿Está corriendo como administrador?" }
    ($json | ConvertFrom-Json).Policies | Where-Object FriendlyName -eq $Nombre
}

if ($Revisar) {
    # 3076 = se habría bloqueado (auditoría), 3077 = se bloqueó.
    $eventos = Get-WinEvent -LogName "Microsoft-Windows-CodeIntegrity/Operational" -MaxEvents 5000 -ErrorAction SilentlyContinue |
        Where-Object { $_.Id -in 3076, 3077 }
    if (-not $eventos) { Write-Host "Nada bloqueado ni auditado. Si ya usaste todo, se puede aplicar."; return }
    $eventos | Group-Object { $_.Properties[1].Value } | Sort-Object Count -Descending |
        Select-Object Count, @{ n = "Archivo"; e = { $_.Name } }, @{ n = "Última vez"; e = { $_.Group[0].TimeCreated } } |
        Format-Table -AutoSize -Wrap
    return
}

if ($Quitar) {
    foreach ($p in Get-PoliticaLab) {
        CiTool.exe --remove-policy "{$($p.PolicyID.Trim('{}'))}" | Out-Null
        if ($LASTEXITCODE) { throw "No se pudo quitar la política ($LASTEXITCODE)." }
        Write-Host "Política '$Nombre' quitada. Si algo sigue bloqueado, reiniciar la PC."
    }
    return
}

$tmp = Join-Path $env:TEMP "lab-app-control"
New-Item -ItemType Directory -Force $tmp | Out-Null

# Python de base de los entornos (.venv): el python.exe de .venv lo necesita para arrancar.
$pythons = foreach ($cfg in Get-ChildItem $Raiz -Filter pyvenv.cfg -Recurse -Depth 2 -ErrorAction SilentlyContinue) {
    (Select-String -Path $cfg.FullName -Pattern '^\s*home\s*=\s*(.+)$').Matches.Groups[1].Value.Trim()
}
$carpetas = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $Raiz) + $pythons + $Permitir |
    Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique
$reglas = @()
foreach ($c in $carpetas) {
    if (-not (Test-Path $c -PathType Container)) { throw "No existe la carpeta: $c" }
    if ($c -like "$env:SystemDrive\Users\*") {
        Write-Warning "$c está dentro de Users: un usuario común puede escribir ahí y Windows ignora la regla. Instalar eso para todos los usuarios (Archivos de programa)."
    }
    Write-Host "Permitido: $c"
    $reglas += New-CIPolicyRule -FilePathRule "$c\*"  # += aplana: New-CIPolicy no acepta arreglos de arreglos
}

Copy-Item "$env:windir\schemas\CodeIntegrity\ExamplePolicies\DefaultWindows_Audit.xml" "$tmp\windows.xml" -Force
Write-Host "Revisando los drivers instalados (puede tardar un minuto)..."
New-CIPolicy -FilePath "$tmp\drivers.xml" -ScanPath "$env:windir\System32\drivers" -Level Publisher -Fallback Hash 3>$null
New-CIPolicy -FilePath "$tmp\carpetas.xml" -UserPEs -Rules $reglas
$xml = "$tmp\laboratorio.xml"
Merge-CIPolicy -PolicyPaths "$tmp\windows.xml", "$tmp\drivers.xml", "$tmp\carpetas.xml" -OutputFilePath $xml | Out-Null
if ($Aplicar) { Set-RuleOption -FilePath $xml -Option 3 -Delete }  # 3 = modo auditoría

# Si ya estaba instalada se reemplaza (mismo ID, versión más nueva); si no, ID nuevo.
$previa = Get-PoliticaLab | Select-Object -First 1
if ($previa) {
    $id = "{$($previa.PolicyID.Trim('{}'))}"
    $x = [xml](Get-Content $xml)
    $x.SiPolicy.PolicyID = $id
    $x.SiPolicy.BasePolicyID = $id
    $x.Save($xml)
} else {
    Set-CIPolicyIdInfo -FilePath $xml -ResetPolicyID | Out-Null
}
Set-CIPolicyIdInfo -FilePath $xml -PolicyName $Nombre | Out-Null
$ahora = Get-Date
Set-CIPolicyVersion -FilePath $xml -Version "1.$($ahora.ToString('yy')).$($ahora.ToString('MMdd')).$($ahora.ToString('HHmm'))"
$id = ([xml](Get-Content $xml)).SiPolicy.PolicyID

$cip = "$tmp\$id.cip"
ConvertFrom-CIPolicy -XmlFilePath $xml -BinaryFilePath $cip | Out-Null
CiTool.exe --update-policy $cip | Out-Null
if ($LASTEXITCODE) { throw "CiTool no pudo instalar la política ($LASTEXITCODE)." }

if ($Aplicar) {
    Write-Host "Lista blanca APLICADA: lo que no esté permitido no arranca. Probar que SuperDrive G2 y WPS sigan andando."
} else {
    Write-Host "Lista blanca en AUDITORÍA: no bloquea nada, solo registra. Usá todo normalmente y después: -Revisar"
}
Write-Host "Política: $xml"
