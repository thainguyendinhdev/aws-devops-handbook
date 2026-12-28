# RDS & Aurora

> **Mục tiêu:**
> - Hiểu RDS: engine, instance class, storage, Multi-AZ, read replica, backup/PITR
> - Tạo RDS MySQL trong **private subnet**, mật khẩu do **Secrets Manager** quản lý, kết nối từ EC2
> - Biết parameter group, RDS Proxy, Blue/Green deployment, Aurora và Aurora Serverless v2
>
> **Liên quan chứng chỉ:** SAA (rất nặng), DVA, SOA, DOP
> **Chi phí lab:** `db.t4g.micro` Single-AZ ~0.025 USD/giờ + 20 GB gp3 (~2.6 USD/tháng) (Tokyo, cập nhật: 12/2026) → xoá sau lab. Multi-AZ x2

## Khái niệm

**Amazon RDS** là database quan hệ managed: AWS lo cài đặt, patch, backup, failover, monitoring; bạn lo schema, query, user, tham số và kết nối.

| Engine | Ghi chú |
|---|---|
| MySQL, MariaDB, PostgreSQL | Open source, phổ biến nhất |
| Oracle, SQL Server, Db2 | Thương mại — license included hoặc BYOL |
| **Aurora MySQL / Aurora PostgreSQL** | Engine do AWS viết lại, storage phân tán, nhanh hơn ~3–5×, nhiều tính năng HA |
| RDS Custom | Truy cập OS (Oracle, SQL Server) |

> ⚠️ Phiên bản: **MySQL 8.0** hết standard support trên RDS vào **07/2026** — dùng **MySQL 8.4 LTS** cho hệ thống mới (sau thời hạn, RDS tính phí *Extended Support*). Kiểm tra: `aws rds describe-db-engine-versions --engine mysql --query 'DBEngineVersions[].EngineVersion'`.

### Multi-AZ vs Read Replica

| | **Multi-AZ (instance)** | **Multi-AZ DB cluster** | **Read Replica** |
|---|---|---|---|
| Mục đích | **High availability** | HA + đọc | **Scale đọc** (và DR nếu cross-region) |
| Replication | **Đồng bộ** tới 1 standby | Đồng bộ (semi-sync) tới **2 standby đọc được** | **Bất đồng bộ** |
| Đọc từ standby | **Không** | Có (reader endpoint) | Có, endpoint riêng |
| Failover | Tự động, 60–120 giây, endpoint DNS giữ nguyên | Tự động, thường < 35 giây | Thủ công (**promote**) |
| Phạm vi | Cùng region, khác AZ | Cùng region, 3 AZ | Cùng region hoặc **cross-region** |
| Số lượng | 1 standby | 2 standby | Tới 15 (MySQL/PostgreSQL/MariaDB) |

> 📝 **Thi:** *"Tự động failover khi AZ lỗi"* → **Multi-AZ**. *"Báo cáo nặng làm chậm DB chính"* → **Read Replica**. *"DR sang region khác"* → **Cross-region read replica** (hoặc Aurora Global Database).

### Backup

| Kiểu | Đặc điểm |
|---|---|
| **Automated backup** | Snapshot hằng ngày + transaction log mỗi 5 phút → **Point-In-Time Recovery (PITR)** tới bất kỳ giây nào trong retention (**1–35 ngày**, 0 = tắt). Bị xoá khi xoá DB (trừ khi chọn giữ lại) |
| **Manual snapshot** | Giữ đến khi bạn xoá; copy sang region/account khác; share |
| **AWS Backup** | Chính sách backup tập trung, cross-account, vault lock |

**Khôi phục luôn tạo DB instance MỚI** (endpoint mới) — ứng dụng phải đổi endpoint hoặc dùng CNAME trong private hosted zone.

### Các thành phần khác

