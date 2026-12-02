# Cambios / Changelog

## 1.2.1
- Usa la ruta /v1/inventory de la API.
- Si la API responde 401, el mensaje no distingue si falla la dirección o la clave (así nadie puede averiguar qué existe).
- Uses the /v1/inventory API route. A 401 answer no longer says whether the address or the key is wrong (so nobody can find out what exists).

## 1.2.0
- Linux, macOS y Windows envían también el sistema operativo y su versión (en Linux, la distribución y su edición).
- El inventario de Linux añade al núcleo el identificador (purl) de su paquete de origen.
- Sends the operating system and its version too (on Linux, the distribution and its release). The Linux inventory adds the source package identifier (purl) to the kernel.

## 1.1.0
- macOS (launchd) y Windows (tarea programada como SYSTEM).
- macOS (launchd) and Windows (scheduled task as SYSTEM).

## 1.0.1
- Un 403 por el límite del plan ya no se presenta como «clave no válida».
- A 403 caused by the plan limit is no longer reported as "invalid key".

## 1.0.0
- Primera versión: Linux con systemd o cron, envío diario, reintentos y protecciones contra inventarios vacíos.
- First version: Linux with systemd or cron, daily upload, retries and protection against empty inventories.
