# syntax=docker/dockerfile:1
# Image PHP-FPM cho Laravel 12 / PHP 8.4. Build context: backend/
#   docker build -f docker/php/Dockerfile -t demo-api-php .

############################
# Stage 1: cài dependency PHP bằng Composer
############################
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction
COPY . .
RUN composer dump-autoload --optimize --classmap-authoritative --no-dev

############################
# Stage 2: build asset frontend của Laravel (Vite) — bỏ stage này nếu API thuần
############################
FROM node:22-alpine AS assets
WORKDIR /app
COPY package.json package-lock.json* ./
RUN if [ -f package-lock.json ]; then npm ci; else npm install; fi
COPY . .
RUN if grep -q '"build"' package.json; then npm run build; else mkdir -p public/build; fi

############################
# Stage 3: runtime php-fpm
############################
FROM php:8.4-fpm-alpine AS runtime

# Extension cần cho Laravel + MySQL + Redis/Valkey (phpredis) + opcache
RUN apk add --no-cache icu-libs libzip fcgi \
 && apk add --no-cache --virtual .build-deps $PHPIZE_DEPS icu-dev libzip-dev linux-headers \
 && docker-php-ext-install -j"$(nproc)" pdo_mysql intl zip opcache pcntl bcmath \
 && pecl install redis \
 && docker-php-ext-enable redis \
 && apk del .build-deps

# CA bundle của RDS để kết nối MySQL qua TLS (stg/prd bật require_secure_transport)
# Laravel: MYSQL_ATTR_SSL_CA=/etc/ssl/certs/rds-global-bundle.pem
ADD --chmod=644 https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem /etc/ssl/certs/rds-global-bundle.pem

COPY docker/php/php.ini      /usr/local/etc/php/conf.d/zz-app.ini
COPY docker/php/www.conf     /usr/local/etc/php-fpm.d/zz-www.conf
COPY docker/entrypoint.sh    /usr/local/bin/entrypoint.sh

WORKDIR /var/www/html
COPY --chown=www-data:www-data . .
COPY --chown=www-data:www-data --from=vendor /app/vendor ./vendor
COPY --chown=www-data:www-data --from=assets /app/public/build ./public/build

RUN chmod +x /usr/local/bin/entrypoint.sh \
 && mkdir -p storage/framework/{cache,sessions,views} storage/logs bootstrap/cache \
 && chown -R www-data:www-data storage bootstrap/cache

USER www-data
EXPOSE 9000

# php-fpm ping qua FastCGI (cần pm.status/ping trong www.conf)
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET cgi-fcgi -bind -connect 127.0.0.1:9000 || exit 1

ENTRYPOINT ["entrypoint.sh"]
CMD ["php-fpm", "-F"]
