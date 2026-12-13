#!/usr/bin/env bash
set -euo pipefail

# Instalador en línea y local para OmaGDrive
# Uso en línea:
#   curl -fsSL https://raw.githubusercontent.com/DanDiaz2210/omagdrive/main/install.sh | bash
# Uso con opciones:
#   curl -fsSL https://raw.githubusercontent.com/DanDiaz2210/omagdrive/main/install.sh | bash -s -- --prefix ~/.local --yes

REPO_URL="${OMAGDRIVE_REPO:-https://github.com/DanDiaz2210/omagdrive.git}"
REF="${OMAGDRIVE_REF:-}"
PREFIX="${OMAGDRIVE_PREFIX:-$HOME/.local}"
ASSUME_YES=0
FORCE_REMOTE=0

usage() {
  cat <<'EOF'
Uso: install.sh [opciones]

Instala o actualiza OmaGDrive compilándolo desde el código fuente.
Si se ejecuta desde una copia local del repositorio (sin --ref ni --remote),
usa los archivos locales; de lo contrario, clona el repositorio desde GitHub.

Opciones:
  --prefix <ruta>   Prefijo de instalación (por defecto: ~/.local)
  --ref <rama|tag>  Rama o tag de Git a clonar desde GitHub (por defecto: main)
  --remote          Forzar descarga desde GitHub incluso dentro de un repo local
  -y, --yes         Instalar dependencias faltantes sin pedir confirmación
  -h, --help        Muestra esta ayuda
EOF
}

while (( $# > 0 )); do
  case "$1" in
    --prefix)
      [[ $# -ge 2 ]] || { echo "Error: --prefix requiere una ruta." >&2; exit 1; }
      PREFIX="$2"
      shift 2
      ;;
    --ref)
      [[ $# -ge 2 ]] || { echo "Error: --ref requiere una rama o tag." >&2; exit 1; }
      REF="$2"
      FORCE_REMOTE=1
      shift 2
      ;;
    --remote)
      FORCE_REMOTE=1
      shift
      ;;
    -y|--yes)
      ASSUME_YES=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: opción desconocida: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

echo "=== Instalador de OmaGDrive ==="

# Detectar si se ejecuta desde un checkout local del repositorio
SRC_DIR=""
SCRIPT_SOURCE="${BASH_SOURCE[0]:-}"
if (( ! FORCE_REMOTE )) && [[ -n "$SCRIPT_SOURCE" && -f "$SCRIPT_SOURCE" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_SOURCE")" && pwd)"
  if [[ -f "$SCRIPT_DIR/CMakeLists.txt" && -f "$SCRIPT_DIR/src/main.cpp" ]]; then
    SRC_DIR="$SCRIPT_DIR"
  fi
fi

NEED_CLONE=0
if [[ -z "$SRC_DIR" ]]; then
  NEED_CLONE=1
fi

# Verificar e instalar dependencias de compilación en Arch / Omarchy
check_and_install_deps() {
  local required_pkgs=(cmake make gcc qt6-base qt6-declarative)
  if (( NEED_CLONE )); then
    required_pkgs=(git "${required_pkgs[@]}")
  fi

  if command -v pacman >/dev/null 2>&1; then
    local missing=()
    local pkg
    for pkg in "${required_pkgs[@]}"; do
      if ! pacman -Q "$pkg" >/dev/null 2>&1; then
        missing+=("$pkg")
      fi
    done

    if (( ${#missing[@]} > 0 )); then
      echo "→ Faltan dependencias de compilación: ${missing[*]}"
      local pacman_args=(pacman -S --needed)
      if (( ASSUME_YES )); then
        pacman_args+=(--noconfirm)
      fi

      if [[ -r /dev/tty ]]; then
        sudo "${pacman_args[@]}" "${missing[@]}" </dev/tty
      else
        sudo "${pacman_args[@]}" "${missing[@]}"
      fi
    else
      echo "✓ Dependencias de compilación verificadas."
    fi
  else
    local missing_cmds=()
    local cmd
    for cmd in cmake make g++; do
      command -v "$cmd" >/dev/null 2>&1 || missing_cmds+=("$cmd")
    done
    if (( NEED_CLONE )) && ! command -v git >/dev/null 2>&1; then
      missing_cmds=(git "${missing_cmds[@]}")
    fi
    if (( ${#missing_cmds[@]} > 0 )); then
      echo "Error: faltan herramientas requeridas: ${missing_cmds[*]}" >&2
      echo "Instala git, cmake, make, g++ y Qt 6 (qt6-base, qt6-declarative) antes de continuar." >&2
      exit 1
    fi
  fi
}

check_and_install_deps

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/omagdrive-install.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

if (( NEED_CLONE )); then
  local_ref="${REF:-main}"
  echo "→ Descargando OmaGDrive (${local_ref}) desde ${REPO_URL}..."
  git clone --depth 1 --branch "$local_ref" -- "$REPO_URL" "$WORK_DIR/src"
  SRC_DIR="$WORK_DIR/src"
else
  echo "→ Usando copia local en: ${SRC_DIR}"
fi

BUILD_DIR="$WORK_DIR/build"
JOBS="$(nproc 2>/dev/null || echo 4)"

echo "→ Configurando proyecto con CMake..."
cmake -B "$BUILD_DIR" -S "$SRC_DIR" -DCMAKE_BUILD_TYPE=Release

echo "→ Compilando OmaGDrive (${JOBS} hilos)..."
cmake --build "$BUILD_DIR" -j"$JOBS"

echo "→ Instalando en ${PREFIX}..."
if [[ -w "$PREFIX" ]] || [[ ! -e "$PREFIX" && -w "$(dirname "$PREFIX")" ]]; then
  cmake --install "$BUILD_DIR" --prefix "$PREFIX"
else
  if [[ -r /dev/tty ]]; then
    sudo cmake --install "$BUILD_DIR" --prefix "$PREFIX" </dev/tty
  else
    sudo cmake --install "$BUILD_DIR" --prefix "$PREFIX"
  fi
fi

# Actualizar cachés de escritorio e iconos si están disponibles
if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$PREFIX/share/applications" ]]; then
  update-desktop-database "$PREFIX/share/applications" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1 && [[ -d "$PREFIX/share/icons/hicolor" ]]; then
  gtk-update-icon-cache -f -t "$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
fi

echo ""
echo "✓ OmaGDrive instalado correctamente en ${PREFIX}/bin/omagdrive"

case ":$PATH:" in
  *":$PREFIX/bin:"*) ;;
  *)
    echo "⚠ Nota: ${PREFIX}/bin no está en tu PATH actual."
    echo "  Agrega 'export PATH=\"${PREFIX}/bin:\$PATH\"' a tu ~/.bashrc o ejecuta ${PREFIX}/bin/omagdrive."
    ;;
esac

echo "  Abre 'OmaGDrive' desde el lanzador de aplicaciones de Omarchy o ejecutando: omagdrive"
echo "  (Al abrirlo por primera vez se registrará automáticamente el plugin en la barra de Omarchy.)"
