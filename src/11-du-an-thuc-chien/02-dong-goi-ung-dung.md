# Đóng gói ứng dụng: Next.js, Laravel & các stack khác

> **Mục tiêu:**
> - Nắm checklist chung để một app (bất kỳ ngôn ngữ nào) chạy tốt trong container trên ECS
> - Đóng gói Laravel thành task 2 container (nginx + php-fpm), cùng worker, scheduler, migration
> - Đóng gói Next.js `standalone` và tránh bẫy `NEXT_PUBLIC_*`
> - Biết stack khác (Node, Python, Java, Go) khác ở điểm nào
>
> **Liên quan chứng chỉ:** DVA, DOP, SAA
> **Chi phí lab:** Build local miễn phí; push ECR ~0.10 USD/GB/tháng (cập nhật: 12/2026)

Nền tảng Docker và ECS ở [Docker](../06-ecs/01-docker.md), [ECR](../06-ecs/02-ecr.md), [ECS: cluster, task, service](../06-ecs/03-ecs-khai-niem.md). File đầy đủ của chương nằm ở [`examples/fullstack`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/fullstack).

## Nguyên tắc chung: 12-factor rút gọn

Ứng dụng chạy tốt trên ECS là ứng dụng **không quan tâm nó đang chạy ở máy nào**:

| Nguyên tắc | Nghĩa là | Sai thường gặp |
|---|---|---|
| **Một image, nhiều môi trường** | Cùng image chạy dev → stg → prd, chỉ khác biến môi trường | Build image riêng cho prd có `.env` bên trong |
| **Cấu hình qua env** | Mọi thứ khác nhau giữa môi trường đều đọc từ biến môi trường | Hard-code URL, commit `.env` |
| **Stateless** | Không lưu session, file upload, cache trên đĩa container | `SESSION_DRIVER=file`, upload vào `storage/app` |
| **Log ra stdout/stderr** | Container chỉ in log, ECS gửi lên CloudWatch | Ghi `storage/logs/laravel.log` (mất khi task bị thay) |
| **Process dùng một lần** | Migration, seed, cron là process riêng | Chạy migrate trong entrypoint của web |
| **Dừng nhẹ nhàng** | Nhận `SIGTERM` → ngừng nhận request mới, làm xong việc đang dở rồi thoát | Bị kill giữa chừng khi deploy → mất job, request lỗi |
| **Health endpoint** | Một URL rẻ, trả 200 khi app sẵn sàng | Health check gọi DB nặng → ALB đánh dấu unhealthy hàng loạt khi DB chậm |

### Checklist container (mọi stack)

- [ ] Multi-stage build: stage build có compiler/dev deps, stage runtime chỉ có thứ cần chạy.
- [ ] Chạy bằng **user không phải root** (`USER`).
- [ ] Listen `0.0.0.0:<PORT>`, cổng lấy từ env.
- [ ] `HEALTHCHECK` hoặc `healthCheck` trong task definition.
- [ ] Không có secret trong image (kiểm tra bằng `docker history`, Trivy).
- [ ] `.dockerignore` loại `.git`, `node_modules`, `vendor`, `.env`.
- [ ] Tag image bằng **git SHA**, ECR bật *tag immutability*.
- [ ] Build đúng kiến trúc: `linux/amd64` hoặc `linux/arm64` (Graviton rẻ hơn ~20%).

## Process model: vì sao PHP cần 2 container

Khác biệt lớn nhất giữa các stack là **ai nhận HTTP**:

```mermaid
flowchart LR
    subgraph PHP["Laravel (php-fpm)"]
      A1[ALB] -->|HTTP :8080| N[nginx] -->|FastCGI 127.0.0.1:9000| F[php-fpm<br/>pool worker]
    end
    subgraph OTHER["Node · Python · Java · Go"]
      A2[ALB] -->|HTTP :3000/8000/8080| S[App server<br/>tự nói HTTP]
    end
```

