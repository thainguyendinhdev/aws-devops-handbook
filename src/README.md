# Giới thiệu

Cuốn sách này dành cho developer muốn:

1. **Thi chứng chỉ AWS** (Cloud Practitioner → Associate → Professional) và hiểu vì sao đáp án đúng, không chỉ học thuộc.
2. **Deploy một web app thật lên AWS** theo đúng con đường mà các công ty đang làm: EC2 → Docker → ECS Fargate → Terraform → CI/CD.

## Cách dùng sách

```mermaid
flowchart TD
    S([Bắt đầu]) --> Q{Mục tiêu chính?}
    Q -->|Thi chứng chỉ| C[Phần I: chọn chứng chỉ<br/>→ học các phần II–X theo bảng ôn]
    Q -->|Deploy web cho công việc| D[Phần II → III → IV → VI → VII → VIII]
    Q -->|Cả hai| B[Đi tuần tự từ Phần II<br/>làm hết lab, cuối mỗi chương có câu hỏi ôn]
    C --> L[Làm lab của từng chương]
    D --> L
    B --> L
    L --> E([Dọn dẹp tài nguyên sau mỗi lab])
```

Mỗi chương gồm: **Khái niệm → Sơ đồ → Thực hành (Console / CLI / Terraform) → Kiểm tra → Dọn dẹp → Ghi nhớ cho kỳ thi → Câu hỏi ôn tập**.

## Bạn cần chuẩn bị

| Thứ | Ghi chú |
|---|---|
| Tài khoản AWS | Thẻ Visa/Master (có thể là thẻ ghi nợ quốc tế). Free Tier cho tài khoản mới — xem [chương Tài khoản](02-nen-tang/01-tai-khoan.md) |
| Máy tính | macOS / Linux / Windows (WSL2) |
| Công cụ | `aws` CLI v2, `terraform` ≥ 1.10, Docker, Git, VS Code |
| Kiến thức nền | Linux cơ bản (ssh, systemctl, nano/vim), Git, một ngôn ngữ web (Node.js/PHP/Python…) |

## Quy ước trong sách

| Ký hiệu | Ý nghĩa |
|---|---|
| 💡 **Mẹo** | Kinh nghiệm thực tế |
| ⚠️ **Cảnh báo** | Có thể tốn tiền, mất dữ liệu, lỗ hổng bảo mật |
| 📝 **Thi** | Điểm hay ra trong đề thi |
| `ap-northeast-1` | Region mặc định trong ví dụ (Tokyo). Đổi sang `ap-southeast-1` (Singapore) nếu bạn ở Việt Nam |
| `demo-` | Tiền tố tên tài nguyên trong lab, dễ tìm để xoá |

## App mẫu dùng xuyên suốt

Toàn bộ lab dùng chung một app Node.js nhỏ trong [`examples/app`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/app):

- `GET /` — trang HTML hiển thị hostname, phiên bản, môi trường
- `GET /health` — health check cho ALB / ECS
- Đọc cấu hình từ biến môi trường (`PORT`, `APP_ENV`, `DB_HOST`…)

Cùng một app, bạn sẽ deploy 4 lần: lên **EC2 thủ công**, **EC2 + Auto Scaling**, **ECS Fargate qua Console**, và **ECS Fargate bằng Terraform + GitHub Actions**.
