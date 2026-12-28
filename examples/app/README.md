# demo-web — app mẫu

App Node.js 22 + Express dùng xuyên suốt sách (EC2, ECS, CI/CD).

| Endpoint | Trả về |
|---|---|
| `GET /` | Trang HTML: hostname, `APP_VERSION`, `APP_ENV` |
| `GET /health` | `{"status":"ok"}` (HTTP 200) — dùng cho ALB / ECS health check |

| Biến môi trường | Mặc định | Ý nghĩa |
|---|---|---|
| `PORT` | `3000` | Cổng lắng nghe |
| `APP_VERSION` | `v1` | Phiên bản hiển thị (đổi để thấy rolling deploy) |
| `APP_ENV` | `local` | Tên môi trường (dev / stg / prd) |

## Chạy trực tiếp

```bash
npm install
npm start                      # http://localhost:3000
APP_VERSION=v2 APP_ENV=dev npm start
```

## Chạy bằng Docker

```bash
docker build -t demo-web:v1 .
docker run --rm -p 3000:3000 -e APP_ENV=docker demo-web:v1
curl http://localhost:3000/health

# Máy Mac Apple Silicon build image để chạy trên Fargate x86_64:
docker buildx build --platform linux/amd64 -t demo-web:v1 .
```
