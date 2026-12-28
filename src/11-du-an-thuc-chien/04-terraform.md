# Hạ tầng bằng Terraform

> **Mục tiêu:**
> - Tổ chức thư mục `infra/` cho một dự án nhiều service và nhiều môi trường (dev / stg / prd)
> - Biết module nào dùng lại, module nào phải viết mới cho FE + BE + DB + cache + search
> - Hiểu cách Terraform và CI/CD chia nhau quản lý task definition
> - Dựng được môi trường đầu tiên đúng thứ tự: ECR → image → toàn bộ → secret → migrate
>
> **Liên quan chứng chỉ:** SAA, DOP, Terraform Associate
> **Chi phí lab:** dev ≈ 6–9 USD/ngày (OpenSearch + RDS + Valkey + ALB). stg ≈ 300–450 USD/tháng, prd ≈ 900–1.500 USD/tháng (cập nhật: 12/2026)

Code đầy đủ: [`examples/fullstack/infra`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/fullstack/infra). Chương này giải thích **vì sao** code được tổ chức như vậy và trích những đoạn quan trọng. Phần cú pháp HCL cơ bản xem lại [Phần VII](../07-terraform/01-gioi-thieu.md).

## Nguyên tắc chung (mọi stack)

1. **Một "khuôn", nhiều môi trường.** Toàn bộ kiến trúc nằm trong một module ghép (`stack/`). Mỗi môi trường chỉ là một lời gọi module kèm thông số riêng. dev, stg và prd luôn có **cùng kiến trúc**, chỉ khác kích thước. Nhờ vậy lỗi "stg chạy được, prd thì không" hiếm khi xảy ra.
2. **Mỗi môi trường một state** (key riêng trong S3, tốt hơn nữa là mỗi môi trường một AWS account). `terraform destroy` nhầm ở dev không thể chạm vào prd.
3. **Terraform quản lý hạ tầng, CI/CD quản lý phiên bản code.** Terraform tạo service và revision task definition *đầu tiên*. Từ đó trở đi, mỗi lần deploy CI đăng ký revision mới với image mới. Hai bên không giành nhau một thuộc tính.
4. **Không có secret trong code hay state.** Mật khẩu DB do RDS tự sinh. `APP_KEY` thì Terraform chỉ tạo "vỏ" secret, giá trị đặt bằng CLI.
5. **Ma trận cổng nằm một chỗ** (`security.tf`). Đọc một file là biết ai gọi được ai.

## Cấu trúc thư mục

```
infra/
├── modules/          # khối xây dựng: mỗi module = 1 loại tài nguyên, không biết gì về dự án
│   ├── alb/  waf/  ecs-cluster/  ecs-service/
│   ├── rds-mysql/  elasticache/  opensearch/  sqs/  s3-uploads/  cloudfront/
├── stack/            # ghép module thành kiến trúc CỦA DỰ ÁN NÀY
│   ├── main.tf       # network, ecr, alb, waf, cluster
│   ├── security.tf   # SG fe / api / worker (ma trận cổng)
│   ├── data.tf       # RDS, Valkey, OpenSearch, SQS, S3, secret, Parameter Store
│   ├── services.tf   # fe, api, worker, scheduler, api-oneoff
│   ├── cloudfront.tf
│   ├── ci.tf         # quyền bổ sung cho role GitHub Actions
│   └── variables.tf / outputs.tf
└── envs/
    ├── dev/  stg/  prd/
    │   ├── backend.tf    # key = fullstack/<env>/terraform.tfstate
    │   ├── versions.tf   # provider + default_tags Environment=<env>
    │   ├── main.tf       # module "stack" { ... thông số riêng ... }
    │   └── outputs.tf
```

