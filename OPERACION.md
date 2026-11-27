# Operación del laboratorio remoto

Qué hacer una vez instalado: revisar que todo ande, actualizar, respaldar y, si algo se rompe, restaurar.
La instalación está en [`INSTALACION-MINIPC.md`](INSTALACION-MINIPC.md).

| Para... | Hacer | Frecuencia |
|---|---|---|
| Ver si todo anda y qué falta | Doble clic en **`DIAGNOSTICO.cmd`** | Después de instalar, de actualizar o cuando algo falla |
| Mostrar SuperDrive G2 y WPS en el portal (en vez del "Escritorio de prueba") | Doble clic en **`PUBLICAR-APPS-WEG.cmd`** | Una vez, o después de reinstalar una app de WEG |
| Instalar la última versión | Doble clic en **`ACTUALIZAR.cmd`** | Cuando se publica algo nuevo en `main` |
| Respaldo y limpieza | Solo, todos los días a las 3:30 (`mantenimiento.ps1 -Instalar`) | Automático |
| Recuperar después de un problema | [Restaurar](#restaurar) | Ojalá nunca |

```mermaid
flowchart LR
  I["Instalación<br/>INSTALACION-MINIPC.md"] --> D["DIAGNOSTICO.cmd<br/>¿anda todo?"]
  D -- "algo falta" --> F["Arreglar lo que indica<br/>cada FALTA trae el cómo"]
  F --> D
  D -- "todo bien" --> U["En uso"]
  U -- "versión nueva en main" --> A["ACTUALIZAR.cmd<br/>vuelve atrás solo si falla"]
  A --> D
  U -- "todos los días 3:30" --> M["Mantenimiento<br/>respaldo + limpieza"]
  M --> U
  U -- "se rompió algo" --> R["Restaurar<br/>desde los respaldos"]
  R --> D
```

---

## Diagnóstico: `DIAGNOSTICO.cmd`

Revisa la instalación de punta a punta y marca cada punto como **OK**, **AVISO** o **FALTA**. Cada FALTA dice cómo
arreglarlo. **Solo mira: no cambia nada.** Pide administrador para poder revisar todo (en la MiniPC los `.env` son
solo para administradores). Guarda el informe en `logs\diagnostico-AAAA-MM-DD_HHMM.txt` para poder mandarlo.

| Revisa | Ejemplos de lo que detecta |
|---|---|
| Windows | Edición Home (no hay Escritorio Remoto), poco disco, red marcada como Pública |
| Proyecto | Versión instalada, archivos modificados a mano (impiden actualizar), entornos de Python rotos, `.env` faltantes, carpeta legible por usuarios comunes |
| Configuración | Clave de Guacamole vacía o **distinta** entre `plataforma\.env` y `guacamole\.env`, contraseña de Windows sin cargar, ningún docente, carpeta de Documentos inexistente |
| Servicios | Tareas detenidas, plataforma o telemetría sin responder (muestra las últimas líneas del log), **Arduino sin datos** (lista los puertos COM que ve Windows), mantenimiento sin programar |
| Guacamole | Docker apagado, contenedores caídos, y una **prueba real del login único**: pide un token a Guacamole como lo haría un alumno |
| Escritorio Remoto | Deshabilitado, usuario inexistente, **usuario remoto administrador**, sin perfil, sesiones colgadas que no se cierran, **apps no publicadas o con la ruta mal**, alguien con sesión iniciada en la consola, puerto 3389 cerrado |
| Seguridad | Escritorio Remoto abierto a toda la red, sin regla de firewall para la plataforma, lista blanca de ejecutables sin instalar |

Termina con un resumen: `RESUMEN: 21 bien · 3 avisos · 0 para arreglar`.

---

## Actualizar: `ACTUALIZAR.cmd`

Baja la última versión de la rama `main`, la instala y verifica que arranque; **si no arranca, vuelve sola a la
anterior**. No toca `.env`, la base ni los archivos de los alumnos. Detalle en el README
([Actualizar una instalación](README.md#actualizar-una-instalación)).

Después de actualizar, conviene correr `DIAGNOSTICO.cmd`.

---

## Respaldo y limpieza: `mantenimiento.ps1`

```powershell
# PowerShell como administrador, en C:\lab-remoto\plataforma\windows
powershell -ExecutionPolicy Bypass -File mantenimiento.ps1 -Instalar                  # todos los días 3:30
powershell -ExecutionPolicy Bypass -File mantenimiento.ps1 -Instalar -Destino D:\respaldos-lab   # mejor: otro disco
```

| Qué | Cómo |
|---|---|
| **Base de la plataforma** (usuarios, reservas, historial, sesiones) | Una copia por día en `<destino>\base\`, hecha con la API de SQLite (es consistente aunque la plataforma esté en uso). Se guardan 30 días y nunca menos de las 7 últimas |
| **Archivos de los alumnos** | Espejo en `<destino>\archivos\`: se agregan los nuevos y nunca se borra nada del respaldo |
| **Configuración** (`.env`) | Copia en `<destino>\config\`. Sin estos archivos no se puede reinstalar (clave de Guacamole y la configuración de la plataforma) |
| **Videos de Guacamole** | Se graba cada sesión: se borran los de más de 30 días (`-DiasVideos`) |
| **CSV de telemetría** | Se borran los de más de 90 días (`-DiasGrabaciones`); los de cada turno ya están en "Mis archivos" |
| **Logs** | Si pasan de 20 MB se rotan (`servicio.log` → `servicio.log.1`); reinicia el servicio un instante sin cortar a nadie |
| **Espacio en disco** | Avisa si quedan menos de 5 GB |

- La carpeta de respaldos queda **solo para administradores**, porque tiene copias de los `.env`.
- Por defecto va a `<carpeta del proyecto>-respaldos` (por ejemplo `C:\lab-remoto-respaldos`). **Mejor en otro
  disco** o en un pendrive que quede conectado: si el disco se rompe, se pierde todo junto.
- El registro de cada corrida queda en `<destino>\mantenimiento.log`.
- Para que deje de correr solo: `mantenimiento.ps1 -Quitar`.

---

## Restaurar

Con los servicios detenidos (`instalar-servicios.ps1 -Quitar`, o `DETENER.cmd` en una PC de prueba):

| Se perdió... | Restaurar |
|---|---|
| La base (usuarios, reservas, historial) | Copiar el `plataforma-AAAA-MM-DD_HHMM.db` más reciente de `<destino>\base\` como `plataforma\plataforma.db` |
| Archivos de los alumnos | Copiar `<destino>\archivos\` a `plataforma\archivos\` |
| La configuración | Copiar `<destino>\config\plataforma.env` a `plataforma\.env`, `guacamole.env` a `plataforma\guacamole\.env` y `lab-telemetria.env` a `lab-telemetria\.env` |
| Todo (disco nuevo, MiniPC nueva) | Instalar de cero con `INSTALACION-MINIPC.md`, pero **en el paso 3 usar los `.env` del respaldo** en vez de crearlos, y después restaurar la base y los archivos como arriba |

Después: `instalar-servicios.ps1` (o `INICIAR.cmd`) y **`DIAGNOSTICO.cmd`**.
