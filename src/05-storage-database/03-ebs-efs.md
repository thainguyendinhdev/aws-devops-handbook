# EBS, EFS & FSx

> **Mục tiêu:**
> - Chọn đúng loại EBS volume (gp3, io2, st1, sc1) và hiểu IOPS/throughput
> - Snapshot, mã hoá, Data Lifecycle Manager, mở rộng volume không downtime
> - Dùng EFS làm ổ chia sẻ cho nhiều EC2/ECS task; so sánh EBS vs EFS vs FSx vs instance store
>
> **Liên quan chứng chỉ:** SAA (nặng), SOA
> **Chi phí lab:** gp3 ~0.096 USD/GB-tháng; EFS Standard ~0.36 USD/GB-tháng (Tokyo, cập nhật: 12/2026) → lab vài GB trong 1 giờ ≈ 0

## Khái niệm

### EBS — Elastic Block Store

Ổ đĩa **block** gắn qua mạng vào **một** EC2 (trừ io1/io2 Multi-Attach), nằm trong **một AZ**, tồn tại độc lập với instance.

| Loại | Kiểu | IOPS tối đa / volume | Throughput tối đa | Dùng cho |
|---|---|---|---|---|
| **gp3** | SSD đa dụng | Baseline **3.000**, tăng độc lập tới 16.000 (AWS đã nâng giới hạn gp3 lên tới 80.000 IOPS / 2.000 MiB/s cho volume lớn từ 09/2025 — kiểm tra tài liệu hiện hành) | Baseline **125 MiB/s**, tăng tới 1.000+ | **Mặc định** cho root volume, web, DB nhỏ-vừa |
| gp2 | SSD đa dụng (cũ) | 3 IOPS/GB, burst 3.000 | 250 MiB/s | Hệ thống cũ — nên chuyển sang gp3 (rẻ hơn ~20%) |
| **io2 Block Express** | SSD provisioned IOPS | **256.000** | 4.000 MiB/s | DB lớn, độ trễ dưới ms, 99.999% durability, Multi-Attach |
| io1 | SSD provisioned IOPS (cũ) | 64.000 | 1.000 MiB/s | |
| **st1** | HDD throughput | 500 | 500 MiB/s | Big data, log, ETL đọc tuần tự. **Không làm root** |
| **sc1** | HDD cold | 250 | 250 MiB/s | Dữ liệu lạnh rẻ nhất. **Không làm root** |

> 📝 **Thi:** *"Cần hơn 64.000 IOPS trên một volume"* → **io2 Block Express**. *"Tăng IOPS mà không tăng dung lượng"* → **gp3** (gp2 IOPS gắn với dung lượng). *"Rẻ nhất cho dữ liệu tuần tự ít truy cập"* → **sc1**.

**Instance store**: ổ NVMe gắn vật lý vào host, cực nhanh, **mất dữ liệu khi stop/terminate** hoặc host hỏng → dùng cho cache, buffer, dữ liệu tạm có bản sao ở nơi khác.

### Snapshot

- Sao lưu **incremental** lên S3 (do AWS quản lý), phạm vi **region**.
- Dùng để: backup, tạo volume ở AZ khác, copy sang region khác (DR), tạo AMI.
- **Fast Snapshot Restore (FSR)**: volume tạo từ snapshot đạt hiệu năng đầy đủ ngay (tốn phí).
- **Snapshot Archive**: rẻ hơn ~75%, khôi phục 24–72 giờ.
- **Recycle Bin**: giữ snapshot/AMI bị xoá nhầm trong N ngày.
- **Data Lifecycle Manager (DLM)** hoặc **AWS Backup**: tự động tạo/xoá snapshot theo lịch.

### Mã hoá EBS

- Mã hoá bằng KMS, gần như không ảnh hưởng hiệu năng; mã hoá dữ liệu at rest, snapshot, và dữ liệu truyền giữa instance–volume.
- Bật **EBS encryption by default** cho từng region (khuyến nghị).
- Volume **không mã hoá** → mã hoá: snapshot → **copy snapshot với encrypt** → tạo volume mới từ snapshot đó.

### EFS — Elastic File System

File system **NFSv4.1** managed, **nhiều AZ**, gắn đồng thời vào hàng nghìn EC2/ECS task/Lambda, tự tăng giảm dung lượng, **chỉ Linux**.

