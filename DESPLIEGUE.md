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

Después, pasar el backend y el frontend a la **versión** que se va a instalar (un tag, ver paso 7):

```bash
git -C cef18-backend checkout v0.9.0
git -C cef18-frontend checkout v0.9.0
```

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
3. En **$ Montos** (botón de la barra o Alt + M, solo el administrador) revisar la **cuota social de cada arancel**
   y el **precio del seguro**: se cargan con los valores de la planilla de agosto de 2026. Al cambiar un monto, las
   cuotas o seguros pendientes se regeneran con el nuevo.
4. En la misma pantalla cargar el **monto para el profesor por cada tipo de cuota**: es lo que la liquidación paga
   por cada cuota cobrada de ese tipo. Empieza en **0**; mientras siga en 0, las liquidaciones dan $ 0. Un cambio
   vale para las liquidaciones que se generen después; las cerradas guardan el monto con que se calcularon.
5. En **3 Profes → Profesores**, cargar los profesores y asignarles sus categorías.

La documentación interactiva de la API queda en `https://DOMINIO/api/docs`.

## 6. Copias de seguridad

```bash
./backup.sh                      # genera backups/cef18_AAAA-MM-DD_HHMM.sql.gz (conserva los últimos 30)
```

El archivo recibe su nombre definitivo solo si la copia salió completa; si falla, avisa y los anteriores no se tocan.

**Todos los días, automático** (en el servidor, con el usuario que maneja Docker; no toca las otras tareas del cron):

```bash
./programar_backup.sh            # a las 2:00 del servidor; otra hora: ./programar_backup.sh 4
cat backups/backup.log           # al día siguiente: «Backup generado: ...»
```

**Copia fuera del VPS** (si el servidor se pierde, los backups que están en él se pierden también). En la PC, con
PowerShell, desde `cef18-deploy`:

```powershell
powershell -ExecutionPolicy Bypass -File .\traer_backup.ps1              # baja el último y controla que llegó entero
powershell -ExecutionPolicy Bypass -File .\traer_backup.ps1 -Programar   # además, todos los días a las 10:00
```

Se guarda en `backups/servidor/`, fuera de los repositorios. `-Programar` necesita entrar por SSH con clave (sin
contraseña). Si el puerto o la carpeta son otros: `-Puerto`, `-Servidor usuario@host`, `-Remoto carpeta`. Los archivos
**no están cifrados** y tienen datos de menores: no compartirlos ni subirlos a una nube.

Para restaurar un backup (reemplaza todos los datos actuales; pide confirmación):

```bash
./restaurar.sh backups/cef18_AAAA-MM-DD_HHMM.sql.gz
```

## 7. Versiones y actualizaciones

Cada versión que se instala es un **tag** de git con el mismo nombre en `cef18-backend` y `cef18-frontend`
(`v0.9.0`, `v1.0.0`…). Se crea en la PC de desarrollo, siempre sobre `main` ya mergeado y probado:

```bash
git tag -a v0.9.1 -m "Qué cambia"   # en cef18-backend y en cef18-frontend
git push origin v0.9.1
```

Criterio: el último número para arreglos (`v1.0.1`), el del medio cuando se agrega algo (`v1.1.0`); `v1.0.0` es la
versión aprobada en el piloto.

En el servidor, desde `cef18-deploy`:

```bash
./actualizar.sh            # muestra la versión instalada y las disponibles
./actualizar.sh v0.9.1     # backup + pasa a esa versión + reconstruye
```

Las migraciones de la base se aplican solas al arrancar el backend. **Volver atrás** es instalar la versión
anterior (`./actualizar.sh v0.9.0`); si la versión nueva tenía migraciones, además hay que restaurar el backup que
hizo `actualizar.sh` antes de instalarla (`./restaurar.sh backups/...`), porque el código viejo no conoce las
tablas nuevas. Los cambios de `cef18-deploy` (esta guía, los scripts) se traen con `git pull` en esta carpeta.

Si el código se copió con la opción B, volver a ejecutar el `rsync` y luego `docker compose up -d --build`.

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
- [ ] HTTP redirige a HTTPS, con HSTS, y `/api/docs` responde 404 (servidor compartido: §11 d).
- [ ] El ingreso se bloquea tras varios intentos fallidos (backend: 5 por usuario en 15 min; nginx: 10 por minuto por IP).
- [ ] La base de datos no publica puertos (ya configurado en `docker-compose.yml`).
- [ ] Contraseña del administrador cambiada después del primer ingreso y `ADMIN_PASSWORD` borrada del `.env`.
- [ ] Backup diario programado y copia fuera del servidor.
- [ ] Actualizaciones del sistema operativo: `sudo apt update && sudo apt upgrade` periódicamente.

## 10. Probarlo antes en una PC

