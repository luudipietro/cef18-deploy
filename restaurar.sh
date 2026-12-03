#!/bin/sh
# Restaura un backup SOBRE la base actual (reemplaza todos los datos). Uso: ./restaurar.sh backups/archivo.sql.gz
set -e
cd "$(dirname "$0")"
[ -f "$1" ] || { echo "Uso: ./restaurar.sh backups/cef18_AAAA-MM-DD_HHMM.sql.gz"; exit 1; }
printf "Se reemplazarán TODOS los datos actuales con %s. Escribí SI para continuar: " "$1"
read -r respuesta
[ "$respuesta" = "SI" ] || { echo "Cancelado."; exit 1; }
docker compose stop backend
docker compose exec -T db psql -U cef18 -d postgres -c "DROP DATABASE cef18 WITH (FORCE);" -c "CREATE DATABASE cef18 OWNER cef18;"
gunzip -c "$1" | docker compose exec -T db psql -U cef18 -d cef18 -q
docker compose start backend
echo "Restauración terminada."
