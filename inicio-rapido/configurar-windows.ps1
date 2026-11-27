# Parte de INICIAR.cmd que necesita permiso de administrador. La llama iniciar.ps1; no hace falta abrirla a mano.
#
#   -Firewall          abre los puertos 8100 (plataforma) y 8080 (Guacamole), solo en redes privadas o de dominio
#   -EscritorioRemoto  habilita Escritorio Remoto para el usuario de -Usuario:
#       lab-remoto (por defecto): lo crea como usuario estándar con una contraseña aleatoria y la anota en
#                  plataforma\.env (nadie tiene que escribirla nunca)
#       otro (UTNAdmin): un usuario que YA existe. No se crea ni se le cambia la contraseña; si en plataforma\.env no
#                  hay contraseña, Windows pasa a aceptar cuentas sin contraseña por Escritorio Remoto (toda la PC).
#
# Para deshacer: DETENER.cmd -> "quitar la configuración de Windows".

param(
    [Parameter(Mandatory)] [string] $EnvPlataforma,
    [switch] $Firewall,
    [switch] $EscritorioRemoto,
    [string] $Usuario = "lab-remoto"
)
$ErrorActionPreference = "Stop"
function Poner-Env($pares) {
    # Cambia solo esas líneas de plataforma\.env (sin BOM).
    $lineas = [System.Collections.Generic.List[string]][IO.File]::ReadAllLines($EnvPlataforma)
    foreach ($k in $pares.Keys) {
        $i = -1
        for ($j = 0; $j -lt $lineas.Count; $j++) { if ($lineas[$j] -match "^\s*$k=") { $i = $j } }
        if ($i -ge 0) { $lineas[$i] = "$k=$($pares[$k])" } else { $lineas.Add("$k=$($pares[$k])") }
    }
    [IO.File]::WriteAllText($EnvPlataforma, ($lineas -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding $false))
}
try {
    if ($EscritorioRemoto -and $Usuario -ne "lab-remoto") {
        # Usuario existente (UTNAdmin): nunca se crea ni se le toca la contraseña.
        if (-not (Get-LocalUser $Usuario -ErrorAction SilentlyContinue)) { throw "No existe el usuario de Windows '$Usuario'." }
        Add-LocalGroupMember -SID "S-1-5-32-555" -Member $Usuario -ErrorAction SilentlyContinue  # Usuarios de escritorio remoto
        $sinContrasena = -not ((Get-Content $EnvPlataforma -Encoding UTF8) -match '^\s*PLAT_RDP_PASSWORD=\S')
        if ($sinContrasena) {
            Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" LimitBlankPasswordUse 0 -Type DWord
            Write-Host "Escritorio Remoto acepta cuentas SIN contraseña en toda la PC (LimitBlankPasswordUse=0)."
        }
        Poner-Env ([ordered]@{ PLAT_RDP_USUARIO = $Usuario })
    }
    if ($Firewall) {
        Get-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -Direction Inbound -Protocol TCP `
            -LocalPort 8080, 8100 -Profile Private, Domain -Action Allow | Out-Null
        Write-Host "Firewall: puertos 8100 y 8080 abiertos en redes privadas."
    }

    if ($EscritorioRemoto -and $Usuario -eq "lab-remoto") {
        # Contraseña aleatoria que cumple la política de complejidad de Windows (mayúscula, minúscula, número, símbolo).
        $b = New-Object byte[] 12
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
        $pw = "Lab-" + (-join ($b | ForEach-Object { $_.ToString("x2") })) + "!Z9"
        $seguro = ConvertTo-SecureString $pw -AsPlainText -Force
        if (Get-LocalUser lab-remoto -ErrorAction SilentlyContinue) {
            Set-LocalUser lab-remoto -Password $seguro
        } else {
            New-LocalUser lab-remoto -Password $seguro -PasswordNeverExpires -AccountNeverExpires `
                -Description "Usuario de prueba del laboratorio remoto" | Out-Null
        }
        foreach ($sid in "S-1-5-32-545", "S-1-5-32-555") {  # Usuarios (estándar) y Usuarios de escritorio remoto
            Add-LocalGroupMember -SID $sid -Member lab-remoto -ErrorAction SilentlyContinue
        }
        Poner-Env ([ordered]@{ PLAT_RDP_USUARIO = "lab-remoto"; PLAT_RDP_PASSWORD = $pw })
    }

    if ($EscritorioRemoto) {
        # Para los dos casos: Escritorio Remoto activo y sesiones desconectadas que se cierran solas.
        Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0
        Enable-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP -ErrorAction SilentlyContinue
        # Que Windows cierre las sesiones desconectadas al minuto (si no, la siguiente conexión puede quedar en negro).
        $ts = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services"
        New-Item $ts -Force | Out-Null
        Set-ItemProperty $ts MaxDisconnectionTime 60000 -Type DWord
        cmd /c "gpupdate /target:computer /force >nul 2>&1"
        Write-Host "Escritorio Remoto habilitado con el usuario $Usuario."
    }
    exit 0
}
catch {
    Write-Host ""
    Write-Host "ERROR: $_" -ForegroundColor Red
    Read-Host "Enter para cerrar"
    exit 1
}
