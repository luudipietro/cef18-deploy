#!/bin/sh
# Copia de seguridad de la base de datos. Uso: ./backup.sh  (o programarlo con cron, ver DESPLIEGUE.md)
set -e
cd "$(dirname "$0")"
mkdir -p backups
ARCHIVO="backups/cef18_$(date +%Y-%m-%d_%H%M).sql.gz"
docker compose exec -T db pg_dump -U cef18 -d cef18 --no-owner | gzip > "$ARCHIVO"
echo "Backup generado: $ARCHIVO"
# Conservar los últimos 30 backups
ls -1t backups/cef18_*.sql.gz | tail -n +31 | xargs -r rm --
