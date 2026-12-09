#!/usr/bin/env bash
# =============================================================================
# Script de mantenimiento seguro para el servidor UTN (Docker + npm + Composer)
# =============================================================================
# Uso:
#   ./mantenimiento-servidor.sh              # Limpieza segura (conserva caché < 7 días)
#   ./mantenimiento-servidor.sh --dry-run    # Solo muestra uso actual y acciones sin borrar
#   ./mantenimiento-servidor.sh --aggressive # Limpia también toda la caché de build, npm y Angular
#
# NOTA DE SEGURIDAD:
#   Este script NUNCA borra volúmenes de Docker (db_data, storage_data) ni
#   imágenes en uso por contenedores activos.
# =============================================================================

set -euo pipefail

DRY_RUN=false
AGGRESSIVE=false
CACHE_RETENTION="${CACHE_RETENTION:-168h}" # 7 días por defecto

for arg in "$@"; do
  case "$arg" in
    --dry-run)
      DRY_RUN=true
      ;;
    --aggressive)
      AGGRESSIVE=true
      ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      echo "Opción desconocida: $arg" >&2
      echo "Usa --help para ver las opciones." >&2
      exit 1
      ;;
  esac
done

log() {
  printf '[mantenimiento %s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1"
}

run_cmd() {
  if [ "$DRY_RUN" = true ]; then
    echo "  [dry-run] $*"
  else
    "$@"
  fi
}

log "=== Estado inicial del disco ==="
df -h /

if command -v docker >/dev/null 2>&1; then
  log "=== Uso actual de Docker ==="
  docker system df || true

  log "1/4 Eliminando contenedores detenidos..."
  run_cmd docker container prune -f

  log "2/4 Eliminando imágenes huérfanas (<none>)..."
  run_cmd docker image prune -f

  if [ "$AGGRESSIVE" = true ]; then
    log "3/4 Eliminando TODA la caché del builder de Docker (--aggressive)..."
    run_cmd docker builder prune -af
  else
    log "3/4 Eliminando caché del builder de Docker con más de ${CACHE_RETENTION}..."
    run_cmd docker builder prune --filter "until=${CACHE_RETENTION}" -f
  fi
else
  log "Docker no está instalado o no está en PATH; se omite limpieza de Docker."
fi

if [ "$AGGRESSIVE" = true ]; then
  if command -v npm >/dev/null 2>&1; then
    log "4/4 Limpiando caché global de npm..."
    run_cmd npm cache clean --force
  fi

  if command -v composer >/dev/null 2>&1; then
    log "Limpiando caché de Composer..."
    run_cmd composer clear-cache
  fi

  log "Limpiando cachés locales .angular/cache (si existen)..."
  while IFS= read -r -d '' cache_dir; do
    run_cmd rm -rf "$cache_dir"
  done < <(find . -maxdepth 3 -type d -name '.angular' -prune -exec find {} -maxdepth 1 -type d -name 'cache' -print0 \; 2>/dev/null || true)
else
  log "4/4 Caché de npm/Angular conservada (usa --aggressive para vaciarla)."
fi

log "=== Estado final ==="
df -h /
if command -v docker >/dev/null 2>&1; then
  docker system df || true
fi

log "Mantenimiento finalizado."