php-fpm không nói HTTP, chỉ nói FastCGI, nên phải có web server (nginx) đứng trước. Trên ECS, cách chuẩn là **một task gồm 2 container**:

| | nginx | php |
|---|---|---|
| Image | `demo-api-nginx` (nginx-unprivileged + `public/`) | `demo-api-php` (php-fpm + code + vendor) |
| Cổng | 8080, target group trỏ vào đây | 9000, chỉ trong task |
| Giao tiếp | `fastcgi_pass 127.0.0.1:9000` | — |

Với network mode `awsvpc`, mọi container trong task dùng chung network namespace, nên gọi nhau qua `localhost`.

> 💡 **Mẹo:** Phương án 1 container: **FrankenPHP** (Caddy + PHP trong một binary, hỗ trợ Laravel Octane) hoặc **Laravel Octane + Swoole/RoadRunner**. App được nạp một lần vào bộ nhớ nên nhanh hơn php-fpm nhiều lần. Đổi lại, phải cẩn thận với state rò rỉ giữa các request (singleton, biến static). Đổi sang FrankenPHP thì task chỉ còn 1 container, giống các stack khác.

## Laravel trên ECS

### Dockerfile php-fpm

Rút gọn từ [`backend/docker/php/Dockerfile`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/fullstack/backend/docker/php/Dockerfile):

```dockerfile
FROM composer:2 AS vendor
WORKDIR /app
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction
COPY . .
RUN composer dump-autoload --optimize --classmap-authoritative --no-dev

FROM php:8.4-fpm-alpine AS runtime
RUN apk add --no-cache icu-libs libzip fcgi \
 && apk add --no-cache --virtual .build-deps $PHPIZE_DEPS icu-dev libzip-dev linux-headers \
 && docker-php-ext-install -j"$(nproc)" pdo_mysql intl zip opcache pcntl bcmath \
 && pecl install redis && docker-php-ext-enable redis \
 && apk del .build-deps

COPY docker/php/php.ini   /usr/local/etc/php/conf.d/zz-app.ini
COPY docker/php/www.conf  /usr/local/etc/php-fpm.d/zz-www.conf
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh

WORKDIR /var/www/html
COPY --chown=www-data:www-data . .
COPY --chown=www-data:www-data --from=vendor /app/vendor ./vendor
USER www-data
ENTRYPOINT ["entrypoint.sh"]
CMD ["php-fpm", "-F"]
```

| Extension | Dùng cho |
|---|---|
| `pdo_mysql` | MySQL |
| `redis` (phpredis) | Valkey/Redis: cache, session. Nhanh hơn Predis, hỗ trợ TLS |
| `opcache` | Cache bytecode, bắt buộc cho production |
| `pcntl` | `queue:work` bắt được `SIGTERM` để dừng nhẹ nhàng |
| `intl`, `bcmath`, `zip` | Thường cần cho validation, tiền tệ, export |

`php.ini` quan trọng nhất là `opcache.validate_timestamps = 0`: code trong container không bao giờ đổi, nên không cần PHP kiểm tra file mỗi request.

### nginx trước php-fpm

[`backend/docker/nginx/default.conf`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/fullstack/backend/docker/nginx/default.conf):

```nginx
server {
    listen 8080 default_server;
    root /var/www/html/public;
    index index.php;
    client_max_body_size 20m;
    server_tokens off;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        try_files $uri =404;
        fastcgi_pass 127.0.0.1:9000;          # php-fpm cùng task
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
        fastcgi_read_timeout 60s;
    }
}
```

> ⚠️ **Cảnh báo:** Trên Fargate, hai container **không chia sẻ filesystem** (trừ khi khai báo volume). nginx cần file trong `public/` (`index.php` để `try_files`, CSS/JS đã build), nên image nginx phải **copy `public/` vào chính nó**. Đó là lý do có 2 Dockerfile dùng chung build context `backend/`.

