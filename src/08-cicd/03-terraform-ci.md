# Terraform trong CI (plan/apply)

> **Mục tiêu:**
> - Chạy `terraform plan` tự động trên mỗi Pull Request và comment kết quả vào PR
> - `terraform apply` chỉ khi merge vào `main`, có người duyệt, và apply **đúng plan đã duyệt**
> - Kiểm tra chất lượng: `fmt`, `validate`, `tflint`, `trivy`
> - Tách quyền: role **plan** chỉ đọc, role **apply** có quyền ghi và chỉ environment `prd` dùng được
>
> **Liên quan chứng chỉ:** DOP, (HashiCorp Terraform Associate)
> **Chi phí lab:** 0 USD cho pipeline; chi phí là hạ tầng mà Terraform tạo ra

## Khái niệm

### Vì sao không chạy `terraform apply` trên máy cá nhân

| Chạy trên máy dev | Chạy trong CI |
|---|---|
| Mỗi người một phiên bản Terraform/provider | Phiên bản cố định trong workflow + `.terraform.lock.hcl` |
| Cần credential admin trên laptop | Credential tạm thời qua OIDC, chỉ trong job |
| Không ai review thay đổi hạ tầng | Plan hiện trong PR, review như review code |
| Dễ apply từ branch chưa merge → state lệch với `main` | Chỉ apply từ `main` |
| Không có lịch sử ai apply gì | Log Actions + CloudTrail |

### Luồng GitOps cho hạ tầng

1. Developer sửa `.tf` trên branch → mở PR.
2. CI chạy **lint** + **plan** (role chỉ đọc) → comment plan vào PR.
3. Reviewer đọc code **và** plan (`+ create`, `~ update`, `- destroy`, `-/+ replace`).
4. Merge → CI chạy **plan** lại trên `main`, lưu file `tfplan` làm artifact.
5. Job **apply** (environment `prd`) dừng chờ duyệt → người duyệt xem plan trong Summary → Approve.
6. Apply **đúng file `tfplan`** đó. Nếu state thay đổi giữa chừng (ai đó apply khác), Terraform báo plan *stale* và từ chối — an toàn.

### Các công cụ kiểm tra

| Công cụ | Bắt được gì | Ví dụ |
|---|---|---|
| `terraform fmt -check` | Format không chuẩn | Thụt lề sai, `=` không thẳng hàng |
| `terraform validate` | Lỗi cú pháp, tham chiếu sai, thiếu argument bắt buộc | `aws_instance.web.idd` |
| **tflint** | Lỗi logic theo provider, best practice | Instance type không tồn tại `t3.mirco`, biến khai báo không dùng |
| **trivy config** (trước đây là tfsec) | Cấu hình bảo mật kém | S3 public, SG mở `0.0.0.0/0` port 22, RDS không mã hoá |
| (tuỳ chọn) **checkov**, **terraform test** | Policy, unit test module | Xem [chương 7.8](../07-terraform/08-nang-cao.md) |

## Sơ đồ

```mermaid
flowchart TD
    PR[Pull Request<br/>sửa terraform/**] --> L1[lint<br/>fmt · validate · tflint · trivy]
    L1 --> P1[plan-pr<br/>role: terraform-plan<br/>chỉ đọc]
    P1 --> C[💬 Comment plan vào PR]
    C --> RV{Review code + plan}
    RV -->|Merge| M[push main]
    M --> L2[lint]
    L2 --> P2[plan-main<br/>lưu tfplan artifact]
    P2 -->|có thay đổi| AP{environment: prd<br/>Required reviewers}
    P2 -->|No changes| END([Kết thúc])
    AP -->|Approve| A[apply tfplan<br/>role: terraform-apply]
    A --> S[(S3 state<br/>+ .tflock)]
```

## Thực hành

### Bước 1 — Tạo 2 role plan/apply

Bật phần tuỳ chọn trong [`examples/terraform/04-github-oidc`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/04-github-oidc):

```hcl
# terraform.tfvars
github_owner           = "thainguyendinhdev"
github_repo            = "demo-infra"
create_terraform_roles = true
tf_state_bucket        = "demo-tfstate-123456789012"   # bucket từ 00-bootstrap-backend
```

```bash
terraform apply
terraform output terraform_plan_role_arn
terraform output terraform_apply_role_arn
```

Trust policy của hai role khác nhau ở `sub`:

| Role | `sub` được phép | Quyền |
|---|---|---|
| `demo-github-terraform-plan` | `repo:…:pull_request`, `repo:…:ref:refs/heads/main` | `ReadOnlyAccess` + đọc state + ghi/xoá `*.tflock` |
| `demo-github-terraform-apply` | `repo:…:environment:prd` | `AdministratorAccess` (lab) → thu hẹp ở production |