| Thành phần | Ý nghĩa |
|---|---|
| **DB subnet group** | Tập subnet (≥ 2 AZ) RDS được đặt vào — dùng **private DB subnet** |
| **Parameter group** | Cấu hình engine (`max_connections`, `time_zone`, `character_set_server`, `slow_query_log`…). Static parameter cần **reboot** |
| **Option group** | Tính năng thêm (Oracle TDE, SQL Server native backup…) |
| **Storage** | gp3 (mặc định), io1/io2; **Storage autoscaling** khi gần đầy |
| **Encryption** | KMS, phải bật **lúc tạo**. DB chưa mã hoá → snapshot → copy có encrypt → restore |
| **IAM DB authentication** | Đăng nhập MySQL/PostgreSQL bằng token IAM 15 phút thay mật khẩu |
| **Secrets Manager integration** | `--manage-master-user-password`: RDS tạo + tự xoay mật khẩu master |
| **RDS Proxy** | Connection pooling managed — giảm số kết nối từ **Lambda**/app scale lớn, failover nhanh hơn tới ~66%, bắt buộc IAM/Secrets |
| **Performance Insights / Database Insights** | Phân tích tải theo wait event, top SQL |
| **Enhanced Monitoring** | Metric OS mỗi 1–60 giây |
| **Blue/Green Deployments** | Tạo môi trường "green" đồng bộ để nâng cấp major version/đổi schema, switchover < 1 phút |

### Aurora

| Đặc điểm | Chi tiết |
|---|---|
| Storage | Cluster volume chia 6 bản sao qua **3 AZ**, tự tăng tới 256 TiB (Aurora MySQL/PostgreSQL phiên bản mới). Chịu mất 2 bản không ảnh hưởng ghi, 3 bản không ảnh hưởng đọc |
| Instance | 1 writer + tới **15 Aurora Replica** (độ trễ replica thường < 100 ms), failover ~30 giây |
| Endpoint | **Cluster (writer)**, **Reader** (load balance các replica), **Custom**, **Instance** |
| **Aurora Serverless v2** | Tự scale theo **ACU** (1 ACU ≈ 2 GiB RAM) theo bước 0.5 ACU; có thể đặt min **0 ACU** để tự pause khi không dùng (phiên bản hỗ trợ) |
| **Global Database** | 1 primary region + tới 5 secondary region (lag < 1 giây), failover cross-region ~1 phút |
| Tính năng | Backtrack (Aurora MySQL — "tua lại" DB không cần restore), Cloning (copy-on-write nhanh), Zero-ETL sang Redshift, Aurora I/O-Optimized |
| **Aurora DSQL** | Database SQL phân tán serverless active-active đa region (dịch vụ mới, tương thích PostgreSQL) |

## Sơ đồ

```mermaid
flowchart LR
    subgraph VPC[VPC demo-vpc]
        subgraph APP[Private app subnets]
            EC2[EC2 / ECS task<br/>demo-app-sg]
        end
        subgraph DBS[DB subnet group: private-db-1a, 1c]
            P[(RDS primary<br/>AZ 1a)]
            S[(Standby<br/>AZ 1c)]
            RR[(Read replica)]
        end
        EC2 -->|3306 · endpoint writer| P
        EC2 -->|query báo cáo| RR
        P -. sync .-> S
        P -. async .-> RR
    end
    SM[Secrets Manager<br/>master password] -.-> EC2
    P -->|automated backup<br/>+ log 5 phút| BK[(Snapshot / PITR)]
```

## Thực hành

### Lab: RDS MySQL trong private subnet, kết nối từ EC2

Yêu cầu: VPC 3 tầng ([chương VPC](../03-networking/01-vpc.md)), SG `demo-app-sg` & `demo-db-sg` ([chương SG](../03-networking/02-security-group-nacl.md)), một EC2 trong private app subnet có role SSM.

#### Console

