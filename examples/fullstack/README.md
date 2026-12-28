# examples/fullstack — khung dự án Next.js + Laravel trên ECS

Đây là **khung (scaffolding)** đi kèm [Phần XI — Dự án thực chiến](../../src/11-du-an-thuc-chien/README.md), không phải một app hoàn chỉnh. Thư mục chứa những file **hạ tầng của app** mà dự án Laravel + Next.js nào cũng cần khi lên ECS: Dockerfile, cấu hình nginx/php-fpm, entrypoint, docker compose để chạy local, và task definition mẫu.

Bạn chép các file này vào dự án thật của mình (đã tạo bằng `laravel new` và `create-next-app`).

## Cấu trúc

```
examples/fullstack/
├── docker-compose.yml              # chạy local: fe, api-nginx, api-php, worker, mysql, valkey, opensearch, minio
├── backend/                        # ← đặt vào thư mục gốc dự án Laravel 12
│   ├── .env.example                # các key cấu hình, ghi chú giá trị trên ECS
│   └── docker/
│       ├── entrypoint.sh           # config:cache / route:cache lúc khởi động rồi exec lệnh
│       ├── php/
│       │   ├── Dockerfile          # composer → assets (Vite) → php:8.4-fpm-alpine
│       │   ├── php.ini             # opcache, log ra stderr
│       │   └── www.conf            # pool php-fpm, /ping cho health check
│       └── nginx/
│           ├── Dockerfile          # nginx-unprivileged + public/ của Laravel
│           ├── default.conf        # ECS: fastcgi_pass 127.0.0.1:9000 (cùng task)
│           └── default.local.conf  # compose: fastcgi_pass api-php:9000
├── frontend/                       # ← đặt vào thư mục gốc dự án Next.js
│   └── Dockerfile                  # output: "standalone", build-arg NEXT_PUBLIC_API_URL
└── ecs/
    └── api-taskdef.json            # task definition 2 container (nginx + php), env + secrets
```

Trong monorepo thật, bố cục là:

```
my-app/
├── frontend/   (Next.js)
├── backend/    (Laravel)
├── infra/      (Terraform — xem chương 11-04)
└── .github/workflows/   (CI/CD — xem chương 11-05)
```

## Yêu cầu cho app

| Phần | Cần có |
|---|---|
| Next.js | `next.config.js` có `output: "standalone"`; route `app/api/health/route.ts` trả 200 |
| Laravel | Route `/up` (có sẵn từ Laravel 11, khai báo `health: '/up'` trong `bootstrap/app.php`); `trustProxies(at: '*')`; package `aws/aws-sdk-php` (cho SQS/S3); `league/flysystem-aws-s3-v3` |
| OpenSearch | `opensearch-project/opensearch-php` |

## Chạy local

```bash
cp backend/.env.example backend/.env
docker compose up -d --build
docker compose exec api-php php artisan key:generate
docker compose exec api-php php artisan migrate

# Tạo bucket cho MinIO (một lần)
docker run --rm --network host minio/mc sh -c \
  "mc alias set local http://localhost:9000 minioadmin minioadmin && mc mb -p local/demo-local-uploads"
```

| URL | Dịch vụ |
|---|---|
| http://localhost:3000 | Next.js |
| http://localhost:8080/up | Laravel (qua nginx) |
| http://localhost:9200 | OpenSearch (không bảo mật — chỉ local) |
| http://localhost:9001 | MinIO console (`minioadmin` / `minioadmin`) |

> ⚠️ **Cảnh báo:** `docker-compose.yml` tắt security plugin của OpenSearch và dùng mật khẩu mặc định. Chỉ dùng trên máy local.

## Build image như CI

```bash
# Backend: 2 image từ cùng build context backend/
docker build -f backend/docker/php/Dockerfile   -t demo-api-php:dev   backend
docker build -f backend/docker/nginx/Dockerfile -t demo-api-nginx:dev backend

# Frontend: mỗi môi trường build riêng vì NEXT_PUBLIC_* nằm trong bundle
docker build --build-arg NEXT_PUBLIC_API_URL=https://api.example.com -t demo-fe:dev frontend
```

> 💡 **Mẹo:** Trên máy Apple Silicon, thêm `--platform linux/amd64` (hoặc đặt `cpuArchitecture: ARM64` trong task definition để chạy Graviton).

## Task definition

`ecs/api-taskdef.json` là template, thay các placeholder `<ENV>`, `<ACCOUNT_ID>`, `<GIT_SHA>`, `<APP_KEY_SECRET_ARN>`, `<RDS_MANAGED_SECRET_ARN>`. Trong dự án thật, Terraform tạo revision đầu tiên và CI chỉ thay image (xem [chương CI/CD](../../src/11-du-an-thuc-chien/05-cicd.md)).

Cùng image `demo-api-php` được dùng cho 4 việc, chỉ khác `command`:

| Việc | Service / cách chạy | command |
|---|---|---|
| API | `demo-<env>-api` (nginx + php) | mặc định `php-fpm -F` |
| Queue worker | `demo-<env>-worker` | `php artisan queue:work sqs --tries=3 --timeout=90` |
| Scheduler | `demo-<env>-scheduler` (desired 1) | `php artisan schedule:work` |
| Migration | `aws ecs run-task` một lần với task definition `demo-<env>-api-oneoff` (chỉ container php) | `php artisan migrate --force` |