| Thuộc tính | Lựa chọn |
|---|---|
| Kiểu | **Regional** (Multi-AZ) hoặc **One Zone** (rẻ hơn ~47%) |
| Storage class | Standard, Infrequent Access (IA), Archive — lifecycle tự chuyển |
| Throughput mode | **Elastic** (khuyến nghị, trả theo dùng), Provisioned, Bursting |
| Performance mode | General Purpose (mặc định), Max I/O (cũ) |
| Bảo mật | Security Group trên mount target (port **2049**), IAM authorization, **Access Point** (ép user/thư mục gốc), mã hoá at rest + in transit (TLS) |

### So sánh lưu trữ

| | **EBS** | **EFS** | **FSx for Windows** | **FSx for Lustre** | **FSx for NetApp ONTAP / OpenZFS** | **S3** |
|---|---|---|---|---|---|---|
| Kiểu | Block | File (NFS) | File (SMB, AD) | File HPC | File (NFS/SMB/iSCSI) | Object |
| Gắn vào | 1 EC2 (cùng AZ) | Nhiều EC2/ECS/Lambda, đa AZ | Windows, đa AZ | Linux HPC/ML | Đa giao thức | Qua API HTTP |
| Dùng khi | Root disk, DB tự quản | Thư mục upload chung, CMS, home dir | File server Windows, SQL Server | ML training, HPC, liên kết S3 | Di chuyển NAS NetApp, ZFS | Mọi thứ còn lại |

## Sơ đồ

```mermaid
flowchart TB
    subgraph AZA[AZ 1a]
        EC2A[EC2 A] --- EBSA[(EBS gp3<br/>root 20 GB)]
        MTA[EFS mount target<br/>ENI 10.0.10.x:2049]
    end
    subgraph AZC[AZ 1c]
        EC2C[EC2 C] --- EBSC[(EBS gp3)]
        TASK[ECS task] 
        MTC[EFS mount target<br/>ENI 10.0.11.x:2049]
    end
    EFS[(EFS file system<br/>Regional)]
    EC2A --> MTA --> EFS
    EC2C --> MTC --> EFS
    TASK --> MTC
    EBSA -. snapshot .-> SNAP[(Snapshot<br/>S3, regional)]
    SNAP -. copy .-> DR[(Snapshot ở<br/>ap-northeast-3)]
```

## Thực hành

### EBS: tạo, gắn, format, mount

```bash
AZ=ap-northeast-1a
INSTANCE_ID=i-0123456789abcdef0   # EC2 đang chạy ở cùng AZ

VOL_ID=$(aws ec2 create-volume --availability-zone $AZ --size 10 --volume-type gp3 \
  --iops 3000 --throughput 125 --encrypted \
  --tag-specifications 'ResourceType=volume,Tags=[{Key=Name,Value=demo-data}]' \
  --query VolumeId --output text)
aws ec2 wait volume-available --volume-ids "$VOL_ID"
aws ec2 attach-volume --volume-id "$VOL_ID" --instance-id "$INSTANCE_ID" --device /dev/sdf
```

Trên EC2 (Amazon Linux 2023, kết nối bằng SSM Session Manager):

```bash
lsblk                                   # thấy nvme1n1 10G (tên NVMe khác /dev/sdf)
sudo mkfs -t xfs /dev/nvme1n1
sudo mkdir -p /data
sudo mount /dev/nvme1n1 /data
df -h /data

# Mount tự động khi reboot — dùng UUID, nofail để không kẹt boot nếu volume rời
UUID=$(sudo blkid -s UUID -o value /dev/nvme1n1)
echo "UUID=$UUID /data xfs defaults,nofail 0 2" | sudo tee -a /etc/fstab
sudo umount /data && sudo mount -a && df -h /data
```

### EBS: mở rộng không downtime

```bash
aws ec2 modify-volume --volume-id "$VOL_ID" --size 20 --iops 6000 --throughput 250
aws ec2 describe-volumes-modifications --volume-ids "$VOL_ID" \
  --query 'VolumesModifications[0].[ModificationState,Progress]'
```

Trên EC2:

```bash
sudo xfs_growfs -d /data          # XFS
# ext4: sudo resize2fs /dev/nvme1n1
# Nếu là root volume có partition: sudo growpart /dev/nvme0n1 1 && sudo xfs_growfs -d /
```

> ⚠️ Chỉ **tăng** được dung lượng, không giảm. Sau mỗi lần modify phải chờ ~6 giờ mới modify tiếp.

### Snapshot, copy sang region khác, DLM