```mermaid
flowchart TB
    subgraph ENVS["envs/ (root module — có state)"]
      D[dev/main.tf]
      S[stg/main.tf]
      P[prd/main.tf]
    end
    D & S & P --> ST[stack/<br/>kiến trúc dự án]

    subgraph REUSE["Dùng lại từ 03-ecs-fargate"]
      NET[network]
      ECR[ecr ×3]
    end
    subgraph NEW["Module mới"]
      ALB[alb] --- WAF[waf]
      CL[ecs-cluster] --- SVC[ecs-service ×4]
      RDS[rds-mysql] --- RED[elasticache]
      OS[opensearch] --- SQS[sqs]
      S3[s3-uploads] --- CF[cloudfront]
    end
    ST --> REUSE
    ST --> NEW
```

> 💡 **Mẹo:** So với [lab 07-06](../07-terraform/06-lab-ecs-full.md) (mỗi `envs/<env>/main.tf` tự gọi từng module), thêm một tầng `stack/` giúp không phải lặp lại khoảng 300 dòng ghép module ở 3 môi trường. Đổi lại thì có thêm một tầng module để đọc. Dự án có từ 2 môi trường và hơn 5 module thì gần như luôn nên có tầng này.

## Module: dùng lại và viết mới

| Module | Nguồn | Vì sao |
|---|---|---|
| `network` | **Dùng lại** 03-ecs-fargate | VPC 2 AZ, public/private, NAT tuỳ chọn: đủ dùng |
| `ecr` | **Dùng lại** 03-ecs-fargate | Gọi 3 lần bằng `for_each` (`demo-fe`, `demo-api-php`, `demo-api-nginx`) |
| `alb` | Mới | Cần **2 target group** + host/path rule + kiểm tra header CloudFront |
| `ecs-service` | Mới | Bản 03 chỉ có 1 container, tự tạo cluster và SG. Bản mới nhận **danh sách container**, có hoặc không ALB, SG truyền từ ngoài vào |
| `ecs-cluster` | Mới | 1 cluster cho 4 service |
| `rds-mysql` | Mới | Bản 03 là PostgreSQL. Bản mới dùng MySQL 8.4, có parameter group, slow log, tuỳ chọn bắt buộc TLS |
| `elasticache` | Mới | Valkey 8, TLS, replica + failover khi `num_cache_clusters ≥ 2` |
| `opensearch` | Mới | Domain trong VPC, access policy theo IAM role |
| `sqs` | Mới | Queue + DLQ + redrive allow policy |
| `s3-uploads` | Mới | Bucket private, CORS cho presigned upload, lifecycle |
| `waf` | Mới | WAFv2 managed rules + rate limit |
| `cloudfront` | Mới (tuỳ chọn) | CloudFront trước FE, cache `/_next/static/*` |

> 📝 **Thi (Terraform Associate):** Module gọi bằng đường dẫn tương đối (`../../../terraform/...`) không có version. Khi nhiều repo dùng chung module, hãy đưa module lên **Git tag** (`source = "git::https://...//modules/network?ref=v1.2.0"`) hoặc một private registry để khoá phiên bản.

## Những đoạn quan trọng

### 1. Ma trận cổng: `stack/security.tf`

```hcl
# Internet ──80/443──> alb-sg
# alb-sg   ──3000───> fe-sg       (Next.js)
# alb-sg   ──8080───> api-sg      (nginx -> php-fpm 127.0.0.1:9000 trong cùng task)
# api-sg, worker-sg ──3306/6379/443──> rds-sg / redis-sg / os-sg
resource "aws_security_group" "api" {
  name   = "${local.name}-api-sg"
  vpc_id = module.network.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "api_from_alb" {
  security_group_id            = aws_security_group.api.id
  referenced_security_group_id = module.alb.security_group_id   # SG tham chiếu SG, không dùng CIDR
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

locals {
  # Ai được vào DB / Valkey / OpenSearch: truyền vào 3 module dữ liệu
  backend_sgs = {
    api    = aws_security_group.api.id
    worker = aws_security_group.worker.id   # worker, scheduler, task migrate dùng chung
  }
}
```

`backend_sgs` là **map với key cố định** (`api`, `worker`) chứ không phải list. Module dữ liệu dùng `for_each = var.allowed_security_group_ids`. Nếu là list các ID chưa biết lúc plan, Terraform báo *"for_each value depends on resource attributes that cannot be determined until apply"*. Với map, key đã biết trước nên plan chạy được ngay lần đầu.

