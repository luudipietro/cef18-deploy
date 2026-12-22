#!/bin/sh
# Reemplaza TODOS los datos del servidor por una base exportada con exportar_base_local.sh (socios, cobros, caja,
# liquidaciones, usuarios y catálogos). Antes hace un backup. Los usuarios del archivo traen las contraseñas de la PC de
# desarrollo: el script pide una contraseña nueva para cada uno ANTES de volver a arrancar el backend (en blanco = la
# que ese usuario tiene hoy en el servidor; si no existía, queda desactivado). Así nadie entra con las de desarrollo.
# Uso: ./migrar_base.sh cef18_club_AAAA-MM-DD_HHMM.sql.gz
set -e
cd "$(dirname "$0")"
ARCHIVO="$1"
[ -f "$ARCHIVO" ] || { echo "Uso: ./migrar_base.sh archivo.sql.gz"; exit 1; }
gzip -t "$ARCHIVO" || { echo "El archivo está dañado (no es un .gz válido)."; exit 1; }
# Las consultas no leen la entrada estándar: si no, docker se comería lo que se tipea para el script
psql_db() { docker compose exec -T db psql -U cef18 -v ON_ERROR_STOP=1 "$@" < /dev/null; }

# La revisión de la base tiene que existir en el backend instalado (si es más vieja, el backend la actualiza al arrancar)
REV=$(gunzip -c "$ARCHIVO" | sed -n '/^COPY public.alembic_version/{n;p;q}')
[ -n "$REV" ] || { echo "El archivo no trae la revisión de la base (alembic_version)."; exit 1; }
if ! ls ../cef18-backend/alembic/versions/ | grep -q "^${REV}_"; then
  echo "La base exportada está en la revisión $REV, que el backend instalado no conoce."
  echo "Instalá antes una versión que la tenga (./actualizar.sh vX.Y.Z)."; exit 1
fi

echo "Se van a REEMPLAZAR TODOS los datos del servidor por los de $ARCHIVO (revisión $REV)."
printf "Escribí SI para continuar: "
read -r respuesta
[ "$respuesta" = "SI" ] || { echo "Cancelado."; exit 1; }

./backup.sh < /dev/null
BACKUP=$(ls -1t backups/cef18_*.sql.gz | head -1)
CLAVES=$(mktemp)
chmod 600 "$CLAVES"
TERMINADO=no
al_salir() {
  rm -f "$CLAVES"
  stty echo 2>/dev/null || true
  if [ "$TERMINADO" != si ]; then
    echo
    echo "La migración NO terminó. El backend puede haber quedado detenido. Volvé a como estaba ANTES de"
    echo "intentar de nuevo:  ./restaurar.sh $BACKUP"
  fi
}
trap al_salir EXIT
trap 'exit 1' INT TERM
# usuario|hash de hoy en el servidor (para conservar la contraseña si se deja en blanco)
psql_db -d cef18 -At -F '|' -c "SELECT username, password_hash FROM usuario" > "$CLAVES"

docker compose stop backend < /dev/null
psql_db -d postgres -q -c "DROP DATABASE cef18 WITH (FORCE);" -c "CREATE DATABASE cef18 OWNER cef18;"
gunzip -c "$ARCHIVO" | docker compose exec -T db psql -U cef18 -v ON_ERROR_STOP=1 -d cef18 -q > /dev/null
echo "Base restaurada. Ahora las contraseñas (el backend sigue detenido)."

hash_de() {  # lee la contraseña por la entrada estándar (no queda en la lista de procesos ni en el historial)
  docker compose run --rm --no-deps -T --entrypoint python backend -c \
    "import sys, bcrypt; print(bcrypt.hashpw(sys.stdin.readline().rstrip('\n').encode(), bcrypt.gensalt()).decode())"
}
USUARIOS=$(psql_db -d cef18 -At -c "SELECT username FROM usuario WHERE activo ORDER BY id")
for u in $USUARIOS; do
  case "$u" in *[!a-z0-9._-]*) echo "Usuario con caracteres raros, se desactiva: $u"
    psql_db -d cef18 -q -c "UPDATE usuario SET activo = false WHERE username = '$(echo "$u" | tr -cd 'a-z0-9._-')'"; continue;; esac
  ROL=$(psql_db -d cef18 -At -c "SELECT rol FROM usuario WHERE username = '$u'")
  ACTUAL=$(awk -F'|' -v u="$u" '$1 == u { print $2 }' "$CLAVES")
  # Si la del servidor es igual a la del archivo (una migración anterior quedó a medias), no se conserva
  [ "$ACTUAL" = "$(psql_db -d cef18 -At -c "SELECT password_hash FROM usuario WHERE username = '$u'")" ] && ACTUAL=
  while :; do
    if [ -n "$ACTUAL" ]; then
      printf "Contraseña nueva para %s (%s), en blanco = la que tiene hoy en el servidor: " "$u" "$ROL"
    else
      printf "Contraseña nueva para %s (%s), en blanco = desactivarlo: " "$u" "$ROL"
    fi
    stty -echo 2>/dev/null || true; read -r clave; stty echo 2>/dev/null || true; echo
    if [ -z "$clave" ]; then
      if [ -n "$ACTUAL" ]; then
        psql_db -d cef18 -q -c "UPDATE usuario SET password_hash = '$ACTUAL' WHERE username = '$u'"
        echo "  $u: conserva la contraseña del servidor."
      else
        psql_db -d cef18 -q -c "UPDATE usuario SET activo = false WHERE username = '$u'"
        echo "  $u: desactivado."
      fi
      break
    fi
    [ ${#clave} -ge 8 ] || { echo "  Tiene que tener 8 caracteres o más."; continue; }
    printf "Repetila: "; stty -echo 2>/dev/null || true; read -r otra; stty echo 2>/dev/null || true; echo
    [ "$clave" = "$otra" ] || { echo "  No coinciden."; continue; }
    HASH=$(printf '%s\n' "$clave" | hash_de 2>/dev/null)
    case "$HASH" in '$2'*) ;; *) echo "  No se pudo calcular la contraseña."; exit 1;; esac
    psql_db -d cef18 -q -c "UPDATE usuario SET password_hash = '$HASH' WHERE username = '$u'"
    echo "  $u: contraseña nueva."
    break
  done
  clave=""; otra=""
done

ADMINS=$(psql_db -d cef18 -At -c "SELECT count(*) FROM usuario WHERE activo AND rol = 'ADMIN'")
if [ "$ADMINS" -eq 0 ]; then
  echo "No quedó ningún administrador activo: el backend NO se arranca."
  exit 1
fi

docker compose start backend < /dev/null
TERMINADO=si
echo
psql_db -d cef18 -At -F ' · ' -c "
  SELECT (SELECT count(*) FROM socio WHERE activo) || ' socios activos',
         (SELECT count(*) FROM cobro) || ' cobros',
         (SELECT count(*) FROM liquidacion WHERE estado = 'CERRADA') || ' liquidaciones cerradas',
         (SELECT count(*) FROM usuario WHERE activo) || ' usuarios activos'"
echo "Migración terminada. Borrá $ARCHIVO del servidor cuando ya no haga falta (queda el backup de recién)."