> 💡 **Vì sao plan cần ghi S3?** Với S3 native locking (`use_lockfile = true`, Terraform ≥ 1.10), `plan` tạo file `terraform.tfstate.tflock` để khoá state rồi xoá đi. Nếu không muốn cấp quyền ghi, chạy `terraform plan -lock=false` cho PR (chấp nhận rủi ro đọc state đang được ghi).

> ⚠️ **Cảnh báo:** `ReadOnlyAccess` vẫn đọc được nhiều thứ (ví dụ nội dung S3 object). Plan có thể cần đọc giá trị secret (data source `aws_secretsmanager_secret_version`) → khi đó plan role cần thêm quyền và **plan output có thể lộ secret** trong comment PR. Đánh dấu output nhạy cảm bằng `sensitive = true`.

### Bước 2 — Cấu hình GitHub

- **Repository variables:** `AWS_REGION`, `TF_DIR` (ví dụ `terraform/envs/prd`), `TF_PLAN_ROLE_ARN`.
- **Environment `prd`:** Required reviewers + chỉ branch `main`; variable `TF_APPLY_ROLE_ARN`.
- **Branch protection** cho `main`: *Require a pull request*, *Require status checks: lint, plan-pr*.

### Bước 3 — Thêm workflow

```bash
cp examples/cicd/terraform.yml .github/workflows/terraform.yml
```

Toàn bộ file: [`examples/cicd/terraform.yml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cicd/terraform.yml). Các điểm chính:

**Lint**

```yaml
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: "1.10.5"
      - run: terraform fmt -check -recursive -diff
      - working-directory: ${{ env.TF_DIR }}
        run: |
          terraform init -backend=false     # không cần credential
          terraform validate -no-color
      - uses: terraform-linters/setup-tflint@v4
      - working-directory: ${{ env.TF_DIR }}
        run: |
          tflint --init
          tflint --recursive --format compact
      - run: |
          docker run --rm -v "$PWD:/src" aquasec/trivy:latest config \
            --severity HIGH,CRITICAL --exit-code 1 /src/${{ env.TF_DIR }}
```

File cấu hình tflint đặt ở thư mục Terraform (`.tflint.hcl`):

```hcl
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.38.0"   # kiểm tra bản mới nhất tại github.com/terraform-linters/tflint-ruleset-aws
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}
```

Bỏ qua một cảnh báo trivy có chủ đích (ví dụ ALB public phải mở 0.0.0.0/0 port 443):

```hcl
resource "aws_security_group_rule" "alb_https" {
  #trivy:ignore:AVD-AWS-0107
  type        = "ingress"
  from_port   = 443
  to_port     = 443
  protocol    = "tcp"
  cidr_blocks = ["0.0.0.0/0"]
  # ...
}
```

**Plan trên PR + comment**

```yaml
      - name: terraform plan
        id: plan
        run: |
          set +e
          terraform plan -no-color -lock-timeout=5m -detailed-exitcode -out=tfplan > plan.txt 2>&1
          code=$?
          set -e
          cat plan.txt
          echo "exitcode=$code" >> "$GITHUB_OUTPUT"
          [ "$code" -eq 1 ] && exit 1 || exit 0
```

`-detailed-exitcode`: `0` = không thay đổi, `1` = lỗi, `2` = có thay đổi. Bước comment dùng `actions/github-script` tìm comment cũ (theo marker HTML ẩn) để **cập nhật** thay vì spam comment mới mỗi lần push.

Kết quả trên PR trông như:

```
### Terraform plan — `terraform/envs/prd`
**Plan: 2 to add, 1 to change, 0 to destroy.**
▸ Chi tiết plan
Commit 3f2a9c1 · exit code 2
```

**Plan trên main → Apply đúng plan**

```yaml
  plan-main:
    # ... plan -out=tfplan, ghi plan vào $GITHUB_STEP_SUMMARY
      - uses: actions/upload-artifact@v4
        with:
          name: tfplan
          path: ${{ env.TF_DIR }}/tfplan
          retention-days: 3

  apply:
    needs: plan-main
    if: needs.plan-main.outputs.has_changes == 'true'
    environment: prd               # ⏸ chờ duyệt
    steps:
      # ... checkout, setup-terraform, assume TF_APPLY_ROLE_ARN
      - uses: actions/download-artifact@v4
        with:
          name: tfplan
          path: ${{ env.TF_DIR }}
      - run: terraform init
      - run: terraform apply -no-color -lock-timeout=5m tfplan
```

> 📝 **Ghi chú:** Apply một file plan **không hỏi lại** `yes` — đó chính là thứ đã được duyệt. Nếu state đã thay đổi kể từ lúc plan, Terraform báo `Saved plan is stale` và dừng.

### Bước 4 — Nhiều môi trường

Với cấu trúc `terraform/envs/{dev,stg,prd}` ([chương 7.7](../07-terraform/07-moi-truong.md)), dùng `matrix` hoặc phát hiện thư mục thay đổi:

```yaml
  plan-pr:
    strategy:
      fail-fast: false
      matrix:
        env: [dev, stg, prd]
    env:
      TF_DIR: terraform/envs/${{ matrix.env }}