### 2. Một module `ecs-service` cho mọi loại service

Service api có **2 container**. Module nhận danh sách container, mỗi container khai báo kiểu object có thuộc tính `optional`:

```hcl
module "api" {
  source       = "../modules/ecs-service"
  name         = local.name          # demo-dev
  service_name = "api"               # -> service/family demo-dev-api, role demo-dev-api-execution/-task

  containers = [
    {
      name         = "nginx"
      image        = local.image["api-nginx"]
      port         = 8080
      health_check = ["CMD-SHELL", "wget -qO- http://127.0.0.1:8080/up >/dev/null || exit 1"]
      depends_on   = [{ container_name = "php", condition = "HEALTHY" }]   # nginx chờ php-fpm sẵn sàng
    },
    {
      name         = "php"
      image        = local.image["api-php"]
      environment  = local.php_environment   # biến thường
      secrets      = local.php_secrets       # Secrets Manager + Parameter Store
      health_check = ["CMD-SHELL", "SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET cgi-fcgi -bind -connect 127.0.0.1:9000 || exit 1"]
    },
  ]

  load_balancer = {                  # worker/scheduler: bỏ trống (null)
    target_group_arn = module.alb.api_target_group_arn
    container_name   = "nginx"
    container_port   = 8080
  }

  secret_arns        = local.php_secret_arns                 # execution role được GetSecretValue
  ssm_parameter_arns = [local.api_param_arn_all]             # .../parameter/demo/dev/api/*
  task_role_policies = { laravel = data.aws_iam_policy_document.laravel.json }  # S3, SQS, OpenSearch
}
```

Worker và scheduler cũng gọi module này nhưng chỉ có container `php` (khuôn **cli**), khác nhau ở `command` và cách deploy:

| Service | `command` | Thông số đặc biệt | Lý do |
|---|---|---|---|
| worker | `php artisan queue:work sqs --timeout=90 --max-time=3600` | `stop_timeout = 120` | Fargate cho tối đa 120 giây sau SIGTERM, đủ để job đang chạy kịp xong |
| scheduler | `php artisan schedule:work` | `min_healthy = 0`, `max = 100`, không dùng Spot | Không bao giờ có 2 scheduler cùng lúc, nếu không job cron sẽ chạy 2 lần |

### 3. Khuôn "cli" cho migrate: `demo-<env>-api-oneoff`

Migrate không dùng task `demo-<env>-api`. Task đó là khuôn **web**: 2 container `essential`, nginx chờ php ở trạng thái HEALTHY. Khuôn này không hợp với một lệnh chạy một lần rồi thoát (lý do chi tiết ở [chương 02](02-dong-goi-ung-dung.md)). Vì vậy Terraform tạo thêm một task definition **không gắn service nào**:

```hcl
resource "aws_ecs_task_definition" "oneoff" {
  family             = "${local.name}-api-oneoff"
  cpu                = 256
  memory             = 512
  execution_role_arn = module.worker.execution_role_arn   # dùng lại role của worker: cùng quyền
  task_role_arn      = module.worker.task_role_arn
  # ...
  container_definitions = jsonencode([{
    name        = "php"
    image       = local.image["api-php"]
    command     = ["php", "artisan", "about"]     # CI ghi đè: ["php","artisan","migrate","--force"]
    environment = [for k, v in local.php_environment : { name = k, value = v }]
    secrets     = [for k, v in local.php_secrets : { name = k, valueFrom = v }]
    # logConfiguration -> /ecs/demo-dev-api-oneoff
  }])

  lifecycle {
    ignore_changes = [container_definitions]   # CI đăng ký revision mới với image mới
  }
}
```

Tổng cộng có **5 family**: `fe`, `api` (khuôn web), `worker`, `scheduler`, `api-oneoff` (khuôn cli). CI phải cập nhật cả 5 mỗi lần deploy ([chương 05](05-cicd.md)).

