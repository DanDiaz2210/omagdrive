# OmaGDrive

Aplicación nativa de escritorio (**C++ + Qt Quick**) para gestionar **Google Drive** en **Omarchy** usando `rclone`, priorizando siempre no perder información y mantener todo actualizado en la nube.

---

## Características (v1)

- **Estructura ordenada `.../OmaGDrive/<nombre>`:** por defecto guarda cada cuenta dentro de `~/OmaGDrive/` (por ejemplo `~/OmaGDrive/Personal`, `~/OmaGDrive/Trabajo`), y permite elegir cualquier otro disco o carpeta anidada mediante **"Cambiar ubicación…"**, manteniendo siempre la estructura `/OmaGDrive/<nombre>`.
- **Asistente inicial guiado:** verifica dependencias (`rclone` obligatorio y `fuse3` solo para modo nube) con instalación asistida por `pacman`, detecta automáticamente tu correo de Google y permite agregar múltiples cuentas independientes cuando quieras.
- **API propia de Google Drive recomendada + guía integrada:**
  - **API propia de Google (recomendado):** usa tu propio `Client ID` y `Client Secret` de Google Cloud (gratis) para obtener velocidad y cuota dedicada sin depender del límite global de `rclone`. Incluye **guía paso a paso integrada** (con enlaces directos a Google Cloud Console y aviso clave para evitar la expiración de 7 días), reutilización automática de credenciales entre cuentas y cambio posterior en cuentas ya creadas sin perder datos.
  - **Correo y contraseña (limitado):** alternativa directa en 1 clic usando el límite global compartido de `rclone`.
- **Dos modos independientes por cuenta (con transición segura entre modos):**
  - **Copia local (`rclone bisync`):** archivos reales en disco con frecuencia configurable (`5m`, `15m`, `30m`, `60m`, `Manual` o **Personalizado** en horas y minutos de `5 min` a `24 h`) gestionada con timers de `systemd --user` (`OnUnitInactiveSec` sin solapamientos), hora exacta y tiempo relativo en vivo, simulación `--dry-run`, patrones excluidos por defecto (`.git/**`, `node_modules/**`, `*.tmp`, `**/.obsidian/workspace.json`, `**/.obsidian/workspace-mobile.json`), protección contra renombrado externo (`.omagdrive-id`) y recuperación `--resync` con doble confirmación.
  - **Disco en la nube (`rclone mount --vfs-cache-mode full`):** descarga archivos bajo demanda con aviso claro sobre rendimiento en bóvedas de Obsidian o carpetas con muchos archivos pequeños.
  - **Transición segura entre modos:**
    - *Nube → Copia local:* detecta y cierra de forma segura archivos abiertos, sube caché VFS pendiente a Google Drive, desmonta y ejecuta el `--resync` inicial.
    - *Copia local → Nube:* cierra archivos abiertos, ejecuta una sincronización final obligatoria a Google Drive (si falla, se aborta sin borrar nada) y recién ahí libera la copia local y monta la unidad virtual.
- **Tema nativo de Omarchy en vivo:** observa `~/.local/state/omarchy/current/theme/colors.toml` y adapta colores claros y oscuros automáticamente.
- **Plugin oficial de barra para Omarchy (`bar-plugin/`):**
  - Se instala y activa automáticamente en la barra al abrir **OmaGDrive** por primera vez.
  - Logo "G" estilo Omarchy, indicador giratorio en tiempo real (seguro para multi-monitor con `flock -s`), cuota de almacenamiento, hora exacta de última sincronización, selector de frecuencia (`5m`, `15m`, `30m`, `60m`, `Manual` y `Personalizado` en horas/minutos), simulación `--dry-run`, recuperación `--resync`, registro en vivo y acceso directo a la app.
- **Plugin nativo para Folio (`folio-plugin/`):** integra `~/OmaGDrive` en la barra lateral del gestor de archivos **Folio** con icono propio y acción contextual **"Sincronizar con OmaGDrive"**.

---

## Instalación rápida (en línea)

Instala o actualiza **OmaGDrive** en Arch / Omarchy con un solo comando:

```bash
curl -fsSL https://raw.githubusercontent.com/DanDiaz2210/omagdrive/main/install.sh | bash
```

El instalador verifica e instala automáticamente las dependencias de compilación faltantes (`git`, `cmake`, `make`, `gcc`, `qt6-base`, `qt6-declarative`), descarga el código en una carpeta temporal, compila en modo `Release` e instala en `~/.local`. Para actualizar en el futuro, vuelve a ejecutar el mismo comando.

Luego abre **OmaGDrive** desde el lanzador de aplicaciones de Omarchy o ejecutando `omagdrive`. Al abrirse por primera vez, registrará automáticamente el plugin en la barra superior de Omarchy.

---

## Compilar e instalar localmente

Si prefieres clonar el repositorio manualmente:

```bash
git clone https://github.com/DanDiaz2210/omagdrive.git
cd omagdrive
./install.sh
```

O compilar paso a paso con CMake (requiere `cmake`, `make`, `gcc`, `qt6-base`, `qt6-declarative`):

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
cmake --install build --prefix ~/.local
```

---

## Uso desde terminal (CLI)

```bash
omagdrive                              # Abre la aplicación gráfica
omagdrive --sync <id>                  # Ejecuta bisync seguro y actualiza el estado en vivo
omagdrive --sync <id> --dry-run        # Simula cambios sin modificar archivos
omagdrive --sync <id> --resync         # Recuperación completa de índice bisync
omagdrive --schedule <id> <min|manual> # Cambia la frecuencia automática (5-1440 min o manual)
omagdrive --uninstall                  # Sincronización final y desinstalación segura
omagdrive --help                       # Muestra todas las opciones
```

---

## Desinstalación segura

Antes de eliminar la app, realiza automáticamente una **última sincronización / subida de caché** de todas tus cuentas hacia Google Drive (si alguna falla, detiene la desinstalación para evitar pérdida de datos), desactiva el plugin de barra de Omarchy, limpia los plugins/timers y **conserva intactas** tus carpetas locales y tus remotos de `rclone`:

```bash
omagdrive --uninstall
```

También puedes usar `./uninstall.sh` desde la carpeta del proyecto (o agregar `--force` si deseas forzar la desinstalación aunque falle una sincronización).

---

## Hoja de ruta (v2)

- **Modo Híbrido en carpeta única** (elegir qué carpetas mantener en copia local offline y dejar el resto bajo demanda en la nube dentro de una misma carpeta `~/OmaGDrive/<cuenta>/`): ver [docs/ROADMAP_V2_HYBRID.md](docs/ROADMAP_V2_HYBRID.md).

---

## Licencia

MIT