```

Và tạo environment GitHub tương ứng (`dev` không cần duyệt, `prd` cần duyệt), mỗi environment một `TF_APPLY_ROLE_ARN` (lý tưởng là mỗi env một AWS account).

### Các lựa chọn khác

| Công cụ | Đặc điểm |
|---|---|
| **HCP Terraform** (Terraform Cloud) | State, lock, plan/apply, policy (Sentinel/OPA) dạng SaaS; free tier cho team nhỏ (cập nhật: 12/2026) |
| **Atlantis** | Self-host, gõ `atlantis plan` / `atlantis apply` trong comment PR |
| **Spacelift / env0 / Scalr** | SaaS thương mại, drift detection, policy |
| **CodePipeline + CodeBuild** | Thuần AWS, chạy trong account của bạn |

## Kiểm tra kết quả

1. Tạo branch, đổi một tag trong `terraform/envs/prd/main.tf`, mở PR.
2. Check `lint` và `plan-pr` xanh; PR có comment `Plan: 0 to add, N to change, 0 to destroy.`
3. Push thêm commit → comment được **cập nhật**, không tạo mới.
4. Thử thêm SG mở port 22 cho `0.0.0.0/0` → `trivy` fail, PR không merge được (nếu đã bật branch protection).
5. Merge → `plan-main` chạy → `apply` hiện *Waiting for review* → xem Summary của `plan-main` → Approve → apply thành công.
6. Xác nhận trong **CloudTrail**: các API call có `userIdentity.arn` = `assumed-role/demo-github-terraform-apply/GitHubActions`.

## Dọn dẹp tài nguyên

- Destroy hạ tầng bằng tay (không nên để CI tự destroy): `terraform destroy` trong từng `envs/*`.
- Xoá role plan/apply: đặt `create_terraform_roles = false` → `terraform apply` trong `04-github-oidc`.
- Artifact `tfplan` tự xoá sau 3 ngày.

## Ghi nhớ cho kỳ thi

- IaC trên AWS: **CloudFormation** (gốc), **CDK** (code → CloudFormation), **SAM** (serverless), Terraform (bên thứ 3). Đề AWS hỏi CloudFormation nhiều hơn.
- Tương đương "plan" của CloudFormation là **Change Set**; phát hiện thay đổi ngoài IaC là **Drift detection**.
- **StackSets** deploy một template ra nhiều account/region.
- CloudFormation **stack policy** chặn update/replace tài nguyên quan trọng; `DeletionPolicy: Retain/Snapshot` bảo vệ dữ liệu khi xoá stack.
- Kiểm tra tĩnh template: `cfn-lint`, `cfn-guard`; Terraform: `tflint`, `trivy`, `checkov`.
- Quyền trong pipeline: tách role đọc/ghi, credential tạm thời, apply có phê duyệt.

## Câu hỏi ôn tập

**1.** Vì sao nên `apply` file `tfplan` đã lưu thay vì chạy `terraform apply -auto-approve` mới?

<details><summary>Đáp án</summary>

Để thứ được apply đúng là thứ người duyệt đã xem. `apply -auto-approve` sẽ plan lại và có thể khác (ai đó đã sửa tài nguyên, provider trả dữ liệu khác). File plan bị coi là stale nếu state thay đổi → Terraform từ chối, an toàn hơn.
</details>

**2.** Plan trên PR thỉnh thoảng báo `Error acquiring the state lock`. Nguyên nhân và cách xử lý?

<details><summary>Đáp án</summary>

Một job khác (apply hoặc plan khác) đang giữ lock. Dùng `-lock-timeout=5m` để chờ; dùng `concurrency` trong workflow để không chạy song song trên cùng state; chỉ `terraform force-unlock <ID>` khi chắc chắn job giữ lock đã chết.
</details>

**3.** Trong CloudFormation, làm sao xem trước một update có thay thế (replace) database không?

<details><summary>Đáp án</summary>

Tạo **Change Set** và xem cột `Replacement` (True/Conditional). Kết hợp stack policy chặn `Update:Replace` trên RDS và `DeletionPolicy: Snapshot`.
</details>

**4.** Muốn chặn merge PR có S3 bucket public hoặc security group mở SSH ra internet. Đặt kiểm tra ở đâu?

<details><summary>Đáp án</summary>

Bước lint trong CI chạy công cụ quét cấu hình (trivy config / checkov / cfn-guard) với `--exit-code 1`, và bật branch protection yêu cầu check này pass. Ở runtime thêm AWS Config rules / Security Hub để bắt những gì lọt qua.
</details>
