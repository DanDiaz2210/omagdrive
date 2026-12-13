# OmaGDrive

Aplicación nativa de escritorio (**C++ + Qt Quick**) para gestionar **Google Drive** en **Omarchy** usando `rclone`, priorizando siempre no perder información y mantener todo actualizado en la nube.

## Características

- **Carpeta raíz unificada (`~/OmaGDrive/`):** cada cuenta tiene su propia subcarpeta (`~/OmaGDrive/Personal`, `~/OmaGDrive/Trabajo`, etc.).
- **Instalación inicial simple:** asistente guiado para configurar tu primera cuenta (verifica `rclone`/`fuse3`, conecta vía navegador OAuth o importa un remoto existente) y botón **"+ Agregar cuenta"** para añadir más después.
- **API propia de Google Drive opcional + guía integrada:** permite iniciar sesión en 1 clic con la cuota global de `rclone` o configurar tu propio `Client ID` y `Client Secret` de Google Cloud (al conectar o más tarde sin perder archivos) siguiendo la guía paso a paso integrada en la app para obtener mejor velocidad y evitar el límite global.
- **Dos modos independientes por cuenta (con cambio seguro entre modos):**
  - **Copia local (`rclone bisync`):** archivos reales en disco con frecuencia configurable (`Manual`, `5`, `15`, `30`, `60 min`) gestionada con `systemd --user`, simulación `--dry-run`, exclusiones y recuperación segura `--resync` con doble confirmación.
  - **Disco en la nube (`rclone mount --vfs-cache-mode full`):** descarga archivos bajo demanda con aviso claro sobre rendimiento en bóvedas de Obsidian o carpetas con muchos archivos pequeños.
  - **Transición segura entre modos:**
    - *Nube → Copia local:* detecta y cierra de forma segura archivos abiertos, sube caché VFS pendiente a Google Drive, desmonta y ejecuta el `--resync` inicial.
    - *Copia local → Nube:* cierra archivos abiertos, ejecuta una sincronización final obligatoria a Google Drive (si falla, se aborta sin borrar nada) y recién ahí libera la copia local y monta la unidad virtual.
- **Tema nativo de Omarchy en vivo:** observa `~/.local/state/omarchy/current/theme/colors.toml` y adapta colores claros y oscuros automáticamente.
- **Plugin oficial de barra incluido (`bar-plugin/`):** widget de Omarchy sincronizado con tus cuentas y acceso directo a la app.

## Compilar e instalar localmente

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
cmake --install build --prefix ~/.local
```

Luego abre **OmaGDrive** desde el lanzador de aplicaciones de Omarchy o ejecutando `omagdrive`.

## Desinstalación segura

Antes de eliminar la app, realiza automáticamente una **última sincronización / subida de caché** de todas tus cuentas hacia Google Drive (si alguna falla, detiene la desinstalación para evitar pérdida de datos) y **conserva intactas** tus carpetas locales y tus remotos de `rclone`:

```bash
omagdrive --uninstall
```

También puedes usar `./uninstall.sh` desde la carpeta del proyecto (o agregar `--force` si deseas forzar la desinstalación aunque falle una sincronización).

## Licencia

MIT
