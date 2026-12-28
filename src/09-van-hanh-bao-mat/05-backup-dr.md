# Backup & Disaster Recovery

> **Mục tiêu:**
> - Hiểu **RPO / RTO** và cách chúng quyết định kiến trúc + chi phí
> - Phân biệt 4 chiến lược DR: **Backup & Restore, Pilot Light, Warm Standby, Multi-site Active/Active**
> - Tạo **AWS Backup plan** có copy sang region khác, khôi phục thử RDS / EBS
> - Biết tổ chức **game day** để chứng minh DR chạy được
>
> **Liên quan chứng chỉ:** SAA, SOA, SAP, DOP (rất hay ra)
> **Chi phí lab:** dung lượng backup ~0.05 USD/GB-tháng (warm) + phí copy cross-region; restore RDS tạo DB mới tính phí theo giờ — xoá ngay sau khi thử (cập nhật: 12/2026)

## Khái niệm

### RPO và RTO

- **RPO (Recovery Point Objective)** — chấp nhận **mất bao nhiêu dữ liệu** (tính theo thời gian). RPO 1 giờ = được phép mất dữ liệu của tối đa 1 giờ gần nhất → cần backup/replicate ít nhất mỗi giờ.
- **RTO (Recovery Time Objective)** — chấp nhận **ngừng dịch vụ bao lâu**. RTO 4 giờ = phải chạy lại trong 4 giờ.

```mermaid
flowchart LR
    B[Lần backup<br/>gần nhất] -- RPO<br/>dữ liệu bị mất --> D((💥 Sự cố))
    D -- RTO<br/>thời gian ngừng --> R[Dịch vụ<br/>chạy lại]
```

RPO/RTO càng nhỏ → kiến trúc càng phức tạp và đắt. Đây là **quyết định kinh doanh**, không phải kỹ thuật: hỏi "mỗi giờ ngừng mất bao nhiêu tiền?".

### Phân biệt High Availability và Disaster Recovery

| | High Availability (HA) | Disaster Recovery (DR) |
|---|---|---|
| Chống lại | Hỏng 1 máy, 1 AZ | Mất cả region, xoá nhầm dữ liệu, ransomware, lỗi deploy phá dữ liệu |
| Cách làm | Multi-AZ: ALB + ECS nhiều AZ, RDS Multi-AZ | Backup có version, copy sang region/account khác, môi trường dự phòng |
| Lưu ý | Multi-AZ **không** cứu được khi bạn `DROP TABLE` — lệnh đó replicate ngay sang standby | |

### Bốn chiến lược DR

| Chiến lược | Ở region DR có gì | RPO | RTO | Chi phí |
|---|---|---|---|---|
| **Backup & Restore** | Chỉ có backup (snapshot, S3, AMI). Sự cố → dựng mọi thứ bằng IaC rồi restore | Giờ | Giờ → ngày | 💲 |
| **Pilot Light** | Dữ liệu được **replicate liên tục** (Aurora Global DB, S3 CRR); app server **tắt** (ASG = 0, ECS desired = 0) | Phút | Hàng chục phút → giờ | 💲💲 |
| **Warm Standby** | Bản thu nhỏ **đang chạy** đủ chức năng (ví dụ 1 task thay vì 10), sẵn sàng scale | Giây → phút | Phút | 💲💲💲 |
| **Multi-site Active/Active** | Chạy đầy đủ ở ≥ 2 region, cùng nhận traffic | ~0 (gần như) | ~0 (gần như) | 💲💲💲💲 |

## Sơ đồ

```mermaid
flowchart TB
    subgraph BR["① Backup & Restore"]
      direction LR
      P1[Primary: app + DB] -->|AWS Backup<br/>copy cross-region| S1[(DR: snapshot / S3)]
    end
    subgraph PL["② Pilot Light"]
      direction LR
      P2[Primary: app + DB] -->|replicate liên tục| S2[(DR: DB replica chạy)]
      S2 -.- A2[DR: app tắt<br/>desired = 0]
    end
    subgraph WS["③ Warm Standby"]
      direction LR
      P3[Primary: 10 tasks + DB] -->|replicate| S3[(DR: DB replica)]
      S3 --- A3[DR: 1 task đang chạy<br/>scale khi failover]
    end
    subgraph AA["④ Multi-site Active/Active"]
      direction LR
      R53[Route 53 latency / weighted] --> P4[Region A: full]
      R53 --> S4[Region B: full]
      P4 <-->|DynamoDB Global Tables<br/>Aurora Global DB| S4
    end
    BR ~~~ PL ~~~ WS ~~~ AA
```