1. **RDS → Subnet groups → Create DB subnet group**: name `demo-db-subnets`, VPC `demo-vpc`, chọn AZ `1a`, `1c` và 2 subnet `private-db` → Create.
2. **Databases → Create database**:
   - *Choose a database creation method*: **Full configuration** (không dùng *Easy create* để thấy hết tuỳ chọn).
   - Engine **MySQL**, version **8.4.x**.
   - Template **Free tier / Sandbox** (hoặc *Dev/Test*).
   - *Availability*: **Single-AZ DB instance** (lab) — production chọn *Multi-AZ DB instance* hoặc *Multi-AZ DB cluster*.
   - DB instance identifier `demo-db`; Master username `admin`.
   - *Credentials management*: **Managed in AWS Secrets Manager**.
   - Instance class **db.t4g.micro**; Storage **gp3 20 GiB**; bật *Storage autoscaling* tới 100 GiB.
   - *Connectivity*: VPC `demo-vpc`; DB subnet group `demo-db-subnets`; **Public access: No**; VPC security group: chọn **`demo-db-sg`**, bỏ `default`.
   - *Database authentication*: Password (+ tick IAM database authentication nếu muốn thử).
   - *Monitoring*: Database Insights – Standard; tắt Enhanced Monitoring cho lab.
   - *Additional configuration*: Initial database name `appdb`; Backup retention **1 day**; bật *Encryption*; **Deletion protection** tắt cho lab (production: bật).
3. **Create database** → chờ ~5–10 phút tới trạng thái *Available*.

#### CLI

```bash
REGION=ap-northeast-1
aws rds create-db-subnet-group --db-subnet-group-name demo-db-subnets \
  --db-subnet-group-description "private DB subnets" \
  --subnet-ids "$DB1" "$DB2"

# Parameter group tuỳ chỉnh (không sửa được default group)
aws rds create-db-parameter-group --db-parameter-group-name demo-mysql84 \
  --db-parameter-group-family mysql8.4 --description "demo mysql 8.4"
aws rds modify-db-parameter-group --db-parameter-group-name demo-mysql84 --parameters \
  "ParameterName=time_zone,ParameterValue=Asia/Tokyo,ApplyMethod=immediate" \
  "ParameterName=slow_query_log,ParameterValue=1,ApplyMethod=immediate" \
  "ParameterName=long_query_time,ParameterValue=1,ApplyMethod=immediate"

aws rds create-db-instance \
  --db-instance-identifier demo-db \
  --engine mysql --engine-version 8.4.7 \
  --db-instance-class db.t4g.micro \
  --allocated-storage 20 --max-allocated-storage 100 --storage-type gp3 \
  --master-username admin --manage-master-user-password \
  --db-name appdb \
  --db-subnet-group-name demo-db-subnets \
  --vpc-security-group-ids "$DB_SG" \
  --db-parameter-group-name demo-mysql84 \
  --no-publicly-accessible --storage-encrypted \
  --backup-retention-period 1 \
  --enable-cloudwatch-logs-exports error slowquery \
  --tags Key=Project,Value=aws-handbook

aws rds wait db-instance-available --db-instance-identifier demo-db
```

> 💡 Version `8.4.7` chỉ là ví dụ — lấy version mới nhất bằng `aws rds describe-db-engine-versions --engine mysql --engine-version 8.4 --query 'DBEngineVersions[-1].EngineVersion' --output text`.

#### Lấy endpoint và mật khẩu

```bash
read DB_HOST SECRET_ARN < <(aws rds describe-db-instances --db-instance-identifier demo-db \
  --query 'DBInstances[0].[Endpoint.Address,MasterUserSecret.SecretArn]' --output text)
echo $DB_HOST     # demo-db.xxxxxxxxxxxx.ap-northeast-1.rds.amazonaws.com

aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" \
  --query SecretString --output text      # {"username":"admin","password":"..."}
```

#### Kết nối từ EC2 (qua Session Manager)

EC2 cần thêm quyền `secretsmanager:GetSecretValue` trên secret đó (và `kms:Decrypt` nếu secret dùng CMK).

```bash
# Trên EC2 (Amazon Linux 2023)
sudo dnf install -y mariadb105 jq          # client tương thích MySQL
SECRET=$(aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" --query SecretString --output text)
export MYSQL_PWD=$(echo "$SECRET" | jq -r .password)
mysql -h "$DB_HOST" -u admin appdb -e "SELECT VERSION(), @@time_zone, NOW();"

mysql -h "$DB_HOST" -u admin appdb <<'SQL'
CREATE TABLE IF NOT EXISTS visits (id BIGINT AUTO_INCREMENT PRIMARY KEY, at DATETIME DEFAULT CURRENT_TIMESTAMP);
INSERT INTO visits () VALUES (), (), ();
SELECT COUNT(*) FROM visits;
-- Tạo user riêng cho app, không dùng admin
CREATE USER 'app'@'%' IDENTIFIED BY 'DoiMatKhauNay_123!';
GRANT SELECT, INSERT, UPDATE, DELETE ON appdb.* TO 'app'@'%';
SQL
```