### Task definition 2 container

Trích từ [`ecs/api-taskdef.json`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/fullstack/ecs/api-taskdef.json):

```json
{
  "family": "demo-dev-api",
  "networkMode": "awsvpc",
  "cpu": "512",
  "memory": "1024",
  "containerDefinitions": [
    {
      "name": "nginx",
      "image": "<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-api-nginx:<GIT_SHA>",
      "essential": true,
      "portMappings": [{ "containerPort": 8080 }],
      "dependsOn": [{ "containerName": "php", "condition": "HEALTHY" }]
    },
    {
      "name": "php",
      "image": "<ACCOUNT_ID>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-api-php:<GIT_SHA>",
      "essential": true,
      "stopTimeout": 30,
      "environment": [{ "name": "LOG_CHANNEL", "value": "stderr" }],
      "secrets": [
        { "name": "APP_KEY",     "valueFrom": "<APP_KEY_SECRET_ARN>" },
        { "name": "DB_PASSWORD", "valueFrom": "<RDS_MANAGED_SECRET_ARN>:password::" },
        { "name": "DB_HOST",     "valueFrom": "arn:aws:ssm:ap-northeast-1:<ACCOUNT_ID>:parameter/demo/dev/api/DB_HOST" }
      ],
      "healthCheck": {
        "command": ["CMD-SHELL", "SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET cgi-fcgi -bind -connect 127.0.0.1:9000 || exit 1"]
      }
    }
  ]
}
```

- `dependsOn ... HEALTHY`: nginx chỉ khởi động khi php-fpm đã sẵn sàng, tránh 502 lúc task mới lên.
- Chỉ container `php` cần biến môi trường; nginx không đọc env của Laravel.
- Cả hai `essential: true`: một container chết thì cả task bị thay.
- ALB target group: container `nginx`, cổng 8080, health check `GET /up`.

Cách đưa giá trị vào `environment`/`secrets` theo từng môi trường: xem [Quản lý cấu hình & biến môi trường](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md).

### Entrypoint: cache config lúc khởi động, không phải lúc build

```sh
#!/bin/sh
set -e
cd /var/www/html
if [ "${APP_ENV:-production}" != "local" ]; then
  php artisan config:cache
  php artisan route:cache
  php artisan view:cache
  php artisan event:cache
fi
exec "$@"
```

`config:cache` "đóng băng" giá trị `env()` vào file `bootstrap/cache/config.php`. Nếu chạy lúc **build**, image sẽ chứa cấu hình của máy build (thậm chí secret) và không dùng được cho môi trường khác. Chạy lúc **khởi động container** thì mỗi môi trường có cache đúng của nó. `exec "$@"` để process chính (php-fpm, queue:work…) là PID 1 và nhận được tín hiệu `SIGTERM`.

> 📝 **Thi / phỏng vấn:** Sau `config:cache`, hàm `env()` gọi ngoài thư mục `config/` sẽ trả `null`. Code phải luôn đọc qua `config('...')`.

### Những chỉnh sửa Laravel bắt buộc khi chạy sau ALB

**1. Tin proxy (HTTPS, IP thật):** ALB kết thúc TLS rồi gọi nginx bằng HTTP, kèm header `X-Forwarded-Proto: https`. Không tin proxy thì Laravel sinh URL `http://`, cookie `secure` hỏng, redirect lặp vô hạn.

```php
// bootstrap/app.php (Laravel 11+)
->withMiddleware(function (Middleware $middleware) {
    // ALB/CloudFront nằm trước app; task chỉ nhận traffic từ ALB (SG) nên tin mọi proxy là an toàn
    $middleware->trustProxies(at: '*');
})
```

