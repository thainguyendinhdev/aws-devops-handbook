# 00-bootstrap-backend

Tạo **S3 bucket chứa Terraform state** cho tất cả các module khác trong sách.

- Versioning bật (khôi phục được state cũ khi lỡ tay)
- Mã hoá SSE-S3, chặn public access, ép HTTPS
- Phiên bản cũ tự xoá sau 90 ngày
- Locking dùng **S3 native lock** (`use_lockfile = true`, Terraform ≥ 1.10) → **không cần DynamoDB table** (cách cũ đã deprecated)

Module này dùng **local state** (bài toán con gà – quả trứng: chưa có bucket thì không thể lưu state vào bucket).

```bash
cd examples/terraform/00-bootstrap-backend
terraform init
terraform apply
terraform output bucket_name     # ví dụ: demo-tfstate-123456789012-ap-northeast-1
```

> 💡 Giữ lại file `terraform.tfstate` local của module này (hoặc commit vào repo private) — nó chỉ chứa thông tin bucket, không chứa secret.

Dọn dẹp (chỉ khi đã destroy mọi stack khác):

```bash
terraform apply -var force_destroy=true   # cho phép xoá bucket còn object
terraform destroy -var force_destroy=true
```
