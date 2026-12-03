#!/bin/sh
# Actualiza el sistema a la última versión de los repositorios (hace un backup antes).
set -e
cd "$(dirname "$0")"
./backup.sh
git -C ../cef18-backend pull --ff-only
git -C ../cef18-frontend pull --ff-only
docker compose up -d --build
docker compose ps
