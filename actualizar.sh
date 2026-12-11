#!/bin/sh
# Instala una versión (tag) del sistema: hace un backup, pasa backend y frontend a ese tag y reconstruye.
# Uso:  ./actualizar.sh v0.9.0     (sin argumento muestra la versión instalada y las disponibles)
# Para volver a una versión anterior se usa igual; si la nueva tenía migraciones, restaurar también el backup.
set -e
cd "$(dirname "$0")"
VERSION="$1"
for r in ../cef18-backend ../cef18-frontend; do git -C "$r" fetch --quiet --tags origin; done

if [ -z "$VERSION" ]; then
  echo "Instalada: backend $(git -C ../cef18-backend describe --tags --always) · frontend $(git -C ../cef18-frontend describe --tags --always)"
  echo "Disponibles (últimas 10):"
  git -C ../cef18-backend tag --sort=-v:refname | head -10
  echo "Uso: ./actualizar.sh vX.Y.Z"
  exit 1
fi

for r in ../cef18-backend ../cef18-frontend; do
  if ! git -C "$r" rev-parse --verify --quiet "refs/tags/$VERSION" >/dev/null; then
    echo "No existe la versión $VERSION en $r"; exit 1
  fi
done

./backup.sh
for r in ../cef18-backend ../cef18-frontend; do
  git -C "$r" -c advice.detachedHead=false checkout --quiet "$VERSION"
done
docker compose up -d --build
docker compose ps
echo "Versión $VERSION instalada."