## Thực hành

### 1. Công cụ backup theo dịch vụ

| Dịch vụ | Backup có sẵn | Ghi chú |
|---|---|---|
| **RDS** | Automated backup (1–35 ngày, point-in-time restore tới từng giây trong retention) + manual snapshot | Restore luôn tạo **DB instance mới** (endpoint mới) |
| **Aurora** | Liên tục, PITR; **Backtrack** (MySQL) tua ngược tại chỗ; **Global Database** RPO ~1s | |
| **EBS** | Snapshot (incremental) qua **Data Lifecycle Manager** hoặc AWS Backup | Fast Snapshot Restore để restore không bị chậm khởi động |
| **EFS** | AWS Backup; **replication** sang region khác | |
| **DynamoDB** | PITR (35 ngày), on-demand backup; **Global Tables** | |
| **S3** | **Versioning**, **Replication** (CRR/SRR), **Object Lock**, AWS Backup cho S3 | Versioning chống xoá/ghi đè nhầm |
| **ECS / config** | Không có "backup" — hạ tầng tái tạo từ **Terraform + image trong ECR** | ECR **replication** sang region DR |

### 2. AWS Backup plan (Terraform)

Gom backup của nhiều dịch vụ vào một chỗ, theo **tag**:

```hcl
resource "aws_backup_vault" "main" {
  name        = "demo-prd-vault"
  kms_key_arn = aws_kms_key.backup.arn
}

# Vault ở region DR (provider alias)
resource "aws_backup_vault" "dr" {
  provider    = aws.dr # region ap-southeast-1
  name        = "demo-prd-vault-dr"
  kms_key_arn = aws_kms_key.backup_dr.arn
}

resource "aws_backup_plan" "daily" {
  name = "demo-prd-daily"

  rule {
    rule_name         = "daily-35d"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 18 * * ? *)" # 03:00 JST
    start_window      = 60
    completion_window = 180

    lifecycle {
      cold_storage_after = 0
      delete_after       = 35
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.dr.arn
      lifecycle {
        delete_after = 35
      }
    }
  }

  rule {
    rule_name         = "monthly-1y"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 18 1 * ? *)"
    lifecycle {
      cold_storage_after = 30
      delete_after       = 365
    }
  }
}

# Mọi tài nguyên có tag Backup=daily đều được backup
resource "aws_backup_selection" "by_tag" {
  name         = "tag-backup-daily"
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = aws_iam_role.backup.arn # managed policy AWSBackupServiceRolePolicyForBackup (+ ...ForRestores)

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Backup"
    value = "daily"
  }
}
```

Gắn tag `Backup = "daily"` cho RDS, EFS, EBS, DynamoDB… là xong.

**Chống ransomware / xoá nhầm:**

- **Vault Lock** (compliance mode) — không ai (kể cả root) xoá được recovery point trước hạn.
- **Logically air-gapped vault** / copy backup sang **account riêng** (backup account trong Organization).

```hcl
resource "aws_backup_vault_lock_configuration" "main" {
  backup_vault_name   = aws_backup_vault.main.name
  min_retention_days  = 7
  max_retention_days  = 365
  changeable_for_days = 3 # sau 3 ngày khoá vĩnh viễn — cẩn thận khi lab!
}
```

> ⚠️ **Cảnh báo:** Vault Lock sau thời gian `changeable_for_days` **không thể gỡ**. Khi học, bỏ qua resource này hoặc dùng governance mode.

### 3. Restore thử RDS (point-in-time)

**Console:** **RDS → Databases → demo-prd-db → Actions → Restore to point in time** → chọn thời điểm (hoặc *Latest restorable time*) → tên `demo-prd-db-restore` → cùng subnet group / SG → **Restore**.

**CLI:**