**2. Log:** `LOG_CHANNEL=stderr`. Mỗi dòng log ra CloudWatch Logs `/ecs/demo-<env>-api`, stream `php/php/<task-id>`. Muốn tìm kiếm dễ bằng Logs Insights, dùng formatter JSON (`LOG_STDERR_FORMATTER=Monolog\Formatter\JsonFormatter`).

**3. File:** `FILESYSTEM_DISK=s3`. Không ghi gì cần giữ vào `storage/app`. Upload lớn thì dùng presigned URL, xem [chương 03](03-du-lieu-cache-search.md#s3-cho-file-upload).

**4. Health check `/up`:** route có sẵn từ Laravel 11. Route này chỉ boot app, **không** kiểm tra DB, như vậy là đúng: DB chậm không nên khiến ALB loại hết task. Kiểm tra DB/Redis riêng bằng alarm.

### Worker, scheduler, migration: cùng image, khác command

| Vai trò | Chạy bằng | `command` | Ghi chú |
|---|---|---|---|
| API | Service `demo-<env>-api` | `php-fpm -F` (mặc định) | Sau ALB, scale theo CPU/request |
| Queue worker | Service `demo-<env>-worker` | `php artisan queue:work sqs --tries=3 --timeout=90 --max-time=3600` | Không có port, không ALB; scale theo số message trong SQS |
| Scheduler | Service `demo-<env>-scheduler`, `desired_count = 1` | `php artisan schedule:work` | **Đúng 1 task.** 2 task là cron chạy 2 lần |
| Migration | `aws ecs run-task` một lần trước deploy | `php artisan migrate --force` | Chi tiết ở [chương CI/CD](05-cicd.md) |

Task definition `demo-<env>-api` có 2 container `essential`. Nếu chạy migration bằng nó, nginx vẫn chạy mãi nên task không bao giờ kết thúc; còn override nginx thành lệnh thoát ngay thì task bị dừng luôn (một container `essential` thoát → **mọi** container trong task bị dừng, kể cả php đang migrate). Vì vậy tạo thêm task definition **`demo-<env>-api-oneoff`**: cùng image `demo-api-php`, cùng env/secrets, nhưng **chỉ có container `php`**. Dùng nó cho migration và mọi lệnh artisan chạy một lần:

```bash
aws ecs run-task \
  --cluster demo-dev-cluster \
  --task-definition demo-dev-api-oneoff \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-aaa,subnet-ccc],securityGroups=[sg-api],assignPublicIp=DISABLED}" \
  --overrides '{"containerOverrides":[{"name":"php","command":["php","artisan","migrate","--force"]}]}' \
  --query 'tasks[0].taskArn' --output text

# Chờ task dừng rồi kiểm tra exit code (0 = thành công)
aws ecs wait tasks-stopped --cluster demo-dev-cluster --tasks <TASK_ARN>
aws ecs describe-tasks --cluster demo-dev-cluster --tasks <TASK_ARN> \
  --query "tasks[0].containers[?name=='php'].exitCode | [0]"
```

> 💡 **Mẹo:** `worker` và `scheduler` cũng dùng task definition 1 container `php` (chỉ khác `command`), nên thực tế bạn có 2 "khuôn": **web** (nginx + php) và **cli** (php). Terraform ở [chương 04](04-terraform.md) tạo cả hai.

**Thay cho `schedule:work`:** dùng **EventBridge Scheduler → ECS RunTask** cho từng lệnh cron (`php artisan reports:daily`). Không có task chạy 24/7, mỗi job có log/retry riêng, nhưng phải khai báo từng lịch trong Terraform thay vì trong `routes/console.php`.

**Dừng nhẹ nhàng:**

- Image `php:*-fpm` chính thức đặt `STOPSIGNAL SIGQUIT`, tín hiệu khiến php-fpm xử lý xong request đang chạy rồi mới thoát.
- `queue:work` (cần extension `pcntl`) nhận `SIGTERM` thì làm xong job hiện tại rồi thoát.
- Đặt `stopTimeout` lớn hơn job dài nhất. Fargate cho tối đa **120 giây**; job dài hơn thì chia nhỏ hoặc dùng Step Functions/AWS Batch.

## Next.js trên ECS

### Dockerfile standalone

`next.config.js`:

```js
/** @type {import('next').NextConfig} */
module.exports = {
  output: "standalone",
};
```

[`frontend/Dockerfile`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/fullstack/frontend/Dockerfile):

```dockerfile
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

FROM node:22-alpine AS build
WORKDIR /app
ARG NEXT_PUBLIC_API_URL
ENV NEXT_PUBLIC_API_URL=$NEXT_PUBLIC_API_URL NEXT_TELEMETRY_DISABLED=1
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run build

FROM node:22-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production PORT=3000 HOSTNAME=0.0.0.0
COPY --from=build --chown=node:node /app/.next/standalone ./
COPY --from=build --chown=node:node /app/.next/static ./.next/static
COPY --from=build --chown=node:node /app/public ./public
USER node
EXPOSE 3000
CMD ["node", "server.js"]
```

`standalone` chỉ gom những file `node_modules` thật sự cần, nên image thường ~150–250 MB thay vì hơn 1 GB. Hai thư mục `.next/static` và `public` **không** được copy tự động, phải copy tay như trên. `HOSTNAME=0.0.0.0` để server nghe trên mọi interface (mặc định có thể chỉ nghe localhost, khiến ALB không gọi được).

Health check: tạo `app/api/health/route.ts` trả `Response.json({ status: "ok" })`, target group dùng `/api/health`.

### Bẫy `NEXT_PUBLIC_*`

Biến `NEXT_PUBLIC_*` được **thay thẳng vào bundle JavaScript lúc `next build`**. Đặt `NEXT_PUBLIC_API_URL` trong task definition **không có tác dụng** với code chạy trên trình duyệt.

| Cách | Làm thế nào | Ưu / nhược |
|---|---|---|
| **Build mỗi môi trường một image** | CI build `demo-fe:<sha>-dev`, `demo-fe:<sha>-prd` với `--build-arg` khác nhau | Đơn giản, phổ biến. Nhược: image prd không phải đúng image đã test ở stg |
| **Cùng origin** | Trình duyệt gọi `/api/...` (đường dẫn tương đối); CloudFront có behavior `/api/*` → ALB host api, hoặc Next.js `rewrites` | Một image cho mọi môi trường. Cần cấu hình CloudFront/rewrites |
| **Runtime config** | Server component đọc `process.env.API_URL` (biến thường, không `NEXT_PUBLIC_`) rồi truyền xuống client qua props/context, hoặc endpoint `/api/config` | Một image. Thêm chút code |

Biến **không** có tiền tố `NEXT_PUBLIC_` chỉ dùng phía server (SSR, route handler) và đọc lúc runtime bình thường. Đặt chúng trong task definition như mọi app khác.

### Cache và file tĩnh

- `/_next/static/*` có hash trong tên file. Tạo CloudFront behavior riêng cho path này, cache policy `CachingOptimized`, TTL dài. Request HTML động dùng `CachingDisabled` + origin request policy `AllViewerExceptHostHeader` (hoặc forward header Host nếu ALB routing theo host).
- **ISR / data cache** của Next.js mặc định lưu trên đĩa của từng task. Nhiều task thì mỗi task có cache riêng, revalidate không đồng bộ. Khi dùng ISR nghiêm túc, cấu hình `cacheHandler` lưu vào Redis/Valkey dùng chung.
- `next/image` tối ưu ảnh trên server, tốn CPU. Ảnh lớn nhiều thì đặt `images.unoptimized` và dùng CloudFront + Lambda@Edge/CloudFront Functions, hoặc dịch vụ ảnh riêng.

## So sánh các stack

Kiến trúc AWS giữ nguyên. Bảng dưới là những chỗ **thay đổi** khi backend không phải Laravel:

| | Laravel (PHP-FPM) | Node.js / NestJS | Python: Django / FastAPI | Java: Spring Boot | Go |
|---|---|---|---|---|---|
| Base image runtime | `php:8.4-fpm-alpine` + `nginx-unprivileged` | `node:22-alpine` | `python:3.13-slim` | `eclipse-temurin:21-jre` | `gcr.io/distroless/static` |
| Process model | nginx → php-fpm (2 container) | 1 process Node (event loop) | gunicorn + worker sync (Django) / uvicorn workers (FastAPI) | 1 JVM, thread pool | 1 binary |
| Lệnh chạy | `php-fpm -F` | `node dist/main.js` | `gunicorn app.wsgi -w 4 -b 0.0.0.0:8000` / `uvicorn main:app --host 0.0.0.0 --workers 2` | `java -jar app.jar` | `/app` |
| Health endpoint | `/up` | tự viết `/health` (`@nestjs/terminus`) | `django-health-check` / route `/health` | `/actuator/health` | tự viết `/healthz` |
| Migration (one-off task) | `php artisan migrate --force` | `npx prisma migrate deploy` / `typeorm migration:run` | `python manage.py migrate` / `alembic upgrade head` | Flyway/Liquibase (**tắt chạy-khi-khởi-động** trên service, chạy riêng) | `migrate -path ./migrations -database $DB_URL up` |
| Worker | `queue:work sqs` | BullMQ (Redis) / `sqs-consumer` | Celery (broker SQS hoặc Redis) | Spring Cloud AWS `@SqsListener` | goroutine poll SQS |
| Cron | `schedule:work` / EventBridge | `node-cron` (1 task) / EventBridge | Celery beat (1 task) / EventBridge | `@Scheduled` + ShedLock / EventBridge | EventBridge → RunTask |
| Lưu ý container | opcache, `config:cache` lúc start | `NODE_OPTIONS=--max-old-space-size` ≈ 75% RAM | Số worker ≈ 2×vCPU+1; đặt `PYTHONUNBUFFERED=1` để log ra ngay | `-XX:MaxRAMPercentage=75`; khởi động chậm → `startPeriod`, health check grace dài | Build `CGO_ENABLED=0` cho distroless |
| Fargate gợi ý (prd, mỗi task) | 0.5–1 vCPU / 1–2 GB | 0.5 vCPU / 1 GB | 0.5–1 vCPU / 1–2 GB | 1 vCPU / 2–4 GB | 0.25–0.5 vCPU / 0.5–1 GB |

Cặp CPU/RAM hợp lệ trên Fargate: 0.25 vCPU (0.5–2 GB), 0.5 vCPU (1–4 GB), 1 vCPU (2–8 GB), 2 vCPU (4–16 GB), 4 vCPU (8–30 GB)…

> 💡 **Mẹo:** Node, Python, Java, Go đều tự nói HTTP, nên task chỉ có **1 container** và target group trỏ thẳng vào cổng của app. Mọi phần còn lại của Phần XI (SG, ALB, Terraform, CI/CD) áp dụng y nguyên, chỉ bỏ container nginx.

## Kiểm tra kết quả

```bash
cd examples/fullstack   # sau khi chép vào dự án thật
docker build -f backend/docker/php/Dockerfile   -t demo-api-php:test backend
docker build -f backend/docker/nginx/Dockerfile -t demo-api-nginx:test backend
docker build --build-arg NEXT_PUBLIC_API_URL=http://localhost:8080 -t demo-fe:test frontend

docker compose up -d
curl -i http://localhost:8080/up          # 200 từ Laravel qua nginx
curl -i http://localhost:3000/api/health  # 200 từ Next.js
docker compose logs -f api-php            # log Laravel in ra stderr
docker image ls | grep demo-              # kích thước image
trivy image demo-api-php:test             # quét lỗ hổng
```

## Dọn dẹp tài nguyên

```bash
docker compose down -v                     # xoá container + volume local
docker image rm demo-api-php:test demo-api-nginx:test demo-fe:test
```

## Ghi nhớ cho kỳ thi

- Container trong cùng task (`awsvpc`) chia sẻ network → gọi nhau qua `localhost`. Đó là mô hình **sidecar**.
- `essential: true` → container dừng thì cả task dừng; `dependsOn` với `HEALTHY` / `START` / `COMPLETE` / `SUCCESS` điều khiển thứ tự khởi động.
- Secret đưa vào container qua khối `secrets` (Secrets Manager / Parameter Store), **task execution role** cần quyền đọc.
- App phải stateless để Auto Scaling hoạt động: session → ElastiCache/DynamoDB, file → S3.
- Log ra stdout/stderr + log driver `awslogs` (hoặc FireLens) → CloudWatch Logs.
- Process một lần (migration, batch) → `RunTask`; định kỳ → **EventBridge Scheduler** → ECS task.

## Câu hỏi ôn tập

**1.** Sau khi chạy `php artisan config:cache` trong Dockerfile, image deploy lên prd vẫn kết nối DB của máy build. Vì sao, và sửa thế nào?

<details>
<summary>Đáp án</summary>

`config:cache` ghi giá trị `env()` lúc chạy lệnh vào `bootstrap/cache/config.php`. Chạy lúc build thì giá trị của môi trường build bị đóng băng trong image, biến môi trường trên ECS bị bỏ qua. Chuyển lệnh sang entrypoint (chạy lúc container khởi động), và không bao giờ copy `.env` vào image.
</details>

**2.** Task API có nginx và php-fpm. Ngay sau deploy, ALB trả 502 khoảng 10 giây rồi hết. Cấu hình nào giúp tránh?

<details>
<summary>Đáp án</summary>

nginx đã nhận request trước khi php-fpm sẵn sàng. Thêm `healthCheck` cho container php và `dependsOn: [{containerName: "php", condition: "HEALTHY"}]` cho nginx. Ngoài ra đặt `healthCheckGracePeriodSeconds` của service và health check của target group hợp lý.
</details>

**3.** Đặt `NEXT_PUBLIC_API_URL=https://api.example.com` trong task definition prd nhưng trình duyệt vẫn gọi `http://localhost:8080`. Giải thích và nêu 2 cách sửa.

<details>
<summary>Đáp án</summary>

Biến `NEXT_PUBLIC_*` được nhúng vào bundle JS lúc `next build`. Image được build với giá trị localhost. Cách sửa: (1) build image cho từng môi trường với `--build-arg`; (2) trình duyệt gọi đường dẫn tương đối `/api` (cùng origin qua CloudFront/rewrites), hoặc đọc cấu hình runtime từ server rồi truyền xuống client.
</details>

**4.** Service scheduler bị scale lên 2 task do ai đó bật Auto Scaling. Hậu quả?

<details>
<summary>Đáp án</summary>

Mỗi task chạy `schedule:work` riêng, nên mọi job cron chạy **2 lần** (gửi email trùng, tính tiền trùng). Scheduler phải cố định `desired_count = 1`, không gắn Auto Scaling; hoặc dùng `->onOneServer()` (cần cache lock dùng chung như Redis); hoặc chuyển sang EventBridge Scheduler.
</details>

**5.** App Spring Boot trên Fargate 2 GB RAM liên tục bị kill với exit code 137. Kiểm tra gì?

<details>
<summary>Đáp án</summary>

Exit 137 = bị OOM kill. JVM dùng heap + metaspace + thread stack + direct memory. Đặt `-XX:MaxRAMPercentage=75` (hoặc thấp hơn) để heap không chiếm hết RAM của task, kiểm tra memory leak, hoặc tăng memory của task. Với Node là `--max-old-space-size`.
</details>