```bash
SNAP_ID=$(aws ec2 create-snapshot --volume-id "$VOL_ID" --description "demo-data backup" \
  --tag-specifications 'ResourceType=snapshot,Tags=[{Key=Name,Value=demo-data-snap}]' \
  --query SnapshotId --output text)
aws ec2 wait snapshot-completed --snapshot-ids "$SNAP_ID"

# Copy sang Osaka (DR) — gọi API ở region ĐÍCH
aws ec2 copy-snapshot --region ap-northeast-3 \
  --source-region ap-northeast-1 --source-snapshot-id "$SNAP_ID" --encrypted

# Khôi phục ra AZ khác
aws ec2 create-volume --availability-zone ap-northeast-1c --snapshot-id "$SNAP_ID" --volume-type gp3

# Bật mã hoá mặc định cho region
aws ec2 enable-ebs-encryption-by-default
```

Lịch snapshot tự động (DLM) cho mọi volume có tag `Backup=daily`, giữ 7 bản:

```bash
aws dlm create-lifecycle-policy \
  --description "demo daily snapshots" \
  --state ENABLED \
  --execution-role-arn arn:aws:iam::123456789012:role/AWSDataLifecycleManagerDefaultRole \
  --policy-details '{
    "ResourceTypes": ["VOLUME"],
    "TargetTags": [{"Key": "Backup", "Value": "daily"}],
    "Schedules": [{
      "Name": "daily-7",
      "CreateRule": {"Interval": 24, "IntervalUnit": "HOURS", "Times": ["18:00"]},
      "RetainRule": {"Count": 7},
      "CopyTags": true
    }]
  }'
# Role mặc định tạo bằng: aws dlm create-default-role
```

### EFS: tạo và mount cho 2 EC2

**Console:**

1. **EFS → Create file system → Customize**.
2. Name `demo-efs`; *File system type* **Regional**; *Automatic backups* bật; *Lifecycle*: chuyển IA sau 30 ngày; *Throughput* **Elastic**; *Encryption* bật → Next.
3. *Network*: VPC `demo-vpc`; mount target ở `private-app-1a` và `private-app-1c`; Security group `demo-efs-sg` (inbound **NFS 2049** từ `demo-app-sg`) → Next → Create.

**CLI:**

```bash
EFS_SG=$(aws ec2 create-security-group --group-name demo-efs-sg --description "EFS" \
  --vpc-id "$VPC_ID" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$EFS_SG" --protocol tcp --port 2049 --source-group "$APP_SG"

FS_ID=$(aws efs create-file-system --encrypted --throughput-mode elastic \
  --tags Key=Name,Value=demo-efs --query FileSystemId --output text)
aws efs put-lifecycle-configuration --file-system-id "$FS_ID" \
  --lifecycle-policies '[{"TransitionToIA":"AFTER_30_DAYS"},{"TransitionToPrimaryStorageClass":"AFTER_1_ACCESS"}]'

for s in $APP1 $APP2; do
  aws efs create-mount-target --file-system-id "$FS_ID" --subnet-id "$s" --security-groups "$EFS_SG"
done
```

Trên **mỗi** EC2:

```bash
sudo dnf install -y amazon-efs-utils
sudo mkdir -p /mnt/shared
sudo mount -t efs -o tls fs-0123456789abcdef0:/ /mnt/shared
echo "fs-0123456789abcdef0:/ /mnt/shared efs _netdev,tls,nofail 0 0" | sudo tee -a /etc/fstab

# EC2 A
echo "ghi từ $(hostname)" | sudo tee /mnt/shared/hello.txt
# EC2 C
cat /mnt/shared/hello.txt
```

EFS cho ECS task (trích task definition — chi tiết ở [chương ECS vận hành](../06-ecs/06-ecs-van-hanh.md)):

```json
"volumes": [{
  "name": "uploads",
  "efsVolumeConfiguration": {
    "fileSystemId": "fs-0123456789abcdef0",
    "transitEncryption": "ENABLED",
    "authorizationConfig": { "accessPointId": "fsap-0abc...", "iam": "ENABLED" }
  }
}],
"containerDefinitions": [{
  "name": "web",
  "mountPoints": [{ "sourceVolume": "uploads", "containerPath": "/app/uploads" }]
}]
```

Terraform:

