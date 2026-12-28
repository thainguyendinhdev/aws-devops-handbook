# Docker cho người làm AWS

> **Mục tiêu:**
> - Hiểu image, container, layer, registry ở mức đủ để deploy lên ECS
> - Viết Dockerfile **multi-stage**, nhỏ gọn, chạy user non-root, tận dụng layer cache
> - Tránh lỗi kinh điển khi build trên Mac Apple Silicon rồi chạy trên Fargate x86_64 (`exec format error`)
> - Dùng **docker compose** để chạy app + DB local giống môi trường AWS
>
> **Liên quan chứng chỉ:** DVA, DOP, SAA (ở mức khái niệm)
> **Chi phí lab:** 0 USD (chạy local)

## Khái niệm

| Khái niệm | Giải thích | Tương đương EC2 |
|---|---|---|
| **Image** | Gói chỉ-đọc chứa OS tối thiểu + runtime + code + dependency | AMI |
| **Layer** | Mỗi lệnh `RUN`/`COPY`/`ADD` tạo một layer; layer được cache và chia sẻ giữa các image | Snapshot tăng dần |
| **Container** | Một process chạy từ image, có filesystem/mạng cô lập | Instance |
| **Registry** | Kho chứa image: Docker Hub, **Amazon ECR**, GHCR | Kho AMI |
| **Tag** | Nhãn phiên bản: `demo-web:v1`, `demo-web:3f2a1c9` | Version |
| **Digest** | Mã SHA256 duy nhất, bất biến của image: `demo-web@sha256:…` | AMI ID |

Vì sao container hợp với AWS:

- **Đóng gói một lần, chạy mọi nơi**: laptop, CI, ECS, EKS, Lambda (container image), App Runner.
- Khởi động trong vài giây (so với vài phút của EC2 + user data).
- Mỗi deploy = một image bất biến → rollback chỉ là trỏ về tag cũ.

## Sơ đồ

```mermaid
flowchart LR
    DF["Dockerfile"] -->|docker build| IMG["Image demo-web:v1<br/>layer 1: node:22-alpine<br/>layer 2: node_modules<br/>layer 3: src/"]
    IMG -->|docker push| ECR[("Amazon ECR<br/>demo-web")]
    IMG -->|docker run| LOCAL["Container trên laptop<br/>:3000"]
    ECR -->|pull| ECS["ECS Fargate task"]
    ECR -->|pull| EC2["EC2 + Docker"]
    ECR -->|pull| LAMBDA["Lambda (container image)"]
```

### Multi-stage build

```mermaid
flowchart LR
    subgraph S1["Stage 1: deps (bị bỏ đi)"]
        A["node:22-alpine"] --> B["COPY package*.json"] --> C["RUN npm install --omit=dev"]
    end
    subgraph S2["Stage 2: runtime (image cuối)"]
        D["node:22-alpine"] --> E["COPY --from=deps node_modules"] --> F["COPY src/"] --> G["USER node<br/>CMD node src/server.js"]
    end
    C -.chỉ copy kết quả.-> E
```

Image cuối không chứa cache npm, compiler, file tạm của stage build → nhỏ hơn và ít lỗ hổng hơn.

## Thực hành

### Cài Docker

| Hệ điều hành | Cách cài |
|---|---|
| macOS | Docker Desktop, OrbStack hoặc Colima (`brew install colima docker && colima start`) |
| Windows | Docker Desktop + WSL2 |
| Linux / EC2 AL2023 | `sudo dnf install -y docker && sudo systemctl enable --now docker && sudo usermod -aG docker ec2-user` |

```bash
docker version
docker run --rm hello-world
```

### Dockerfile của app mẫu

File đầy đủ: [`examples/app/Dockerfile`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/app/Dockerfile)

```dockerfile
# syntax=docker/dockerfile:1

# ---- Stage 1: install production dependencies ----
FROM node:22-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm install --omit=dev --no-audit --no-fund

# ---- Stage 2: runtime image ----
FROM node:22-alpine AS runtime
ENV NODE_ENV=production \
    PORT=3000
WORKDIR /app

# Image node:alpine already has the non-root user "node" (uid 1000)
COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json ./
COPY --chown=node:node src ./src

USER node
EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT}/health" || exit 1

CMD ["node", "src/server.js"]
```

Giải thích từng quyết định:

| Dòng | Vì sao |
|---|---|
| `FROM node:22-alpine` | Alpine ~50 MB thay vì ~400 MB của `node:22`. Nếu cần glibc (một số native module) dùng `node:22-slim` |
| `COPY package*.json` **trước** `COPY src` | Code đổi thường xuyên, dependency ít đổi → layer `npm install` được cache, build lại chỉ vài giây |
| `npm install --omit=dev` | Không đưa devDependencies (jest, eslint…) vào production. Có `package-lock.json` thì dùng `npm ci --omit=dev` để build tái lập được |
| `USER node` | Không chạy bằng root — container bị chiếm cũng khó leo thang |
| `EXPOSE 3000` | Tài liệu hoá port (ECS vẫn cần khai báo `portMappings` riêng) |
| `HEALTHCHECK` | Docker/ECS biết container còn sống. Dùng `wget` vì alpine có sẵn, không cần cài `curl` |
| `CMD ["node", …]` dạng JSON | Node là PID 1 và **nhận SIGTERM** trực tiếp — ECS gửi SIGTERM khi stop task. Dạng shell (`CMD node src/server.js`) chạy qua `/bin/sh` và có thể nuốt tín hiệu |

`.dockerignore` — loại file không cần khỏi *build context* (build nhanh hơn, không lộ secret):

```text
node_modules
npm-debug.log
.git
.gitignore
.env
Dockerfile
.dockerignore
README.md
```

### Build, chạy, debug

```bash
cd examples/app

docker build -t demo-web:v1 .
docker images demo-web                 # xem kích thước (~60 MB)
docker history demo-web:v1             # xem từng layer

docker run -d --name web -p 3000:3000 -e APP_ENV=docker -e APP_VERSION=v1 demo-web:v1
curl http://localhost:3000/health
docker ps                              # cột STATUS có "(healthy)" sau ~10–30 giây
docker logs -f web
docker exec -it web sh                 # vào trong container
docker stop web && docker rm web       # stop gửi SIGTERM, chờ 10s rồi SIGKILL
```

### ⚠️ Apple Silicon (M1/M2/M3/M4) và Fargate

Mac Apple Silicon build image **`linux/arm64`** mặc định. Đẩy image đó lên task Fargate cấu hình `X86_64` sẽ lỗi:

```text
exec /usr/local/bin/docker-entrypoint.sh: exec format error
```

Hai cách xử lý:

```bash
# Cách 1: build cho x86_64 (chạy qua giả lập QEMU, chậm hơn)
docker buildx build --platform linux/amd64 -t demo-web:v1 .

# Cách 2: build multi-arch, đẩy thẳng lên registry (cần --push vì image multi-arch không load vào local được)
docker buildx create --use --name multi 2>/dev/null || docker buildx use multi
docker buildx build --platform linux/amd64,linux/arm64 \
  -t <account>.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1 --push .

# Kiểm tra kiến trúc của image
docker image inspect demo-web:v1 --format '{{.Os}}/{{.Architecture}}'
```

> 💡 **Mẹo:** Hoặc chọn luôn **ARM64 (Graviton)** cho Fargate (`runtimePlatform.cpuArchitecture = ARM64`): rẻ hơn ~20%, build native trên Mac nhanh. Chỉ cần CI cũng build arm64 (GitHub Actions có runner `ubuntu-24.04-arm`).

### Best practices tóm tắt

| Nên | Không nên |
|---|---|
| Base image chính thức, có tag cụ thể (`node:22-alpine`) hoặc pin digest | `FROM node:latest` |
| Multi-stage, image cuối chỉ chứa thứ cần chạy | Đưa compiler, cache, source test vào image |
| Sắp lệnh từ ít thay đổi → hay thay đổi | `COPY . .` ở đầu rồi mới `npm install` |
| Gộp `RUN` liên quan, xoá cache cùng lệnh | Mỗi lệnh `apt-get` một layer |
| Chạy non-root, filesystem read-only nếu được | Chạy root |
| Cấu hình qua **biến môi trường**, secret inject lúc runtime | Bake `.env`, mật khẩu vào image |
| Log ra **stdout/stderr** (ECS đẩy lên CloudWatch) | Ghi log vào file trong container |
| Xử lý SIGTERM để tắt gọn | Bỏ qua tín hiệu → bị SIGKILL sau timeout |
| Tag image bằng **git SHA** (bất biến) | Chỉ dùng `latest` trong production |
| Quét lỗ hổng (`docker scout`, Trivy, ECR scan) | Không bao giờ quét |