```bash
aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier demo-prd-db \
  --target-db-instance-identifier demo-prd-db-restore \
  --restore-time 2026-12-28T02:00:00Z \
  --db-subnet-group-name demo-prd-db \
  --vpc-security-group-ids sg-0123456789abcdef0 \
  --no-publicly-accessible

aws rds wait db-instance-available --db-instance-identifier demo-prd-db-restore
aws rds describe-db-instances --db-instance-identifier demo-prd-db-restore \
  --query 'DBInstances[0].Endpoint.Address'
```

Sau đó trỏ app tới endpoint mới (cập nhật secret / biến môi trường → deploy lại), hoặc chỉ lấy dữ liệu cần thiết rồi xoá DB restore.

Restore từ AWS Backup (bất kỳ dịch vụ nào): **AWS Backup → Backup vaults → demo-prd-vault → chọn recovery point → Restore**.

### 4. Pilot light cho stack ECS (ý tưởng triển khai)

1. **Dữ liệu:** Aurora Global Database (secondary cluster ở region DR) hoặc RDS cross-region read replica; S3 CRR; ECR replication.
2. **Hạ tầng:** cùng module Terraform, env `dr` với `desired_count = 0`, ALB đã tạo sẵn.
3. **DNS:** Route 53 **failover routing**: record PRIMARY trỏ ALB chính có health check; SECONDARY trỏ ALB DR.
4. **Runbook failover:**

```bash
# 1. Promote DB ở region DR
aws rds failover-global-cluster --global-cluster-identifier demo-global \
  --target-db-cluster-identifier arn:aws:rds:ap-southeast-1:123456789012:cluster:demo-dr \
  --allow-data-loss           # khi region chính chết hẳn (unplanned)
# (planned switchover: aws rds switchover-global-cluster ...)

# 2. Scale app ở DR
aws ecs update-service --region ap-southeast-1 --cluster demo-dr --service demo-dr-web --desired-count 4

# 3. Route 53 failover tự chuyển khi health check primary fail (hoặc ép bằng cách sửa record)
```

> 💡 **Mẹo:** **AWS Elastic Disaster Recovery (DRS)** replicate liên tục cả server (EC2/on-prem) ở mức block sang region khác — RPO giây, RTO phút — hợp với hệ thống lift-and-shift không dễ dựng lại bằng IaC. **Application Recovery Controller (ARC)** giúp điều phối failover nhiều tầng có kiểm tra sẵn sàng.

### 5. Game day

DR chưa từng chạy thử = không có DR. Lịch đề xuất:

| Tần suất | Bài tập |
|---|---|
| Hằng tháng | Restore ngẫu nhiên 1 recovery point (RDS/EFS) sang môi trường test, kiểm tra dữ liệu đọc được — có thể tự động bằng **AWS Backup restore testing** |
| Hằng quý | Dùng **AWS Fault Injection Service (FIS)**: dừng task ECS ngẫu nhiên, mô phỏng mất 1 AZ, tăng latency mạng — xem hệ thống tự hồi phục và alarm có kêu |
| Nửa năm | Failover thật sang region DR theo runbook, đo RTO/RPO thực tế, ghi lại chỗ vướng |

Ví dụ FIS experiment dừng 50% task của service:

```json
{
  "description": "Stop half of demo-prd-web tasks",
  "targets": {
    "webTasks": {
      "resourceType": "aws:ecs:task",
      "resourceTags": { "aws:ecs:serviceName": "demo-prd-web" },
      "selectionMode": "PERCENT(50)"
    }
  },
  "actions": {
    "stopTasks": {
      "actionId": "aws:ecs:stop-task",
      "targets": { "Tasks": "webTasks" }
    }
  },
  "stopConditions": [
    { "source": "aws:cloudwatch:alarm", "value": "arn:aws:cloudwatch:ap-northeast-1:123456789012:alarm:demo-prd-alb-5xx" }
  ],
  "roleArn": "arn:aws:iam::123456789012:role/demo-fis"
}
```

`stopConditions` = tự dừng thí nghiệm nếu alarm 5xx kêu — an toàn khi chạy trên production.

## Kiểm tra kết quả