### 4. Cấu hình app: Parameter Store + Secrets Manager

Có 3 loại giá trị, đặt ở 3 nơi:

| Loại | Ví dụ | Ai tạo | Đặt ở đâu | Vào container bằng |
|---|---|---|---|---|
| Cố định theo code | `CACHE_STORE=redis`, `QUEUE_CONNECTION=sqs` | Terraform | `environment` của task def | biến thường |
| Lấy từ hạ tầng | `DB_HOST`, `REDIS_HOST`, `SQS_QUEUE`, `OPENSEARCH_HOST` | **Terraform** ghi | Parameter Store `/demo/<env>/api/*` | `secrets` (ARN parameter) |
| Do người quản lý | `MAIL_*`, API key bên thứ ba | **Người** thêm bằng CLI/Console | Parameter Store `/demo/<env>/api/*` (SecureString nếu bí mật) | `secrets` |
| Bí mật | `APP_KEY`, `DB_PASSWORD` | RDS sinh / người đặt | Secrets Manager | `secrets` (ARN secret, có thể `:json-key::`) |

```hcl
# Giá trị lấy từ hạ tầng -> Parameter Store
resource "aws_ssm_parameter" "api" {
  for_each = local.api_params   # { DB_HOST = module.rds.address, REDIS_HOST = ..., ... }
  name     = "/${var.project}/${var.env}/api/${each.key}"
  type     = "String"
  value    = each.value
}

# Parameter do người thêm tay dưới cùng path -> lần apply sau tự vào task definition
data "aws_ssm_parameters_by_path" "api" {
  path            = "/${var.project}/${var.env}/api"
  with_decryption = false   # SecureString không bị giải mã vào state; ECS tự giải mã lúc chạy
}

locals {
  api_param_secrets = merge(
    { for i, n in data.aws_ssm_parameters_by_path.api.names :
        reverse(split("/", n))[0] => data.aws_ssm_parameters_by_path.api.arns[i] },
    { for k, p in aws_ssm_parameter.api : k => p.arn },   # parameter Terraform vừa tạo (lần đầu data source chưa thấy)
  )
}
```

Vì sao không ghi thẳng `DB_HOST` vào `environment`? Cả hai cách đều chạy được. Đưa qua Parameter Store có 3 lợi ích. Thứ nhất, người vận hành xem toàn bộ cấu hình của một môi trường ở một chỗ (`aws ssm get-parameters-by-path --path /demo/prd/api`). Thứ hai, task one-off và lệnh debug đọc được cùng nguồn. Thứ ba, các stack khác (Lambda, script) cũng dùng lại được. Chi tiết về quản lý cấu hình ở [chương Cấu hình & biến môi trường](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md).

```hcl
# APP_KEY: chỉ tạo "vỏ" secret, không có aws_secretsmanager_secret_version -> giá trị không vào state
resource "aws_secretsmanager_secret" "app_key" {
  name                    = "${var.project}/${var.env}/api/app-key"
  recovery_window_in_days = var.protect_data ? 30 : 0
}
```

> ⚠️ **Cảnh báo:** ECS chỉ đọc `secrets` **lúc task khởi động**. Đổi giá trị trong Parameter Store hay Secrets Manager thì task đang chạy **không** thấy. Phải deploy lại (`aws ecs update-service --force-new-deployment` cho cả 4 service), hoặc chạy lại workflow deploy.

### 5. ALB: 2 host, 1 listener

```hcl
# Mặc định -> fe. Thứ tự ưu tiên rule: số nhỏ chạy trước
resource "aws_lb_listener_rule" "api_host" {        # priority 10: api.example.com -> api
  condition { host_header { values = [var.api_domain] } }
  action    { type = "forward", target_group_arn = aws_lb_target_group.api.arn }
}

resource "aws_lb_listener_rule" "api_path" {        # priority 20: /api/*, /up, /sanctum/* -> api
  condition { path_pattern { values = ["/api/*", "/up", "/sanctum/*"] } }
  action    { type = "forward", target_group_arn = aws_lb_target_group.api.arn }
}

resource "aws_lb_listener_rule" "fe_via_cloudfront" {   # priority 30 (chỉ prd): có header bí mật -> fe
  condition { http_header { http_header_name = "X-Origin-Verify", values = [var.origin_verify_secret] } }
  action    { type = "forward", target_group_arn = aws_lb_target_group.fe.arn }
}
```

