# OmaGDrive v2 — Arquitectura de Modo Híbrido (Carpeta Única)

Este documento describe el diseño planificado para la **versión 2** de OmaGDrive: permitir que el usuario elija qué carpetas de su Google Drive mantener siempre en **copia local (`bisync`)** y dejar el resto **en la nube bajo demanda (`mount`)**, todo visible dentro de **una única carpeta unificada** (`~/OmaGDrive/<cuenta>/`).

---

## 1. Objetivo de experiencia de usuario

Al configurar o editar una cuenta, el usuario dispondrá de tres modos:

1. **Copia local (todo):** `rclone bisync` completo.
2. **En la nube (todo bajo demanda):** `rclone mount` completo.
3. **Híbrido (elegir qué mantener local):** una única carpeta `~/OmaGDrive/<cuenta>/` donde el usuario activa o desactiva con un **switch** qué carpetas raíz quiere mantener en copia local offline (por ejemplo `Obsidian`, `Trabajo`), mientras el resto (`Fotos`, `Videos`, archivos en raíz) permanecen bajo demanda en la nube.

---

## 2. Arquitectura interna (3 capas disjuntas)

La regla clave para evitar conflictos o archivos duplicados es que la capa local y la capa nube sean **100% disjuntas** (lo que vive en `local/` se excluye explícitamente de `cloud/`).

### Capa 1 — Almacén local oculto (`bisync`)
- Ruta interna: `~/.local/share/omagdrive/store/<id>/local/`
- Motor: `rclone bisync` usando `--filters-file ~/.config/omagdrive/filters-<id>.txt`:
  ```text
  + /Obsidian/**
  + /Trabajo/**
  - *
  ```
- Beneficios: archivos reales en disco local (SSD), lectura/escritura instantánea y trabajo 100% offline.

### Capa 2 — Montaje nube oculto (`mount`)
- Ruta interna: `~/.local/share/omagdrive/store/<id>/cloud/`
- Motor: `rclone mount --vfs-cache-mode full` con el filtro **inverso** que excluye las carpetas marcadas como locales:
  ```text
  --exclude /Obsidian/** --exclude /Trabajo/**
  ```
- Beneficios: ahorra espacio local y descarga archivos bajo demanda al abrirlos, sin ver ni competir con las carpetas gestionadas por `bisync`.

### Capa 3 — Vista unificada visible (`~/OmaGDrive/<cuenta>/`)
- Motor recomendado: **`mergerfs`** (dependencia opcional solo para modo híbrido, igual que `fuse3` para modo nube).
- Monta `local/` + `cloud/` en un único punto `~/OmaGDrive/<cuenta>/` con política de rutas existentes (`epff` / `ff`):
  - Leer o escribir dentro de `Obsidian/` o `Trabajo/` → va directo a `local/` (SSD) y `bisync` sincroniza según el timer.
  - Leer o escribir dentro de `Fotos/` o crear archivos/carpetas nuevas en la raíz → va a `cloud/` y `rclone mount` sube directo a Google Drive.
  - Sin conexión a internet → las carpetas locales siguen 100% accesibles y editables, y se sincronizan al volver la red.

---

## 3. Flujo de la interfaz (Selector de carpetas)

1. `OmaGDrive` consulta las carpetas raíz del Drive del usuario con `rclone lsf <remoto> --dirs-only`.
2. Muestra el listado de carpetas con un **switch** individual (`Copia local` ON / `En la nube` OFF).
3. Opcionalmente puede mostrar el tamaño o cantidad estimada de archivos por carpeta para ayudar al usuario a decidir.

---

## 4. Transiciones seguras al cambiar un switch

### Nube → Local (activar copia local para una carpeta)
1. Pausar el timer `bisync` de la cuenta y verificar procesos abiertos en la carpeta.
2. Esperar a que la caché VFS de `cloud/` termine de subir cambios pendientes.
3. Actualizar `filters-<id>.txt` (`+ /Carpeta/**`) y los argumentos `--exclude /Carpeta/**` del servicio `cloud`.
4. Ejecutar un `rclone bisync --resync` controlado sobre `local/` para descargar la carpeta a disco real (mostrando progreso en pantalla).
5. Recargar el montaje `cloud/` y la vista unificada.

### Local → Nube (desactivar copia local para liberar espacio)
1. Verificar y cerrar de forma segura archivos abiertos en esa carpeta.
2. Ejecutar un **`rclone bisync` final obligatorio** hacia Google Drive. **Si falla, se aborta la operación y no se borra nada.**
3. Una vez confirmado el respaldo en la nube, quitar la carpeta de `filters-<id>.txt` y del `--exclude` de `cloud/`.
4. Eliminar la copia local en `store/<id>/local/<Carpeta>` para liberar espacio y recargar la vista unificada: la carpeta reaparece al instante bajo demanda.

---

## 5. Casos borde a blindar en la implementación

- **Mover archivos entre una carpeta Local y una carpeta Nube:** configurar `mergerfs` para devolver `EXDEV` entre ramas (`rename_exdev`), de modo que los exploradores de archivos y `mv` ejecuten automáticamente *copiar → borrar* sin corrupción.
- **Orden de servicios en `systemd --user`:**
  - `omagdrive-hybrid-cloud-<id>.service` (`rclone mount`) arranca primero.
  - `omagdrive-hybrid-union-<id>.service` (`mergerfs`) declara `Requires=` y `After=` sobre `cloud`, garantizando montaje y desmontaje en orden limpio con flush de caché VFS al cerrar sesión.
- **Protección de renombrado externo:** conservar el marcador `.omagdrive-id` para detectar cambios de nombre realizados fuera de la app.
- **Dependencia opcional `mergerfs`:** detectarla en el paso de dependencias del asistente (junto a `rclone` y `fuse3`) y mostrar aviso/botón de instalación solo si el usuario elige modo Híbrido.