Con Docker Desktop se puede levantar todo en la PC usando un `.env` con `DOMINIO=localhost`,
`HTTP_PORT=8080` y `HTTPS_PORT=8443`, y entrar a `https://localhost:8443` (el navegador avisará que el certificado
es local; se acepta la advertencia). Al terminar: `docker compose down -v`.

## 11. Servidor compartido (ya tiene nginx + certbot) — caso del club

Si el servidor ya aloja otros sistemas, **esta sección reemplaza a Caddy** y cambia algunos pasos:

- **No activar ufw** (saltear el firewall del paso 2): puede cortar los otros sistemas. Además Docker publica puertos
  por encima de ufw; por eso abajo se publican solo en `127.0.0.1`.
- No reinstalar Docker si ya está, ni hacer `apt upgrade` sin planificarlo. Revisar memoria libre con `free -h`.
- Antes de seguir, ver qué puertos están usados: `sudo ss -tlnp` (8100 y 8101 tienen que estar libres),
  `ls /etc/nginx/sites-enabled/` y `sudo certbot certificates`. Si el puerto 80 no está abierto desde afuera o se usa
  un puerto no estándar, cambian el `listen` y la forma de sacar el certificado (pendiente de confirmar).

**Dominio** `gestion.mutualsueñoamarillo.com`: por la ñ, en `.env`, nginx y certbot se escribe en punycode:
`gestion.xn--mutualsueoamarillo-v0b.com` (sin `https://` ni barra final). En el panel DNS, registro A `gestion`
apuntando al servidor; comprobar con `dig +short gestion.xn--mutualsueoamarillo-v0b.com`.

**a) Crear `cef18-deploy/docker-compose.override.yml` solo en el servidor** (Docker Compose lo toma solo):

```yaml
services:
  caddy:
    profiles: ["caddy"]          # queda desactivado
  frontend:
    ports:
      - "127.0.0.1:8100:80"
  backend:
    ports:
      - "127.0.0.1:8101:8000"
```

Después, paso 5 (`docker compose up -d --build`): deben quedar 3 servicios (db, backend, frontend).

**b) Sitio nuevo `/etc/nginx/sites-available/cef18`** (sin tocar los existentes):

```nginx
server {
    listen 80;
    server_name gestion.xn--mutualsueoamarillo-v0b.com;

    location /api/ {
        proxy_pass http://127.0.0.1:8101/;   # la barra final quita el /api
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        proxy_pass http://127.0.0.1:8100;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

**c) Activar y certificar:**

```bash
sudo ln -s /etc/nginx/sites-available/cef18 /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d gestion.xn--mutualsueoamarillo-v0b.com
```

**d) Dejar el sitio en su versión final** (también en un servidor que ya estaba andando): HTTP redirige a HTTPS, el
navegador recuerda usar siempre HTTPS (HSTS), la documentación de la API no se ve desde afuera y el ingreso acepta
**10 intentos por minuto desde una misma IP** (además, el backend bloquea 15 minutos a un usuario después de 5
contraseñas equivocadas). Primero guardar una copia y mirar qué agregó certbot:

```bash
sudo cp /etc/nginx/sites-available/cef18 ~/cef18-nginx-antes.conf
sudo cat /etc/nginx/sites-available/cef18      # las líneas «# managed by Certbot»
```

Después reemplazar el archivo con `sudo nano /etc/nginx/sites-available/cef18` por este (si las rutas del certificado
que dejó certbot son otras, usar las suyas):

```nginx
# Ingreso: 10 intentos por minuto por IP (la zona es de este sitio; el nombre no choca con los otros sistemas)
limit_req_zone $binary_remote_addr zone=cef18_login:10m rate=10r/m;