(Đã rút gọn: mỗi block `condition`/`action` thật phải viết trên nhiều dòng.)

- **Rule path `/api/*`** có hai tác dụng. Một là dev chưa có domain vẫn gọi được API qua `http://<alb-dns>/api/...`. Hai là trình duyệt gọi `https://app.example.com/api/...` **cùng origin** với FE, nên không cần CORS. Đây cũng là một cách tránh bẫy `NEXT_PUBLIC_API_URL`. Hệ quả cần nhớ: route handler `/api/*` của Next.js sẽ không nhận được request đi qua ALB. Health check `/api/health` của FE vẫn chạy được, vì target group gọi thẳng vào task chứ không đi qua listener rule.
- **prd bật CloudFront** (`require_origin_header = true`): action mặc định đổi thành 403. Chỉ request mang header `X-Origin-Verify` đúng (CloudFront thêm vào) mới tới được FE, nên người ngoài không thể vượt qua CloudFront và WAF bằng cách gọi thẳng ALB với host `app.*`.

### 6. Quyền bổ sung cho CI: `stack/ci.tf`

Role `demo-github-actions` ([08-cicd/01](../08-cicd/01-github-actions-oidc.md), code `examples/terraform/04-github-oidc`) đã có quyền push ECR, đăng ký task definition, `UpdateService` và `PassRole` cho role `demo-*-execution` / `demo-*-task`. Dự án này cần thêm 3 quyền, và mỗi môi trường tự gắn phần của mình:

```hcl
statement {
  actions   = ["ecs:RunTask"]
  resources = ["arn:aws:ecs:${var.region}:${local.account_id}:task-definition/${local.name}-api-oneoff:*"]
  condition {                       # chỉ chạy được trong cluster của môi trường này
    test     = "ArnEquals"
    variable = "ecs:cluster"
    values   = [module.cluster.arn]
  }
}
# + ecs:DescribeTasks/StopTask (theo dõi task migrate), logs:GetLogEvents (in log migrate),
#   cloudfront:CreateInvalidation (nếu bật CloudFront)
```

Khi tạo role OIDC, nhớ khai báo:

```hcl
ecr_repository_names = ["demo-fe", "demo-api-php", "demo-api-nginx"]
deploy_subjects      = ["ref:refs/heads/main", "environment:dev", "environment:stg", "environment:prd"]
```

## Khác nhau giữa các môi trường

Toàn bộ khác biệt nằm trong `envs/<env>/main.tf`:

| Thông số | dev | stg | prd |
|---|---|---|---|
| `vpc_cidr` | 10.10.0.0/16 | 10.20.0.0/16 | 10.30.0.0/16 (không trùng nhau, để sau này peering/TGW được) |
| NAT | không (`tasks_in_public_subnets = true`) | 1 NAT | 1 NAT mỗi AZ |
| Domain / HTTPS | chưa (dùng DNS của ALB) | `*.stg.example.com` | `app.` / `api.` / `origin-app.` |
| WAF / CloudFront | không / không | có / không | có / có |
| `use_fargate_spot` | true | false | false |
| fe · api · worker (vCPU/GB, min–max) | 0.25/0.5 · 0.5/1 · 0.25/0.5, đều 1 | 0.25/0.5 1–2 · 0.5/1 **2–3** · 1–2 | 0.5/1 2–6 · **1/2 2–10** · 0.5/1 2–6 |
| RDS | db.t4g.micro, Single-AZ, backup 1 ngày | db.t4g.small, backup 7 ngày, TLS | db.m7g.large **Multi-AZ**, backup 14 ngày, TLS |
| Valkey | t4g.micro × 1 | t4g.small × 1 | m7g.large × 2 (failover) |
| OpenSearch | t3.small × 1, 10 GB | t3.medium × 1 | m7g.large × 2 (2 AZ), 50 GB |
| `protect_data` | false: destroy sạch | true | true: deletion protection, final snapshot |
| `create_ecr` | **true** (tạo 3 repo) | false (dùng chung) | false |
| Container Insights / log retention | tắt / 14 ngày | tắt / 14 ngày | enhanced / 90 ngày |

