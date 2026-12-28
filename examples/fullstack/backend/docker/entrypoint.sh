#!/bin/sh
# Entrypoint cho image demo-api-php (dùng chung cho api, worker, scheduler, migrate).
# Cache config/route LÚC KHỞI ĐỘNG (không phải lúc build) vì biến môi trường
# của dev/stg/prd khác nhau và chỉ có khi container chạy trên ECS.
set -e

cd /var/www/html

if [ "${APP_ENV:-production}" != "local" ]; then
  php artisan config:cache
  php artisan route:cache
  php artisan view:cache
  php artisan event:cache
fi

exec "$@"