**Kết nối từ máy cá nhân** (không public DB) — port forwarding qua SSM:

```bash
aws ssm start-session --target i-0123456789abcdef0 \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters "{\"host\":[\"$DB_HOST\"],\"portNumber\":[\"3306\"],\"localPortNumber\":[\"13306\"]}"
# Terminal khác / TablePlus / DBeaver: host 127.0.0.1 port 13306
```

#### Terraform

```hcl
resource "aws_db_subnet_group" "main" {
  name       = "demo-db-subnets"
  subnet_ids = module.vpc.database_subnets
}

resource "aws_db_parameter_group" "mysql" {
  name   = "demo-mysql84"
  family = "mysql8.4"

  parameter {
    name  = "time_zone"
    value = "Asia/Tokyo"
  }
  parameter {
    name  = "slow_query_log"
    value = "1"
  }
}

resource "aws_db_instance" "main" {
  identifier                  = "demo-db"
  engine                      = "mysql"
  engine_version              = "8.4"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  max_allocated_storage       = 100
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "appdb"
  username                    = "admin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.main.name
  vpc_security_group_ids      = [aws_security_group.db.id]
  parameter_group_name        = aws_db_parameter_group.mysql.name
  multi_az                    = false   # prd: true
  publicly_accessible         = false
  backup_retention_period     = 1       # prd: 7–35
  deletion_protection         = false   # prd: true
  skip_final_snapshot         = true    # prd: false + final_snapshot_identifier
  enabled_cloudwatch_logs_exports = ["error", "slowquery"]
}

output "db_endpoint" {
  value = aws_db_instance.main.address
}

output "db_secret_arn" {
  value = aws_db_instance.main.master_user_secret[0].secret_arn
}
```

### Thao tác vận hành thường gặp

```bash
# Tạo read replica
aws rds create-db-instance-read-replica --db-instance-identifier demo-db-replica \
  --source-db-instance-identifier demo-db --db-instance-class db.t4g.micro

# Chuyển sang Multi-AZ (không downtime, có thể giảm hiệu năng lúc đồng bộ)
aws rds modify-db-instance --db-instance-identifier demo-db --multi-az --apply-immediately

# Thử failover (Multi-AZ): reboot with failover
aws rds reboot-db-instance --db-instance-identifier demo-db --force-failover

# Snapshot thủ công & khôi phục PITR
aws rds create-db-snapshot --db-instance-identifier demo-db --db-snapshot-identifier demo-db-manual-1
aws rds restore-db-instance-to-point-in-time --source-db-instance-identifier demo-db \
  --target-db-instance-identifier demo-db-restored --restore-time 2026-12-28T03:15:00Z \
  --db-subnet-group-name demo-db-subnets --vpc-security-group-ids "$DB_SG"

# Stop tạm để tiết kiệm (tự start lại sau 7 ngày!)
aws rds stop-db-instance --db-instance-identifier demo-db
```

### Aurora Serverless v2 (Terraform, tham khảo)

```hcl
resource "aws_rds_cluster" "aurora" {
  cluster_identifier          = "demo-aurora"
  engine                      = "aurora-mysql"
  engine_mode                 = "provisioned"
  engine_version              = "8.0.mysql_aurora.3.10.0"  # kiểm tra version hiện hành
  database_name               = "appdb"
  master_username             = "admin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.main.name
  vpc_security_group_ids      = [aws_security_group.db.id]
  storage_encrypted           = true
  skip_final_snapshot         = true

  serverlessv2_scaling_configuration {
    min_capacity             = 0      # cho phép auto-pause
    max_capacity             = 4
    seconds_until_auto_pause = 600
  }
}

resource "aws_rds_cluster_instance" "writer" {
  cluster_identifier = aws_rds_cluster.aurora.id
  instance_class     = "db.serverless"
  engine             = aws_rds_cluster.aurora.engine
  engine_version     = aws_rds_cluster.aurora.engine_version
}
```

### RDS Proxy (tóm tắt)