> 💡 **Mẹo:** Đây là sơ đồ "1 account, 3 môi trường" cho dễ học. Production thật nên tách **mỗi môi trường một account** (Organizations + Identity Center, xem [10-02](../10-nang-cao/02-multi-account.md)). Code không cần đổi: chỉ cần mỗi `envs/<env>` có backend và provider trỏ sang account riêng. ECR khi đó đặt ở một account "shared" và cấp quyền pull cho các account kia (repository policy), hoặc bật ECR replication.

## Thứ tự apply lần đầu

Service ECS cần image có sẵn, còn ECR thì phải tạo bằng Terraform. Vì thế lần đầu phải chạy theo đúng thứ tự:

```mermaid
flowchart LR
    A[0. bootstrap backend<br/>+ role OIDC<br/>+ SLR OpenSearch] --> B[1. apply -target<br/>module.stack.module.ecr]
    B --> C[2. push 3 image<br/>tag bootstrap]
    C --> D[3. apply toàn bộ<br/>~15–25 phút<br/>OpenSearch lâu nhất]
    D --> E[4. put-secret-value<br/>APP_KEY]
    E --> F[5. chép output →<br/>GitHub env vars]
    F --> G[6. workflow Deploy<br/>migrate + deploy]
```

```bash
cd infra/envs/dev
terraform init

# 1. ECR trước
terraform apply -target='module.stack.module.ecr'

# 2. Image đầu tiên, tag "bootstrap" (ECR IMMUTABLE: tag này chỉ push được 1 lần)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REG=$ACCOUNT.dkr.ecr.ap-northeast-1.amazonaws.com
aws ecr get-login-password | docker login --username AWS --password-stdin $REG

docker buildx build --platform linux/amd64 -f ../../../backend/docker/php/Dockerfile \
  -t $REG/demo-api-php:bootstrap --push ../../../backend
docker buildx build --platform linux/amd64 -f ../../../backend/docker/nginx/Dockerfile \
  -t $REG/demo-api-nginx:bootstrap --push ../../../backend
docker buildx build --platform linux/amd64 \
  --build-arg NEXT_PUBLIC_API_URL=/ -t $REG/demo-fe:bootstrap --push ../../../frontend

# 3. Toàn bộ
terraform apply

# 4. APP_KEY (task php không khởi động được khi secret chưa có giá trị)
aws secretsmanager put-secret-value --secret-id demo/dev/api/app-key \
  --secret-string "base64:$(openssl rand -base64 32)"

# 5. Biến cho GitHub Environment "dev"
terraform output -json github_environment_variables
```

Đến bước 4, service api/worker/scheduler sẽ báo lỗi `ResourceInitializationError: unable to pull secrets` cho tới khi secret có giá trị. Đó là lỗi bình thường: ECS tự thử lại. Sau bước 6 (CI chạy migrate rồi deploy image thật), mọi service sẽ chuyển sang trạng thái chạy ổn định.

> 💡 **Mẹo:** Muốn bỏ bước push tay, cho workflow Deploy chạy **trước** `terraform apply` toàn bộ: job build chỉ cần ECR (đã có sau bước 1). Job deploy sẽ lỗi ở bước tìm task definition, nhưng image đã có. Sau đó đổi `bootstrap_image_tag` thành SHA vừa build rồi `apply`.

### Kiểm tra kết quả

