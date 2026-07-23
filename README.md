# wp-bunny — WordPress + nginx + Redis on Magic Containers

One image holds nginx + PHP-FPM + WordPress + the phpredis extension.
MariaDB and Redis stay as separate containers in the same app, so all three
talk over `127.0.0.1`.

## 1. Repo layout

```
Dockerfile
.github/workflows/build.yml   <- rename build.yml and move it here
```

Push to `main`. The action publishes `ghcr.io/<you>/<repo>:latest`.

## 2. Let Bunny pull the image

Easiest: open the package on GitHub → Package settings → change visibility to
**Public**. No credentials needed after that.

Private instead? Magic Containers → **Image Registries** → **Add Image
Registry** → type *GitHub*, your username, and a **classic** PAT with
`read:packages` + `read:org` (read-only).

## 3. Create the app

Magic Containers → **Add App** → **Custom deployment** → one region only →
autoscaling **min 1 / max 1**. Stateful pods must not replicate: each replica
gets its own blank volume.

## 4. Containers

### `web` — `ghcr.io/<you>/<repo>:latest`
- Port **80**, add the HTTP endpoint here
- Volume `wp-files` → `/var/www/html` (10 GB)
- Health check path `/healthz`
- Env vars:

```
WORDPRESS_DB_HOST=127.0.0.1
WORDPRESS_DB_NAME=wordpress
WORDPRESS_DB_USER=wpuser
WORDPRESS_DB_PASSWORD=<same as below>
WORDPRESS_CONFIG_EXTRA=
define('WP_REDIS_HOST','127.0.0.1');
define('WP_REDIS_PORT',6379);
if (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '')==='https') $_SERVER['HTTPS']='on';
```

The last line prevents redirect loops behind the Bunny CDN endpoint.

### `db` — `mariadb:11`
- No endpoint
- Volume `db-data` → `/var/lib/mysql` (5 GB)
- Env vars:

```
MARIADB_ROOT_PASSWORD=<strong password>
MARIADB_DATABASE=wordpress
MARIADB_USER=wpuser
MARIADB_PASSWORD=<strong password>
```

### `cache` — `redis:7-alpine`
- No endpoint, no volume
- Arguments: `--maxmemory 128mb --maxmemory-policy allkeys-lru`

## 5. Finish

Open the endpoint hostname → run the WordPress installer → install the
**Redis Object Cache** plugin → Enable. It picks up `127.0.0.1:6379`
automatically and reports the phpredis client.

## Notes

- Standard (non-trial) account required: 2 volumes per app, trial gets 1.
- Volumes are not backed up. Export the DB yourself before anything important.
- Each volume is capped at 10 MB/s read and write.
- Volumes bind to a node in one region — don't add regions or replicas.
- The `web` container may restart once on first boot if MariaDB isn't ready
  yet. Supervisor retries, so it settles on its own.