### docker compose cho môi trường local

`compose.yaml` mô phỏng ECS task + RDS MySQL:

```yaml
services:
  web:
    build: ./examples/app
    # platform: linux/amd64     # bỏ comment nếu muốn giống Fargate X86_64
    ports:
      - "3000:3000"
    environment:
      APP_ENV: local
      APP_VERSION: dev
      DB_HOST: db
      DB_USER: app
      DB_PASSWORD: app_password
    depends_on:
      db:
        condition: service_healthy

  db:
    image: mysql:8.4
    environment:
      MYSQL_ROOT_PASSWORD: root
      MYSQL_DATABASE: demo
      MYSQL_USER: app
      MYSQL_PASSWORD: app_password
    ports:
      - "3306:3306"
    volumes:
      - db-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "localhost", "-proot"]
      interval: 5s
      retries: 20

volumes:
  db-data:
```

```bash
docker compose up -d --build
docker compose ps
docker compose logs -f web
docker compose down -v        # -v xoá luôn volume DB
```

> 💡 **Mẹo:** Mỗi `service` trong compose gần giống một **container definition** trong ECS task definition; `environment` ↔ `environment`, `ports` ↔ `portMappings`, `healthcheck` ↔ `healthCheck`. Ở AWS, DB không chạy trong container mà dùng **RDS**.

## Kiểm tra kết quả

```bash
docker run --rm -d --name web -p 3000:3000 demo-web:v1
sleep 15
docker inspect --format '{{.State.Health.Status}}' web     # healthy
docker exec web whoami                                      # node (không phải root)
docker stop web
```

## Dọn dẹp tài nguyên

```bash
docker compose down -v
docker rmi demo-web:v1
docker builder prune -f          # xoá build cache
docker system df                 # xem dung lượng Docker đang chiếm
```

## Ghi nhớ cho kỳ thi

- 📝 Kho image private của AWS là **ECR**; ECS/EKS/Lambda đều pull từ ECR được.
- 📝 Lambda hỗ trợ **container image** tới 10 GB (phải implement Lambda Runtime API hoặc dùng base image AWS).
- 📝 Container nên **stateless**: dữ liệu bền vững để ở RDS/DynamoDB/S3/EFS, không ở filesystem container.
- 📝 Log container ghi ra stdout → ECS log driver `awslogs` đẩy lên CloudWatch Logs.
- 📝 Kiến trúc CPU của image phải khớp với `runtimePlatform` của task (X86_64 / ARM64).

## Câu hỏi ôn tập

**1.** Vì sao nên `COPY package*.json` và `npm install` trước khi `COPY src`?

<details><summary>Đáp án</summary>

Docker cache theo layer: nếu file đầu vào của một bước không đổi thì dùng lại layer cũ. Dependency ít thay đổi hơn code, nên tách riêng giúp mỗi lần sửa code chỉ build lại layer `src` (vài giây) thay vì cài lại toàn bộ `node_modules`.
</details>

**2.** Task Fargate dừng ngay với log `exec format error`. Nguyên nhân và cách sửa?

<details><summary>Đáp án</summary>

Image build cho kiến trúc khác với task (thường là build `arm64` trên Mac Apple Silicon, task chạy `X86_64`). Sửa: build `docker buildx build --platform linux/amd64`, build multi-arch, hoặc đổi task sang `cpuArchitecture: ARM64`.
</details>

**3.** Khi ECS stop task, app bị cắt ngang request đang xử lý. Cần làm gì trong image?

<details><summary>Đáp án</summary>

Dùng `CMD` dạng exec (JSON array) để app là PID 1 nhận SIGTERM, trong app bắt SIGTERM để ngừng nhận request mới và hoàn thành request đang chạy (như `server.close()` trong app mẫu). Đặt `stopTimeout` của container và deregistration delay của target group đủ dài.
</details>

**4.** Lợi ích chính của multi-stage build?

<details><summary>Đáp án</summary>

Image cuối chỉ chứa runtime + artifact cần chạy, không có compiler, cache, devDependencies → nhỏ hơn (pull nhanh, task khởi động nhanh), ít lỗ hổng hơn, không lộ source/công cụ build.
</details>
