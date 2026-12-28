# syntax=docker/dockerfile:1
# Image nginx cho API. Build context: backend/ (cần thư mục public/ của Laravel)
#   docker build -f docker/nginx/Dockerfile -t demo-api-nginx .
# nginx và php-fpm KHÔNG chia sẻ volume trên Fargate → copy public/ vào image nginx.

FROM node:22-alpine AS assets
WORKDIR /app
COPY package.json package-lock.json* ./
RUN if [ -f package-lock.json ]; then npm ci; else npm install; fi
COPY . .
RUN if grep -q '"build"' package.json; then npm run build; else mkdir -p public/build; fi

FROM nginxinc/nginx-unprivileged:1.27-alpine
# Image unprivileged chạy bằng user nginx (uid 101), mặc định không cần root
COPY docker/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY public/ /var/www/html/public/
COPY --from=assets /app/public/build /var/www/html/public/build
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/up >/dev/null || exit 1
