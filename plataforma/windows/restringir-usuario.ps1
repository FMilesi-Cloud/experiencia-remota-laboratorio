# Restringe un usuario de Windows:
#  - todo lo que guarde va a Documentos (Escritorio, Descargas, Imágenes... apuntan ahí) y no puede escribir en
#    la carpeta Pública. La plataforma pasa Documentos a "Mis archivos" del alumno al terminar cada turno.
#  - desde las apps publicadas (RemoteApp) no puede abrir consola, PowerShell, registro, Administrador de
#    tareas, Panel de control ni el Explorador.
#
# Correr en PowerShell COMO ADMINISTRADOR. Si el usuario tiene una sesión abierta, se la cierra
# (tiene que haber iniciado sesión al menos una vez para que exista su perfil):
#
#   powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario prueba-remota
#   powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario prueba-remota -Quitar
#
# ponytail: son políticas de usuario (las respeta el shell de Windows: diálogos Abrir/Guardar, clic derecho,
# Ejecutar). Un programa que lanza procesos por su cuenta no queda bloqueado. El cierre total es
# App Control / AppLocker con lista blanca de ejecutables (ver RESTRICCIONES.md).

param(
    [Parameter(Mandatory)] [string] $Usuario,
    [switch] $Quitar
)
$ErrorActionPreference = "Stop"

if ($Usuario -eq $env:USERNAME) {
    # Para editar su registro hay que cerrarle la sesión: sería cerrar la sesión desde la que corre esto.
    throw "No se puede restringir la cuenta con la que estás ($Usuario). Correlo desde otra cuenta de administrador."
}
$sid =(New-Object System.Security.Principal.NTAccount($Usuario)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$perfil = Get-CimInstance Win32_UserProfile | Where-Object SID -eq $sid
if (-not $perfil) { throw "El usuario $Usuario nunca inició sesión: entrá una vez con él y volvé a correr esto." }
if ($perfil.Loaded) {
    # Hay que cerrar su sesión para poder editar su registro (se pierde lo no guardado).
    foreach ($linea in (query user 2>$null)) {
        if ($linea -match "^\s*>?$([regex]::Escape($Usuario))\s+(?:\S+\s+)?(\d+)\s") {
            logoff $Matches[1]
            Write-Host "Sesión $($Matches[1]) de $Usuario cerrada."
        }
    }
    for ($i = 0; $i -lt 30 -and (Get-CimInstance Win32_UserProfile | Where-Object SID -eq $sid).Loaded; $i++) { Start-Sleep 1 }
    if ((Get-CimInstance Win32_UserProfile | Where-Object SID -eq $sid).Loaded) {
        throw "El registro de $Usuario sigue en uso. Esperá un minuto y reintentá."
    }
}

$colmena = "HKU\restringir_$Usuario"
# Por cmd: reg.exe escribe "operación completada" en stderr y PowerShell 5.1 puede tomarlo como error.
$msgReg = cmd /c "reg load $colmena `"$(Join-Path $perfil.LocalPath 'NTUSER.DAT')`" 2>&1"
if ($LASTEXITCODE) { throw "No se pudo abrir el registro de $Usuario (¿sesión abierta?). reg dice: $msgReg" }
try {
    $raiz = "Registry::$colmena\Software"
    $explorer = "$raiz\Microsoft\Windows\CurrentVersion\Policies\Explorer"
    $sistema = "$raiz\Microsoft\Windows\CurrentVersion\Policies\System"
    $cmd = "$raiz\Policies\Microsoft\Windows\System"
    # Carpetas del usuario que se redirigen a Documentos (nombre en el registro -> carpeta original).
    $carpetasUsuario = "$raiz\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
    $redirigir = [ordered]@{ "Desktop" = "Desktop"; "{374DE290-123F-4565-9164-39C4925E467B}" = "Downloads";
                             "My Pictures" = "Pictures"; "My Music" = "Music"; "My Video" = "Videos" }

    if ($Quitar) {
        foreach ($k in $explorer, $sistema, $cmd) { if (Test-Path $k) { Remove-Item $k -Recurse -Force } }
        foreach ($n in $redirigir.Keys) {
            New-ItemProperty $carpetasUsuario $n -Value "%USERPROFILE%\$($redirigir[$n])" -PropertyType ExpandString -Force | Out-Null
        }
        cmd /c "icacls `"$env:PUBLIC`" /remove:d `"$Usuario`" >nul 2>&1"
        Write-Host "Restricciones quitadas a $Usuario."
        return
    }

    # Todo lo que guarde va a Documentos: es lo que la plataforma pasa a "Mis archivos" al terminar el turno.
    New-Item $carpetasUsuario -Force | Out-Null
    foreach ($n in $redirigir.Keys) {
        New-ItemProperty $carpetasUsuario $n -Value "%USERPROFILE%\Documents" -PropertyType ExpandString -Force | Out-Null
    }
    # La carpeta Pública la comparten todos: si guardara ahí, lo vería el alumno siguiente.
    cmd /c "icacls `"$env:PUBLIC`" /deny `"${Usuario}:(OI)(CI)W`" >nul 2>&1"
    if ($LASTEXITCODE) { Write-Warning "No se pudo quitar el permiso de escritura en $env:PUBLIC" }

    foreach ($k in $explorer, "$explorer\DisallowRun", $sistema, $cmd) { New-Item $k -Force | Out-Null }

    # Programas que no puede abrir desde el shell (incluye abrirlos desde el diálogo Abrir de la app).
    $prohibidos = "cmd.exe", "powershell.exe", "powershell_ise.exe", "pwsh.exe", "wt.exe", "regedit.exe",
                  "mmc.exe", "taskmgr.exe", "control.exe", "explorer.exe", "msiexec.exe", "wscript.exe",
                  "cscript.exe", "mshta.exe", "rundll32.exe", "SystemSettings.exe"
    Set-ItemProperty $explorer DisallowRun 1 -Type DWord
    $i = 1; foreach ($p in $prohibidos) { Set-ItemProperty "$explorer\DisallowRun" "$i" $p; $i++ }

    Set-ItemProperty $explorer NoRun 1 -Type DWord            # sin Win+R / Ejecutar
    Set-ItemProperty $explorer NoControlPanel 1 -Type DWord   # sin Panel de control ni Configuración
    Set-ItemProperty $explorer NoWinKeys 1 -Type DWord        # sin atajos Win+E, Win+R, etc.
    Set-ItemProperty $sistema DisableTaskMgr 1 -Type DWord
    Set-ItemProperty $sistema DisableRegistryTools 1 -Type DWord
    Set-ItemProperty $cmd DisableCMD 1 -Type DWord            # consola y archivos .bat/.cmd
    Write-Host "Restricciones aplicadas a $Usuario. Se activan en su próximo inicio de sesión."
}
finally {
    [gc]::Collect()  # suelta los handles del registro antes de descargar la colmena
    cmd /c "reg unload $colmena >nul 2>&1"
}
