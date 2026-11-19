# Parte de INICIAR.cmd que necesita permiso de administrador. La llama iniciar.ps1; no hace falta abrirla a mano.
#
#   -Firewall          abre los puertos 8100 (plataforma) y 8080 (Guacamole), solo en redes privadas o de dominio
#   -EscritorioRemoto  crea el usuario estándar "lab-remoto" con una contraseña aleatoria, habilita Escritorio
#                      Remoto y la anota en plataforma\.env (nadie tiene que escribirla nunca)
#
# Para deshacer: DETENER.cmd -> "quitar la configuración de Windows".

param(
    [Parameter(Mandatory)] [string] $EnvPlataforma,
    [switch] $Firewall,
    [switch] $EscritorioRemoto
)
$ErrorActionPreference = "Stop"
try {
    if ($Firewall) {
        Get-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName "Laboratorio remoto (prueba)" -Direction Inbound -Protocol TCP `
            -LocalPort 8080, 8100 -Profile Private, Domain -Action Allow | Out-Null
        Write-Host "Firewall: puertos 8100 y 8080 abiertos en redes privadas."
    }

    if ($EscritorioRemoto) {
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
        Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0
        Enable-NetFirewallRule -Name RemoteDesktop-UserMode-In-TCP -ErrorAction SilentlyContinue
        # Que Windows cierre las sesiones desconectadas al minuto (si no, la siguiente conexión puede quedar en negro).
        $ts = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services"
        New-Item $ts -Force | Out-Null
        Set-ItemProperty $ts MaxDisconnectionTime 60000 -Type DWord
        cmd /c "gpupdate /target:computer /force >nul 2>&1"

        # Anotar usuario y contraseña en plataforma\.env (sin BOM, cambiando solo esas dos líneas).
        $lineas = [System.Collections.Generic.List[string]][IO.File]::ReadAllLines($EnvPlataforma)
        foreach ($par in @(@("PLAT_RDP_USUARIO", "lab-remoto"), @("PLAT_RDP_PASSWORD", $pw))) {
            $i = -1
            for ($j = 0; $j -lt $lineas.Count; $j++) { if ($lineas[$j] -match "^\s*$($par[0])=") { $i = $j } }
            if ($i -ge 0) { $lineas[$i] = "$($par[0])=$($par[1])" } else { $lineas.Add("$($par[0])=$($par[1])") }
        }
        [IO.File]::WriteAllText($EnvPlataforma, ($lineas -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding $false))
        Write-Host "Escritorio Remoto habilitado con el usuario lab-remoto."
    }
    exit 0
}
catch {
    Write-Host ""
    Write-Host "ERROR: $_" -ForegroundColor Red
    Read-Host "Enter para cerrar"
    exit 1
}
