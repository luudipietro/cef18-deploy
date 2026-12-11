# cef18-deploy

Configuración de despliegue en producción del Sistema de Gestión del **Club Educador de Fútbol 18**:
PostgreSQL, API (`cef18-backend`), aplicación web (`cef18-frontend`) y Caddy (HTTPS automático), con Docker Compose.

- `docker-compose.yml` — los cuatro servicios (la base de datos no expone puertos).
- `Caddyfile` — `/api/*` va a la API y el resto a la aplicación web; certificado HTTPS automático.
- `.env.example` — variables a completar (dominio, claves, primer administrador).
- `backup.sh` / `restaurar.sh` — copias de seguridad de la base.
- `actualizar.sh vX.Y.Z` — backup + pasa backend y frontend a esa versión (tag) + reconstrucción.

La guía paso a paso está en **[DESPLIEGUE.md](DESPLIEGUE.md)**.
