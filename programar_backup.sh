#!/bin/sh
# Programa backup.sh todos los días en el cron del usuario actual. Uso: ./programar_backup.sh [hora 0-23]  (por defecto 2)
# Se puede correr más de una vez: reemplaza solo su propia línea, las demás tareas del cron no se tocan.
set -e
HORA="${1:-2}"
case "$HORA" in [0-9]|1[0-9]|2[0-3]) ;; *) echo "Uso: ./programar_backup.sh [hora 0-23]"; exit 1 ;; esac
DIR="$(cd "$(dirname "$0")" && pwd)"
MARCA="# backup-cef18"
mkdir -p "$DIR/backups"
ACTUAL="$(crontab -l 2>/dev/null || true)"
{
  [ -z "$ACTUAL" ] || printf '%s\n' "$ACTUAL" | grep -vF "$MARCA" || true
  echo "0 $HORA * * * \"$DIR/backup.sh\" >> \"$DIR/backups/backup.log\" 2>&1 $MARCA"
} | crontab -
echo "Backup diario programado a las $HORA:00 (hora del servidor: $(date '+%H:%M %Z')):"
crontab -l | grep -F "$MARCA"
