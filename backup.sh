#!/bin/sh
# Copia de seguridad de la base de datos. Uso: ./backup.sh  (automático: ./programar_backup.sh, ver DESPLIEGUE.md §6)
# El archivo recién recibe su nombre definitivo si la copia salió completa: una falla no deja un backup vacío ni
# borra los anteriores.
set -e
umask 077   # tiene datos personales: solo lo lee el usuario que lo generó
cd "$(dirname "$0")"
mkdir -p backups
ARCHIVO="backups/cef18_$(date +%Y-%m-%d_%H%M).sql.gz"
TEMPORAL="backups/.en_curso_$$.sql"
trap 'rm -f "$TEMPORAL" "$TEMPORAL.gz"' EXIT
if ! docker compose exec -T db pg_dump -U cef18 -d cef18 --no-owner > "$TEMPORAL" ||
   ! tail -n 20 "$TEMPORAL" | grep -q "PostgreSQL database dump complete"; then
  echo "$(date '+%Y-%m-%d %H:%M') ERROR: no se pudo hacer el backup (los anteriores no se tocaron)." >&2
  exit 1
fi
gzip "$TEMPORAL"
mv "$TEMPORAL.gz" "$ARCHIVO"
echo "Backup generado: $ARCHIVO"
# Conservar los últimos 30 backups
ls -1t backups/cef18_*.sql.gz | tail -n +31 | xargs -r rm --