```bash
terraform output app_url api_url
curl -s "$(terraform output -raw api_url)/up"           # 200 từ Laravel
aws ecs describe-services --cluster demo-dev-cluster \
  --services demo-dev-fe demo-dev-api demo-dev-worker demo-dev-scheduler \
  --query 'services[].[serviceName,runningCount,desiredCount,deployments[0].rolloutState]' --output table
aws ssm get-parameters-by-path --path /demo/dev/api --query 'Parameters[].[Name,Value]' --output table
```

## Stack khác thì đổi gì?

Kiến trúc AWS và gần như toàn bộ `infra/` **giữ nguyên**. Thứ thay đổi là phần `containers` trong `services.tf` và vài biến:

| Thành phần | Laravel (sách) | Node.js (NestJS/Express) | Python (Django/FastAPI) | Java (Spring Boot) | Go |
|---|---|---|---|---|---|
| Container trong task api | 2: nginx + php-fpm | 1: node | 1: gunicorn/uvicorn | 1: JVM | 1: binary |
| Cổng target group api | 8080 (nginx) | 3000 | 8000 | 8080 | 8080 |
| Health check path | `/up` | `/health` | `/health` | `/actuator/health` | `/healthz` |
| Worker command | `php artisan queue:work sqs` | `node dist/worker.js` (BullMQ/SQS consumer) | `celery -A app worker` | cùng jar, profile `worker` | `./app worker` |
| Scheduler | `schedule:work` (1 task) | node-cron trong 1 task, hoặc **EventBridge Scheduler → run-task** | celery beat (1 task) | `@Scheduled` + ShedLock | EventBridge Scheduler → run-task |
| Migrate (task oneoff) | `php artisan migrate --force` | `npx prisma migrate deploy` / `typeorm migration:run` | `python manage.py migrate` / `alembic upgrade head` | Flyway/Liquibase lúc khởi động, hoặc task riêng | `migrate -path ... up` |
| CPU/memory gợi ý | 0.5 vCPU / 1 GB | 0.25–0.5 / 0.5–1 GB | 0.5 / 1 GB | **1 / 2 GB** (JVM cần heap) | 0.25 / 0.5 GB |
| `stop_timeout` | 120 (worker) | 30–60 | 60–120 (celery warm shutdown) | 30–60 | 30 |

> 💡 **Mẹo:** Với stack chỉ có 1 container, có thể quay lại dùng thẳng module `ecs-service` của [03-ecs-fargate](../07-terraform/06-lab-ecs-full.md) cho api. Khi đó task migrate dùng lại luôn task definition của api (chỉ có 1 container, task tự dừng khi lệnh migrate kết thúc), không cần family `oneoff` riêng.

## Dọn dẹp tài nguyên

```bash
# dev (protect_data = false) — xoá được ngay
cd infra/envs/dev && terraform destroy

# stg/prd: tắt bảo vệ trước
#   protect_data = false  ->  terraform apply  ->  terraform destroy
```

Thứ tự: destroy **stg/prd trước, dev sau cùng**, vì dev là nơi tạo ECR mà stg/prd đọc qua data source. Kiểm tra lại các tài nguyên Terraform không quản lý: log group do ECS Exec tạo, snapshot RDS `demo-<env>-mysql-final`, và secret đang trong thời gian chờ xoá (`aws secretsmanager list-secrets --include-planned-deletion`).

## Ghi nhớ cho kỳ thi

- `for_each` cần **key biết trước lúc plan**. Dùng map key tĩnh thay vì `toset(list_of_ids)` khi ID là output của resource khác.
- `lifecycle { ignore_changes = [task_definition, desired_count] }` là cách chuẩn để Terraform và CI/CD (cùng Auto Scaling) cùng quản lý một service mà không giành nhau.
- `-target` chỉ dùng cho bootstrap hoặc sự cố, không dùng hằng ngày, vì plan sẽ không còn phản ánh toàn bộ hệ thống.
- Biến `sensitive = true` không được dùng trong `count`/`for_each`. Hãy tách thành một biến bool riêng (như `require_origin_header`).
- Secret trong Terraform: `manage_master_user_password` (RDS tự quản), chỉ tạo "vỏ" `aws_secretsmanager_secret`, hoặc dùng `ephemeral` / thuộc tính write-only (`*_wo`) để giá trị không vào state.

