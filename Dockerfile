# syntax=docker/dockerfile:1
# WordPress + nginx + PHP-FPM in one image, for bunny.net Magic Containers.
# MariaDB and Redis run as separate containers in the same app (pod).

FROM wordpress:php8.3-fpm-alpine

# nginx, supervisor (runs both processes), and the phpredis extension
# (the official WordPress image ships without it — Redis Object Cache
# would otherwise fall back to the slower Predis PHP client).
RUN set -eux; \
    apk add --no-cache nginx supervisor; \
    apk add --no-cache --virtual .build-deps $PHPIZE_DEPS; \
    pecl install redis; \
    docker-php-ext-enable redis; \
    pecl clear-cache; \
    apk del .build-deps; \
    mkdir -p /run/nginx

COPY <<'EOF' /usr/local/etc/php/conf.d/zz-custom.ini
upload_max_filesize = 64M
post_max_size = 64M
memory_limit = 256M
max_execution_time = 120
opcache.enable = 1
opcache.memory_consumption = 128
opcache.max_accelerated_files = 10000
opcache.revalidate_freq = 2
EOF

COPY <<'EOF' /etc/nginx/nginx.conf
user www-data;
worker_processes auto;
error_log /dev/stderr warn;
pid /run/nginx/nginx.pid;

events { worker_connections 1024; }

http {
  include       /etc/nginx/mime.types;
  default_type  application/octet-stream;
  access_log    off;
  sendfile      on;
  tcp_nopush    on;
  keepalive_timeout 65;
  client_max_body_size 64m;

  gzip on;
  gzip_comp_level 5;
  gzip_min_length 256;
  gzip_types text/plain text/css application/json application/javascript
             text/xml application/xml image/svg+xml;

  server {
    listen 80 default_server;
    server_name _;
    root /var/www/html;
    index index.php;

    # Health probe target for Magic Containers
    location = /healthz { return 200 "ok\n"; }

    location / { try_files $uri $uri/ /index.php?$args; }

    location ~ \.php$ {
      try_files $uri =404;
      include fastcgi_params;
      fastcgi_pass 127.0.0.1:9000;
      fastcgi_index index.php;
      fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
      fastcgi_read_timeout 120;
    }

    location ~* \.(jpg|jpeg|png|gif|webp|avif|svg|ico|css|js|woff2?)$ {
      expires 30d;
      add_header Cache-Control "public";
    }

    # Common hardening
    location ~ /\.(?!well-known) { deny all; }
    location = /xmlrpc.php       { deny all; }
    location ~* /(?:uploads|files)/.*\.php$ { deny all; }
  }
}
EOF

COPY <<'EOF' /etc/supervisord.conf
[supervisord]
nodaemon=true
user=root
logfile=/dev/null
logfile_maxbytes=0
pidfile=/run/supervisord.pid

# The base image's entrypoint copies WordPress into /var/www/html and writes
# wp-config.php from the WORDPRESS_* env vars — but only when its argument is
# "php-fpm", so we call it here rather than as the container entrypoint.
[program:php-fpm]
command=/usr/local/bin/docker-entrypoint.sh php-fpm
priority=10
autorestart=true
stdout_logfile=/dev/stdout
stdout_logfile_maxbytes=0
stderr_logfile=/dev/stderr
stderr_logfile_maxbytes=0

[program:nginx]
command=nginx -g "daemon off;"
priority=20
autorestart=true
stdout_logfile=/dev/stdout
stdout_logfile_maxbytes=0
stderr_logfile=/dev/stderr
stderr_logfile_maxbytes=0
EOF

EXPOSE 80

# Clear the inherited entrypoint — supervisor is PID 1 now.
ENTRYPOINT []
CMD ["/usr/bin/supervisord", "-c", "/etc/supervisord.conf"]