```bash
aws backup list-backup-jobs --by-state COMPLETED --max-results 5 \
  --query 'BackupJobs[].{res:ResourceArn,created:CreationDate}'
aws backup list-copy-jobs --max-results 5 --query 'CopyJobs[].{state:State,dest:DestinationBackupVaultArn}'
aws backup list-recovery-points-by-backup-vault --backup-vault-name demo-prd-vault \
  --query 'RecoveryPoints[].{res:ResourceType,created:CreationDate}' --output table
```

Ghi vào runbook: thời gian restore RDS thực tế (ví dụ 20 phút cho DB 20 GB) → đó là RTO thật của chiến lược Backup & Restore.

## Dọn dẹp tài nguyên

```bash
aws rds delete-db-instance --db-instance-identifier demo-prd-db-restore --skip-final-snapshot
```

- Xoá backup plan/selection; xoá recovery point (nếu chưa Vault Lock) rồi xoá vault.
- Xoá replica cross-region, tắt S3 replication, ECR replication nếu chỉ học.

## Ghi nhớ cho kỳ thi

- Đọc đề tìm từ khoá: "**lowest cost**, RTO hours" → Backup & Restore; "**core** components running, minimal cost" → Pilot Light; "**scaled-down** fully functional copy" → Warm Standby; "**zero downtime**, near-zero RPO" → Multi-site Active/Active.
- RDS Multi-AZ = HA (failover tự động 1–2 phút, **cùng region**), **không** phải backup, standby không đọc được (trừ *Multi-AZ DB cluster* có 2 standby đọc được). Read replica = scale đọc, có thể cross-region, promote thủ công.
- **Aurora Global Database**: RPO ~1 giây, RTO < 1 phút khi failover giữa region.
- **DynamoDB Global Tables**: active-active nhiều region.
- S3: **Versioning + MFA Delete + Object Lock** chống xoá; **CRR** cho DR (cần bật versioning cả 2 bucket; chỉ replicate object mới, object cũ dùng **S3 Batch Replication**).
- Route 53 routing cho DR: **failover** (active-passive), **latency / weighted / geolocation** (active-active) + health check.
- AWS Backup: chính sách tập trung theo tag, cross-region, cross-account, Vault Lock, Backup Audit Manager.

## Câu hỏi ôn tập

**1.** Ứng dụng chấp nhận RTO 8 giờ, RPO 24 giờ, yêu cầu chi phí DR thấp nhất. Chiến lược?

<details><summary>Đáp án</summary>

**Backup & Restore**: AWS Backup hằng ngày copy sang region DR, hạ tầng dựng lại bằng IaC khi cần.
</details>

**2.** Yêu cầu RPO vài giây, RTO dưới 15 phút, chi phí vừa phải; app server có thể khởi động trong lúc failover. Chọn gì?

<details><summary>Đáp án</summary>

**Pilot Light** với Aurora Global Database (hoặc cross-region read replica) và app ở region DR scale từ 0 khi failover; Route 53 failover routing. Nếu cần RTO nhỏ hơn nữa → Warm Standby.
</details>

**3.** Một developer chạy nhầm `DELETE FROM orders` trên RDS Multi-AZ. Multi-AZ có giúp được không? Khôi phục thế nào?

<details><summary>Đáp án</summary>

Không — Multi-AZ replicate đồng bộ cả lệnh xoá. Dùng **point-in-time restore** về thời điểm ngay trước lệnh (tạo DB mới), rồi lấy dữ liệu bảng `orders` về DB chính hoặc chuyển app sang DB mới. Aurora MySQL có thể dùng **Backtrack**.
</details>

**4.** Cần đảm bảo backup không thể bị xoá kể cả khi tài khoản admin bị chiếm. Giải pháp?

<details><summary>Đáp án</summary>

AWS Backup **Vault Lock (compliance mode)** và/hoặc copy backup sang **account backup riêng** (logically air-gapped vault), quyền truy cập tách biệt; SCP chặn xoá vault.
</details>

**5.** Làm sao kiểm chứng hệ thống chịu được việc mất một AZ mà không cần chờ sự cố thật?

<details><summary>Đáp án</summary>

Dùng **AWS Fault Injection Service** chạy kịch bản mất AZ / dừng task / gián đoạn mạng, có stop condition gắn CloudWatch alarm; tổ chức game day định kỳ.
</details>