```hcl
resource "aws_efs_file_system" "shared" {
  encrypted        = true
  throughput_mode  = "elastic"
  tags             = { Name = "demo-efs" }

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }
}

resource "aws_efs_mount_target" "shared" {
  for_each        = toset(module.vpc.private_subnets)
  file_system_id  = aws_efs_file_system.shared.id
  subnet_id       = each.value
  security_groups = [aws_security_group.efs.id]
}

resource "aws_efs_access_point" "uploads" {
  file_system_id = aws_efs_file_system.shared.id
  posix_user {
    uid = 1000
    gid = 1000
  }
  root_directory {
    path = "/uploads"
    creation_info {
      owner_uid   = 1000
      owner_gid   = 1000
      permissions = "755"
    }
  }
}
```

## Kiểm tra kết quả

```bash
aws ec2 describe-volumes --volume-ids "$VOL_ID" \
  --query 'Volumes[0].{State:State,Size:Size,Iops:Iops,Tp:Throughput,Enc:Encrypted,Attached:Attachments[0].InstanceId}'
aws efs describe-mount-targets --file-system-id "$FS_ID" \
  --query 'MountTargets[].[SubnetId,LifeCycleState,IpAddress]' --output table
```

## Dọn dẹp tài nguyên

```bash
# Trên EC2: sudo umount /data /mnt/shared  và xoá dòng tương ứng trong /etc/fstab
aws ec2 detach-volume --volume-id "$VOL_ID" && aws ec2 wait volume-available --volume-ids "$VOL_ID"
aws ec2 delete-volume --volume-id "$VOL_ID"
aws ec2 delete-snapshot --snapshot-id "$SNAP_ID"
# snapshot đã copy sang ap-northeast-3 cũng phải xoá: aws ec2 delete-snapshot --region ap-northeast-3 --snapshot-id ...

for mt in $(aws efs describe-mount-targets --file-system-id "$FS_ID" --query 'MountTargets[].MountTargetId' --output text); do
  aws efs delete-mount-target --mount-target-id "$mt"
done
sleep 60
aws efs delete-file-system --file-system-id "$FS_ID"
aws ec2 delete-security-group --group-id "$EFS_SG"
```

## Ghi nhớ cho kỳ thi

- EBS gắn **1 AZ**; chuyển AZ/region qua **snapshot**. io1/io2 **Multi-Attach** (cùng AZ, tối đa 16 instance Nitro, cần file system cluster-aware).
- gp3: IOPS & throughput **độc lập dung lượng**; gp2: 3 IOPS/GB.
- HDD (st1/sc1) **không làm boot volume**.
- Instance store: nhanh nhất, **ephemeral**.
- Root volume mặc định *Delete on termination = true*; volume thêm vào mặc định *false*.
- **EFS** = chia sẻ nhiều AZ, Linux, NFS port 2049. Windows → **FSx for Windows File Server**. HPC/ML → **FSx for Lustre** (liên kết S3).
- Backup tập trung EBS, EFS, RDS, DynamoDB, FSx… → **AWS Backup**.
- Hiệu năng EBS còn bị giới hạn bởi **băng thông EBS của instance type** — volume nhanh trên instance nhỏ vẫn chậm.

## Câu hỏi ôn tập

**1.** Ứng dụng web chạy trên ASG nhiều AZ cần một thư mục upload dùng chung. Chọn dịch vụ nào?

<details><summary>Đáp án</summary>

**Amazon EFS** (Regional) — mount đồng thời từ nhiều AZ. (Tốt hơn nữa: lưu upload lên **S3**.)
</details>

**2.** Cần di chuyển một EBS volume từ `ap-northeast-1a` sang `ap-northeast-1c`. Các bước?

<details><summary>Đáp án</summary>

Tạo **snapshot** → tạo volume mới từ snapshot ở AZ `1c` → gắn vào instance ở `1c`.
</details>

**3.** Volume gp2 500 GB cần 10.000 IOPS ổn định với chi phí thấp nhất. Giải pháp?

<details><summary>Đáp án</summary>

Chuyển sang **gp3** (modify-volume, không downtime) và đặt IOPS = 10.000 — không phải tăng dung lượng như gp2 (gp2 cần ~3.334 GB để đạt 10.000 IOPS).
</details>

**4.** Volume EBS hiện tại chưa mã hoá. Làm sao để có volume mã hoá với cùng dữ liệu?

<details><summary>Đáp án</summary>

Snapshot → **copy snapshot bật encryption** (chọn KMS key) → tạo volume từ snapshot đã mã hoá → thay thế volume cũ.
</details>
