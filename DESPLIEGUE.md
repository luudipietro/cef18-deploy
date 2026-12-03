# Despliegue en un VPS — Sistema de Gestión CEF 18

Guía para poner en producción la base de datos, la API y la aplicación web en un servidor propio (VPS).
Todo corre en contenedores Docker y Caddy obtiene y renueva solo el certificado HTTPS.

```
Internet ──443──► Caddy ──/api/*──► backend (FastAPI)  ──► db (PostgreSQL, sin puertos públicos)
                        └─resto───► frontend (nginx con la SPA de React)
```

## 1. Qué se necesita

| Recurso | Recomendado |
|---|---|
| VPS | Ubuntu 24.04 LTS, 1 vCPU, **2 GB de RAM** (con 1 GB funciona agregando swap), 20 GB de disco |
| Dominio | Un subdominio, por ejemplo `gestion.cef18.com.ar` |
| DNS | Registro **A** del subdominio apuntando a la IP pública del VPS |
| Acceso | SSH al servidor con un usuario con `sudo` |

## 2. Preparar el servidor (una sola vez)

```bash
sudo apt update && sudo apt upgrade -y

# Firewall: solo SSH y web
sudo ufw allow OpenSSH
sudo ufw allow 80
sudo ufw allow 443
sudo ufw enable

# Docker (script oficial) y permiso para usarlo sin sudo
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER
# cerrar la sesión SSH y volver a entrar para que tome el grupo

# (Opcional, si el VPS tiene 1 GB de RAM) 2 GB de swap
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

## 3. Subir el código

Los tres repositorios tienen que quedar uno al lado del otro, por ejemplo en `/opt/cef18`:

```
/opt/cef18/cef18-backend   /opt/cef18/cef18-frontend   /opt/cef18/cef18-deploy
```

**Opción A — GitHub (recomendada, facilita las actualizaciones).** Crear tres repositorios **privados**,
subir cada uno desde la PC (`git remote add origin ...` y `git push -u origin main`) y en el servidor:

```bash
sudo mkdir -p /opt/cef18 && sudo chown $USER /opt/cef18 && cd /opt/cef18
git clone git@github.com:USUARIO/cef18-backend.git
git clone git@github.com:USUARIO/cef18-frontend.git
git clone git@github.com:USUARIO/cef18-deploy.git
```

(Para clonar repos privados, agregar la clave SSH pública del servidor como *deploy key* de cada repo.)

**Opción B — copiar desde la PC** (sin GitHub), desde la carpeta del proyecto:

```bash
rsync -av --exclude node_modules --exclude .venv --exclude dist --exclude .env \
  cef18-backend cef18-frontend cef18-deploy USUARIO@IP_DEL_VPS:/opt/cef18/
```

## 4. Configurar

```bash
cd /opt/cef18/cef18-deploy
cp .env.example .env
nano .env
```

Completar `DOMINIO`, el primer administrador (`ADMIN_USUARIO`, `ADMIN_PASSWORD`, `ADMIN_DNI`, nombre y apellido)
y generar dos claves aleatorias para `POSTGRES_PASSWORD` y `JWT_SECRET`:

```bash
openssl rand -base64 36   # una vez para cada clave
```

## 5. Levantar el sistema

```bash
chmod +x backup.sh restaurar.sh actualizar.sh
docker compose up -d --build
docker compose ps                 # los 4 servicios en "running" / "healthy"
docker compose logs -f backend    # debe mostrar "Catálogos: cargados" y "administrador ... creado"
```

Al arrancar, el backend aplica las migraciones de la base y carga los catálogos del club (categorías, aranceles,
seguro y métodos de pago) y el primer administrador. **No carga socios de prueba.** Es seguro reiniciarlo: si los
datos ya existen, no los toca.

Abrir `https://DOMINIO` e ingresar con el administrador. Después:

1. En **⚙ Usuarios**, cambiar la contraseña del administrador y crear los usuarios del secretario y del encargado
   de pagos.
2. Borrar `ADMIN_PASSWORD` del archivo `.env` (ya no se usa).
3. Revisar los **montos de aranceles y del seguro**. Se cargan con los valores de la planilla de agosto de 2026 y
   todavía no hay una pantalla para editarlos; por ahora se actualizan así:

   ```bash
   docker compose exec db psql -U cef18 -d cef18 -c "UPDATE arancel SET monto = 50000 WHERE nombre = 'Completa';"
   docker compose exec db psql -U cef18 -d cef18 -c "UPDATE producto SET precio_base = 55000, precio_cuota = 30000 WHERE tipo = 'SEGURO';"
   ```

La documentación interactiva de la API queda en `https://DOMINIO/api/docs`.

## 6. Copias de seguridad

```bash
./backup.sh                      # genera backups/cef18_AAAA-MM-DD_HHMM.sql.gz (conserva los últimos 30)
```

Programarlo todos los días a las 2:00 con `crontab -e`:

```
0 2 * * * /opt/cef18/cef18-deploy/backup.sh >> /opt/cef18/cef18-deploy/backups/backup.log 2>&1
```

**Importante:** guardar también una copia **fuera del VPS** (por ejemplo, descargarla periódicamente a la PC con
`scp`/`rsync` o subirla a un almacenamiento externo). Si el servidor se pierde, los backups locales se pierden con él.

Para restaurar un backup (reemplaza todos los datos actuales; pide confirmación):

```bash
./restaurar.sh backups/cef18_AAAA-MM-DD_HHMM.sql.gz
```

## 7. Actualizar a una nueva versión

```bash
./actualizar.sh      # hace un backup, trae los cambios (git pull) y reconstruye los contenedores
```

Si el código se copió con la opción B, volver a ejecutar el `rsync` y luego `docker compose up -d --build`.
Las migraciones de la base se aplican solas al arrancar el backend.

## 8. Comandos útiles

| Para | Comando |
|---|---|
| Ver el estado | `docker compose ps` |
| Ver los registros | `docker compose logs -f backend` (o `caddy`, `db`, `frontend`) |
| Reiniciar la API | `docker compose restart backend` |
| Detener todo | `docker compose down` (los datos se conservan en el volumen `pgdata`) |
| Consola de la base | `docker compose exec db psql -U cef18 -d cef18` |

> ⚠️ `docker compose down -v` **borra la base de datos**. No usarlo en producción.

## 9. Lista de control de seguridad

- [ ] `.env` con claves largas y aleatorias; nunca subirlo a un repositorio.
- [ ] Firewall activo con solo los puertos 22, 80 y 443.
- [ ] La base de datos no publica puertos (ya configurado en `docker-compose.yml`).
- [ ] Contraseña del administrador cambiada después del primer ingreso y `ADMIN_PASSWORD` borrada del `.env`.
- [ ] Backup diario programado y copia fuera del servidor.
- [ ] Actualizaciones del sistema operativo: `sudo apt update && sudo apt upgrade` periódicamente.

## 10. Probarlo antes en una PC

Con Docker Desktop se puede levantar todo en la PC usando un `.env` con `DOMINIO=localhost`,
`HTTP_PORT=8080` y `HTTPS_PORT=8443`, y entrar a `https://localhost:8443` (el navegador avisará que el certificado
es local; se acepta la advertencia). Al terminar: `docker compose down -v`.
