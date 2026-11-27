# Que el alumno acceda solo a las apps elegidas

Las restricciones se apilan en capas. Ninguna alcanza sola.

| Capa | Qué hace | Estado |
|---|---|---|
| 1. La plataforma arma la conexión | El alumno no elige qué abrir: el servidor manda `remote-app=||Alias` dentro del token cifrado. No puede pedir el escritorio ni cambiar los parámetros. | Hecho |
| 2. RemoteApp | Windows muestra solo la ventana de la app, sin escritorio, barra de tareas ni menú Inicio. | Probado con Word (2026-11-06) |
| 3. Usuario restringido | `restringir-usuario.ps1` bloquea consola, PowerShell, registro, Administrador de tareas, Panel de control y Explorador, incluso si se intentan abrir desde el diálogo Abrir/Guardar de la app. | Probado (2026-11-06): cmd.exe bloqueado desde Abrir de Word |
| 3b. Todo a Documentos | `restringir-usuario.ps1` redirige Escritorio, Descargas, Imágenes, Música y Videos a Documentos y quita escritura en la carpeta Pública. La plataforma pasa Documentos a "Mis archivos" del alumno al terminar el turno. | Script listo, falta probar |
| 4. Usuario estándar | Sin permisos de administrador, no puede instalar ni tocar la configuración del sistema ni ver carpetas de otros usuarios. **En la MiniPC el usuario es `UTNAdmin` (decisión del 2026-11-27): si es administrador, esta capa no aplica.** | Hecho (`prueba-remota`) |
| 5. Red | El 3389 no se expone; solo Guacamole llega a la MiniPC. | Hecho |
| 6. Lista blanca de ejecutables | `lista-blanca.ps1` (App Control): en toda la PC solo arranca Windows, Archivos de programa, la carpeta del proyecto y lo que se agregue. Cierra lo que las capas 3 y 4 no pueden: un programa que lanza otro por su cuenta. | Script listo; falta instalarlo en la MiniPC |

## Capa 2: publicar una app como RemoteApp

Cada app se registra en `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Terminal Server\TSAppAllowList\Applications\<Alias>`
con su `Path`. Ejemplo: `../../prueba-word/word-remoteapp.reg`. En la plataforma: `PLAT_APPS=[{"nombre": "Word", "remote_app": "||Word"}]`.

Para la MiniPC hay que crear un `.reg` igual para SuperDrive G2 y otro para WPS, con la ruta real de cada `.exe`
(Inicio → buscar la app → clic derecho → Abrir ubicación del archivo, dos veces).

Todo esto (publicar los `.reg`, cerrar las sesiones colgadas y hacer que Windows cierre solo las desconectadas)
lo hace `preparar-remoteapp.ps1`:

```powershell
# PowerShell como administrador
powershell -ExecutionPolicy Bypass -File preparar-remoteapp.ps1 -Usuario prueba-remota -Reg ..\..\prueba-word\word-remoteapp.reg
```

**Pantalla negra al abrir la app** (nos pasó el 2026-11-06). Tiene dos causas:
1. La app no está publicada: falta su clave en `TSAppAllowList\Applications`.
2. El usuario remoto tiene una **sesión de escritorio desconectada** de antes (verla con `query user`). RemoteApp
   se engancha a esa sesión y queda negro. Por eso las sesiones desconectadas tienen que cerrarse solas
   (`MaxDisconnectionTime`), y eso también garantiza que cada alumno arranque limpio. Ojo: escrita directo en el
   registro, Windows no la aplica hasta correr `gpupdate /target:computer /force` (el script ya lo hace).
   Probado: la sesión se cierra unos 70 s después de terminar el turno.

RemoteApp en Windows 11 Pro funciona pero Microsoft no lo soporta oficialmente. Si con lo anterior sigue
negro o se ve el escritorio entero, la alternativa es poner la app como shell del usuario
(`HKCU\Software\Microsoft\Windows NT\CurrentVersion\Winlogon\Shell`); el problema es que así solo se puede una app por usuario.

## Capa 3: restringir el usuario

```powershell
# PowerShell como administrador, con el usuario restringido con la sesión cerrada
powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario prueba-remota
# para deshacer:
powershell -ExecutionPolicy Bypass -File restringir-usuario.ps1 -Usuario prueba-remota -Quitar
```

Prueba: desde la app, Archivo → Abrir → ir a `C:\Windows\System32`, clic derecho en `cmd.exe` → Abrir. Tiene que
aparecer "Esta operación se canceló debido a restricciones".

**Límite conocido:** son políticas del shell de Windows. Un programa que lanza otros procesos por su cuenta no
queda bloqueado. Eso lo cierra la capa 6.

## Capa 6: lista blanca de ejecutables

Con **App Control for Business**, que funciona en Windows 11 Pro (AppLocker no se aplica oficialmente en Pro).
Probado en esta PC que la política se arma bien; instalarla es en la MiniPC. Pasos en `INSTALACION-MINIPC.md`
(paso 8): primero auditoría, `-Revisar` lo que se habría bloqueado, después `-Aplicar`.

- Es para **toda la PC**, también para el administrador.
- Permite: Windows y lo firmado por Microsoft, los drivers ya instalados (el del conversor USB-RS485 y el del
  Arduino), Archivos de programa, la carpeta del proyecto, el Python de sus entornos y lo que se pase con `-Permitir`.
- Las reglas por carpeta solo valen si un usuario común no puede escribir ahí (Windows lo controla al ejecutar). Por
  eso Python tiene que estar instalado para todos los usuarios, no dentro de `C:\Users`.

## Pendiente para la MiniPC

- Correr `preparar-remoteapp.ps1` con `-Usuario UTNAdmin -PermitirSinContrasena` y los `.reg` de SuperDrive G2 y WPS.
- Revisar si SuperDrive G2 / WPS necesitan guardar archivos y en qué carpeta. Darle permiso de escritura solo ahí.
