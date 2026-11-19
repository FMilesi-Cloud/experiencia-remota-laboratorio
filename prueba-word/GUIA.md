# Prueba: abrir Word de mi PC desde el navegador de otra PC

Es la misma tecnología que vamos a usar para SuperDrive G2 / WPS en la MiniPC del laboratorio.
Si con Word funciona, con los programas de WEG funciona igual.

```mermaid
flowchart LR
  A["PC del profe<br/>navegador"] -- "http://IP-de-mi-PC:8080" --> G["Guacamole<br/>Docker en mi PC"]
  G -- "RDP" --> W["Word<br/>en mi PC"]
```

## Antes de empezar: qué hay que saber

- **Mi PC tiene que ser Windows 10/11 Pro.** Home no acepta conexiones de Escritorio Remoto.
  Para verlo: Win+R → `winver`.
- **Mientras el profe usa Word, yo no puedo usar mi PC.** Windows Pro admite una sola sesión a la vez.
  Si entra con otro usuario, el mío queda bloqueado (no se cierra nada, solo se bloquea).
- **Ambas PCs en la misma red** (misma wifi o red del laboratorio). Si no, ver el final.
- Desde el diálogo "Abrir" de Word se puede navegar por los archivos de la PC. Por eso la prueba se hace con
  un **usuario de Windows aparte**, sin acceso a mis archivos personales.

## Paso 1 – Usuario de prueba en mi PC

1. Configuración → Cuentas → Otros usuarios → Agregar cuenta → "No tengo los datos de inicio de sesión" →
   "Agregar un usuario sin cuenta Microsoft".
2. Nombre: `prueba-remota`, con una contraseña larga. Tipo: **usuario estándar** (no administrador).
3. Configuración → Sistema → Escritorio remoto → **Activar**. En "Usuarios de Escritorio remoto" agregar `prueba-remota`.
4. Cerrar sesión, entrar una vez con `prueba-remota` y abrir Word. Si Word pide iniciar sesión con la cuenta de
   Microsoft 365, iniciarla (una licencia de Microsoft 365 permite varios dispositivos/usuarios). Volver a mi usuario.

## Paso 2 – Publicar solo Word

1. Verificar la ruta de Word: Inicio → escribir "Word" → clic derecho → Abrir ubicación de archivo →
   clic derecho en el acceso directo → Abrir ubicación de archivo. Lo normal es
   `C:\Program Files\Microsoft Office\root\Office16\WINWORD.EXE`.
2. Si es otra ruta, editar `word-remoteapp.reg` con el Bloc de notas.
3. Doble clic en `word-remoteapp.reg` → Sí (pide permisos de administrador).

## Paso 3 – Probar Escritorio Remoto común (sin Guacamole)

Esto separa problemas: si falla acá, es de Windows o de la red, no de Guacamole.

1. En mi PC: `ipconfig` en una terminal → anotar la **Dirección IPv4** (ej. 192.168.1.35).
2. En la PC del profe: Win+R → `mstsc` → esa IP → usuario `prueba-remota`. Tiene que abrir el escritorio.
3. Si no conecta: el firewall de Windows tiene que permitir "Escritorio remoto" en redes **privadas**
   (Configuración → Red → la red actual debe estar como "Privada").

## Paso 4 – Levantar Guacamole en mi PC

1. Instalar **Docker Desktop** (docker.com) y abrirlo.
2. En esta carpeta: copiar `.env.example` como `.env` y poner una contraseña larga en `DB_PASSWORD`.
3. Abrir una terminal en esta carpeta y crear la base de datos inicial (solo la primera vez):

   ```powershell
   mkdir init
   docker run --rm guacamole/guacamole:1.5.5 /opt/guacamole/bin/initdb.sh --postgresql > init/initdb.sql
   ```

   Ojo: en PowerShell el `>` puede guardar el archivo en UTF-16 y romperlo. Si falla, usar **cmd** en vez de PowerShell
   para ese comando.
4. `docker compose up -d`
5. Abrir `http://localhost:8080/guacamole` → usuario `guacadmin`, contraseña `guacadmin`.
6. **Cambiar esa contraseña ya** (arriba a la derecha → Configuración → Preferencias).

## Paso 5 – Crear la conexión a Word

Configuración → Conexiones → Nueva conexión:

- Nombre: `Word`. Protocolo: **RDP**.
- Parámetros → Red: Nombre de host `host.docker.internal`, puerto `3389`.
- Autenticación: usuario `prueba-remota` y su contraseña. Modo de seguridad: **NLA**. Marcar **Ignorar certificado del servidor**.
- RemoteApp → Programa: `||Word`
- Límites de concurrencia: máximo de conexiones `1`.

Después: Configuración → Usuarios → Nuevo usuario `profe`, con contraseña, y tildarle solo la conexión `Word`.

Probar primero desde mi propia PC con el usuario `profe` en `http://localhost:8080/guacamole`.

## Paso 6 – La prueba desde la PC del profe

1. Firewall de mi PC: permitir el puerto 8080 solo en redes privadas. En PowerShell como administrador:

   ```powershell
   New-NetFirewallRule -DisplayName "Guacamole prueba" -Direction Inbound -Protocol TCP -LocalPort 8080 -Profile Private -Action Allow
   ```

2. En la PC del profe, en el navegador: `http://IP-de-mi-PC:8080/guacamole` → usuario `profe`.
3. Se abre Word en la pestaña. Nada instalado en su PC.

## Si algo falla

- **Se ve el escritorio entero o pantalla negra en vez de solo Word:** RemoteApp en Windows Pro no está soportado
  oficialmente y a veces falla. Para la prueba, borrar `||Word` de la conexión (abre el escritorio del usuario
  de prueba). En el laboratorio lo resolvemos restringiendo el usuario.
- **Word dice "Producto sin licencia":** iniciar sesión en Word con la cuenta de Microsoft 365 desde el usuario `prueba-remota` (paso 1.4).
- **No conecta desde la PC del profe pero sí desde la mía:** firewall o red marcada como "Pública".

## Al terminar la prueba

- `docker compose down` (apaga Guacamole).
- Configuración → Sistema → Escritorio remoto → **Desactivar** (si no lo vas a seguir usando).
- Borrar la regla del firewall: `Remove-NetFirewallRule -DisplayName "Guacamole prueba"`.

## Si la PC del profe está en otra red

No abrir puertos en el router ni exponer el 3389 a Internet. Avisame y armamos un túnel temporal
(Cloudflare Tunnel) con HTTPS, `TOTP_ENABLED=true` y que se cierre al terminar.