Console → **RDS → Proxies → Create proxy** → engine family MySQL → target `demo-db` → *Secrets Manager secret*: secret của DB → IAM role (tự tạo) → subnet private-app → SG cho phép từ app → app kết nối tới **proxy endpoint** thay vì DB endpoint.

## Kiểm tra kết quả

```bash
aws rds describe-db-instances --db-instance-identifier demo-db \
  --query 'DBInstances[0].{Status:DBInstanceStatus,Engine:EngineVersion,MultiAZ:MultiAZ,Public:PubliclyAccessible,Enc:StorageEncrypted,AZ:AvailabilityZone}'
nc -zv "$DB_HOST" 3306       # từ EC2 trong demo-app-sg: succeeded; từ máy ngoài: không phân giải được IP public / timeout
```

## Dọn dẹp tài nguyên

```bash
aws rds delete-db-instance --db-instance-identifier demo-db-replica --skip-final-snapshot 2>/dev/null || true
aws rds delete-db-instance --db-instance-identifier demo-db \
  --skip-final-snapshot --delete-automated-backups
aws rds wait db-instance-deleted --db-instance-identifier demo-db
aws rds delete-db-snapshot --db-snapshot-identifier demo-db-manual-1 2>/dev/null || true
aws rds delete-db-parameter-group --db-parameter-group-name demo-mysql84
aws rds delete-db-subnet-group --db-subnet-group-name demo-db-subnets
```

Secret do RDS quản lý tự xoá cùng DB. Kiểm tra lại: **RDS → Snapshots** và **Automated backups → Retained** không còn gì.

## Ghi nhớ cho kỳ thi

- **Multi-AZ = HA** (đồng bộ, failover tự động, standby không đọc được — trừ Multi-AZ DB cluster). **Read replica = scale đọc** (bất đồng bộ, promote thủ công).
- PITR trong retention 1–35 ngày; restore luôn tạo **instance mới**.
- Mã hoá phải bật **khi tạo**; read replica của DB mã hoá cũng mã hoá; không thể tạo replica không mã hoá từ DB mã hoá.
- Lambda mở quá nhiều kết nối → **RDS Proxy**.
- Không lưu mật khẩu trong code → **Secrets Manager** (tự xoay) hoặc **IAM DB auth**.
- Aurora: 6 bản sao / 3 AZ, 15 replica, reader endpoint, Global Database (DR cross-region RPO ~1s, RTO ~1 phút), Serverless v2 cho tải biến động.
- Nâng cấp major version an toàn, ít downtime → **RDS Blue/Green Deployments**.
- Đọc nhiều, cùng query lặp lại → thêm **ElastiCache** phía trước.
- Workload cần truy cập OS/DB tuỳ biến → **RDS Custom** hoặc tự cài trên EC2.

## Câu hỏi ôn tập

**1.** Ứng dụng cần DB MySQL tự động failover trong vài phút khi một AZ gặp sự cố, không cần đổi connection string. Giải pháp?

<details><summary>Đáp án</summary>

**RDS Multi-AZ** — failover tự động, endpoint DNS giữ nguyên.
</details>

**2.** Báo cáo cuối ngày chạy query nặng làm chậm DB production. Giải pháp ít thay đổi nhất?

<details><summary>Đáp án</summary>

Tạo **Read Replica** và trỏ báo cáo vào endpoint của replica.
</details>

**3.** Hàng nghìn Lambda đồng thời làm RDS báo lỗi `Too many connections`. Giải pháp?

<details><summary>Đáp án</summary>

**RDS Proxy** (connection pooling).
</details>

**4.** Developer xoá nhầm một bảng lúc 10:05. Retention backup 7 ngày. Khôi phục thế nào?

<details><summary>Đáp án</summary>

**Point-in-time restore** về 10:04 → tạo instance mới → export bảng và import lại vào DB gốc (hoặc chuyển app sang instance mới). Với Aurora MySQL có thể dùng **Backtrack**.
</details>

**5.** Cần DR cross-region cho DB quan hệ với RPO ~1 giây và RTO ~1 phút. Lựa chọn?

<details><summary>Đáp án</summary>

**Aurora Global Database.**
</details>
