#!/bin/sh
# En la PC de desarrollo (Git Bash): exporta la base local del club para llevarla al servidor con migrar_base.sh.
# Uso: ./exportar_base_local.sh [carpeta de salida]   (por defecto ../backups, FUERA de los repositorios)
# El archivo tiene datos personales de socios menores: no subirlo a git ni mandarlo por mail o mensajería;
# copiarlo al servidor solo con scp y borrarlo de los dos lados cuando ya no haga falta.
set -e
cd "$(dirname "$0")"
CONTENEDOR="${CONTENEDOR:-cef18-db}"
SALIDA="${1:-../backups}"
mkdir -p "$SALIDA"
ARCHIVO="$SALIDA/cef18_club_$(date +%Y-%m-%d_%H%M).sql.gz"
docker exec "$CONTENEDOR" pg_dump -U cef18 -d cef18 --no-owner | gzip > "$ARCHIVO"
echo "Base exportada: $ARCHIVO"
docker exec "$CONTENEDOR" psql -U cef18 -d cef18 -At -F ' · ' -c "
  SELECT 'revisión ' || (SELECT version_num FROM alembic_version),
         (SELECT count(*) FROM socio WHERE activo) || ' socios activos',
         (SELECT count(*) FROM cobro) || ' cobros',
         'último cobro ' || coalesce(to_char((SELECT max(fecha_hora) FROM cobro) AT TIME ZONE 'America/Argentina/Tucuman', 'DD/MM/YYYY'), '-'),
         (SELECT count(*) FROM liquidacion WHERE estado = 'CERRADA') || ' liquidaciones cerradas'"