server {
    listen 80;
    server_name gestion.xn--mutualsueoamarillo-v0b.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name gestion.xn--mutualsueoamarillo-v0b.com;

    ssl_certificate /etc/letsencrypt/live/gestion.xn--mutualsueoamarillo-v0b.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/gestion.xn--mutualsueoamarillo-v0b.com/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    server_tokens off;
    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-Frame-Options "DENY" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;

    # Documentación interactiva de la API: no se publica (el backend también la apaga con API_DOCS=false)
    location ~ ^/api/(docs|redoc|openapi\.json) {
        return 404;
    }

    location = /api/auth/login {
        limit_req zone=cef18_login burst=5 nodelay;
        limit_req_status 429;
        error_page 429 = @demasiados_intentos;
        proxy_pass http://127.0.0.1:8101/auth/login;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location @demasiados_intentos {
        default_type application/json;
        return 429 '{"detail":"Demasiados intentos desde esta conexión. Esperá un minuto y probá de nuevo."}';
    }

    location /api/ {
        proxy_pass http://127.0.0.1:8101/;   # la barra final quita el /api
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        proxy_pass http://127.0.0.1:8100;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

Probarlo y aplicarlo (si `nginx -t` da error, no recargar: volver a la copia con
`sudo cp ~/cef18-nginx-antes.conf /etc/nginx/sites-available/cef18`):

```bash
sudo nginx -t && sudo systemctl reload nginx
D=gestion.xn--mutualsueoamarillo-v0b.com
curl -sI http://$D | head -3                                    # 301 y Location: https://...
curl -sI https://$D | grep -i strict-transport                  # Strict-Transport-Security: max-age=31536000
curl -s -o /dev/null -w '%{http_code}\n' https://$D/api/docs    # 404
for i in $(seq 1 17); do curl -s -o /dev/null -w '%{http_code} ' -X POST https://$D/api/auth/login \
  -H 'Content-Type: application/json' -d '{"username":"prueba-limite","password":"x"}'; done; echo
# cinco 401 y después 429 (del backend y de nginx); el usuario «prueba-limite» no existe, no bloquea a nadie real
sudo certbot renew --dry-run                                    # la renovación del certificado sigue andando
```

El backend toma `API_DOCS=false` del `docker-compose.yml` de `cef18-deploy`: después de `git pull` en esa carpeta,
`docker compose up -d backend` (o el próximo `./actualizar.sh`).

## 12. Catálogos iniciales

Están escritos en el código (`cef18-backend/app/infraestructura/inicializar.py`) y se cargan al arrancar **solo si la
tabla de categorías está vacía**: categorías 2006–2022, aranceles, cuota social, seguro anual y métodos de pago. Para
otros montos: editar el archivo antes del primer arranque, o por SQL en un sistema ya instalado (paso 5). El monto
para el profesor de cada arancel (`monto_profesor`) no se carga: queda en 0 hasta definirlo (paso 5, punto 4). Las
categorías nuevas (2023 en adelante) también se agregan por SQL. Verificar con
`docker compose logs backend | grep -E "Catálogos|Usuarios"`.

## 13. Datos de prueba (cargar y borrar)

Carga 24 socios ficticios con distintas situaciones (al día, con deuda, sin seguro, pagos parciales, descuento,
varios métodos, anulaciones). Desde `cef18-deploy`:

```bash
docker compose up -d --build backend     # solo si el script se copió después del último build
docker compose exec backend python -m app.infraestructura.datos_prueba cargar
docker compose exec backend python -m app.infraestructura.datos_prueba borrar   # pide escribir SI
```

En la PC de desarrollo: `uv run python -m app.infraestructura.datos_prueba cargar|borrar` (en `cef18-backend`).

- Solo se borran socios con DNI `999000xx` **y** dirección «DATO DE PRUEBA» (no editarles la dirección), con sus cargos
  y cobros. No registrar cobros reales a socios de prueba.
- Conviene probar antes de usar el sistema en serio: los cobros de prueba gastan números de comprobante (la numeración
  vuelve a 1 solo si al borrar no queda ningún cobro). Con datos reales cargados, hacer `./backup.sh` antes.

## 14. Pasar la base del club (importada del Excel) al servidor

Reemplaza **todos** los datos del servidor (también los de prueba) por la base de la PC de desarrollo, donde se
importó el Excel del club (`importar_excel.py`, ver el backend). Los profesores no vienen del Excel: se cargan después
en Profes → Profesores, con sus categorías.

**1. En la PC (Git Bash), desde `cef18-deploy`:**

```bash
./exportar_base_local.sh          # deja ../backups/cef18_club_AAAA-MM-DD_HHMM.sql.gz y muestra un resumen
scp ../backups/cef18_club_AAAA-MM-DD_HHMM.sql.gz deploy@SERVIDOR:~/cef18/cef18-deploy/
```

El archivo tiene datos personales de socios menores: solo `scp`, nunca mail, WhatsApp ni un repositorio.

**2. En el servidor, como `deploy`, desde `~/cef18/cef18-deploy`:**

```bash
git pull                                   # trae migrar_base.sh
./migrar_base.sh cef18_club_AAAA-MM-DD_HHMM.sql.gz
```

El script:

- comprueba que el archivo esté sano y que el backend instalado conozca su revisión de la base;
- pide escribir SI, hace `./backup.sh` y detiene el backend;
- reemplaza la base y, **con el backend detenido**, pide una contraseña para cada usuario activo del archivo:
  en blanco conserva la que ese usuario ya tenía en el servidor; si el usuario no existía en el servidor, en blanco
  lo desactiva (por ejemplo, usuarios de prueba de la PC). Así nadie puede entrar con las contraseñas de desarrollo;
- no arranca el backend si no queda ningún administrador activo, y si algo falla muestra el comando para volver
  atrás con `./restaurar.sh` y el backup que acaba de hacer.

**3. Después:** entrar con cada usuario, revisar una liquidación cerrada y la caja de un día, y borrar el archivo
de los dos lados (`rm cef18_club_*.sql.gz` en el servidor; en la PC, de `backups/`).