## Câu hỏi ôn tập

**1.** Vì sao `allowed_security_group_ids` của module `rds-mysql` có kiểu `map(string)` thay vì `list(string)`?

<details><summary>Đáp án</summary>

Module dùng `for_each` để tạo mỗi ingress rule một resource. Các SG ID chỉ có sau khi apply. Nếu truyền list, `toset(list)` sẽ có phần tử *unknown* lúc plan, và Terraform không xác định được tập key, nên báo lỗi ở lần apply đầu. Map có key tĩnh (`api`, `worker`) cho phép plan biết trước số lượng và địa chỉ resource (`...ingress_rule.db["api"]`), dù value chưa biết.
</details>

**2.** Sửa `memory` của service api từ 1024 lên 2048 trong Terraform rồi `apply` xong, nhưng task vẫn chạy 1 GB. Vì sao, và làm sao để có hiệu lực?

<details><summary>Đáp án</summary>

Terraform đã tạo revision task definition mới với 2048, nhưng service có `ignore_changes = [task_definition]` nên vẫn trỏ revision cũ. Lần deploy kế tiếp, CI lấy **revision mới nhất** của family (chính là bản 2048), thay image rồi đăng ký và cập nhật service, nên thay đổi có hiệu lực. Muốn áp dụng ngay thì chạy workflow deploy lại với SHA hiện tại, hoặc `aws ecs update-service --task-definition demo-dev-api` (không ghi revision = lấy mới nhất). Cách này chỉ đúng khi revision mới nhất có image đúng bản đang chạy.
</details>

**3.** Vì sao migrate không chạy bằng task definition `demo-<env>-api` kèm override command?

<details><summary>Đáp án</summary>

Task api là khuôn web: 2 container `essential` (nginx, php), nginx `dependsOn` php HEALTHY, và health check của php gọi php-fpm. Override command của php thành `migrate` thì php-fpm không chạy, nên health check thất bại. Hệ quả: nginx không bao giờ khởi động, php có thể bị đánh dấu UNHEALTHY giữa một lần migrate dài, và phải lọc exit code theo tên container. Còn override nginx để nó thoát thì cả task dừng ngay, vì một container essential thoát kéo cả task dừng theo. Task definition riêng `api-oneoff` chỉ có container php, không có health check: task kết thúc đúng lúc lệnh kết thúc, và `containers[0].exitCode` chính là kết quả migrate.
</details>

**4.** Môi trường dev không có NAT Gateway. Task ECS đặt ở subnet nào, và vì sao vẫn kết nối được RDS trong private subnet?

<details><summary>Đáp án</summary>

Task đặt ở **public subnet** với `assign_public_ip = true`, để có đường ra internet qua Internet Gateway (pull ECR, gọi Secrets Manager, SQS, S3). RDS nằm ở private subnet nhưng cùng VPC, mà route `local` cho phép mọi subnet trong VPC thấy nhau. Kết nối được cho phép vì rds-sg có rule nhận từ api-sg và worker-sg. Task có IP public nhưng SG không có inbound nào ngoài từ ALB, nên vẫn không bị gọi trực tiếp từ internet.
</details>

**5.** Thêm parameter `/demo/dev/api/MAIL_HOST` bằng CLI. Phải làm gì để container api đọc được biến `MAIL_HOST`?

<details><summary>Đáp án</summary>

Chạy `terraform apply` cho dev. Data source `aws_ssm_parameters_by_path` sẽ thấy parameter mới, đưa `MAIL_HOST` vào khối `secrets` và tạo revision task definition mới (execution role đã có quyền `.../parameter/demo/dev/api/*`). Sau đó deploy lại: workflow Deploy lấy revision mới nhất, hoặc `update-service --force-new-deployment` sau khi service đã trỏ revision mới. Nếu chỉ đổi **giá trị** của một parameter đã có trong task definition thì không cần apply, chỉ cần `--force-new-deployment` cho task khởi động lại và đọc giá trị mới.
</details>
