# Quy ước viết & cập nhật

Tài liệu này giúp ebook giữ một phong cách thống nhất khi cập nhật liên tục.

## 1. Ngôn ngữ

- Viết **tiếng Việt**, giữ nguyên thuật ngữ AWS bằng tiếng Anh (VPC, Security Group, Task Definition…).
- Lần đầu xuất hiện một thuật ngữ: `Thuật ngữ (giải thích ngắn)`. Ví dụ: *AZ (Availability Zone — vùng sẵn sàng, 1 hoặc nhiều data center độc lập)*.

## 2. Cấu trúc một chương

```markdown
# Tiêu đề chương

> **Mục tiêu:** sau chương này bạn làm được gì (2–4 gạch đầu dòng)
> **Liên quan chứng chỉ:** CLF / SAA / DVA / SOA / DOP
> **Chi phí lab:** Free Tier / ~0.1 USD/giờ / …

## Khái niệm
## Sơ đồ          (Mermaid hoặc SVG trong src/images/)
## Thực hành      (Console từng bước + CLI + Terraform nếu có)
## Kiểm tra kết quả
## Dọn dẹp tài nguyên   (BẮT BUỘC với mọi lab tốn tiền)
## Ghi nhớ cho kỳ thi
## Câu hỏi ôn tập  (3–5 câu, đáp án trong <details>)
```

## 3. Ảnh & sơ đồ

- Sơ đồ kiến trúc/luồng: dùng **Mermaid** (GitHub và mdBook đều render).
- Sơ đồ phức tạp: file SVG trong `src/images/<chương>/`, chèn bằng `![mô tả](../images/<chương>/ten.svg)`.
- Ảnh chụp màn hình Console: `src/images/<chương>/<tên>.png`, rộng tối đa ~1200px, **che account ID / ARN / IP thật**.

## 4. Code

- Mọi code block ghi rõ ngôn ngữ: ` ```bash `, ` ```hcl `, ` ```json `, ` ```yaml `, ` ```dockerfile `.
- Code chạy được đặt trong `examples/`, chương sách trích đoạn và dẫn link tới file đầy đủ.
- Mặc định: region `ap-northeast-1`, tiền tố tên tài nguyên `demo-`, Terraform `>= 1.10`, AWS provider `~> 6.0`.
- Không bao giờ commit secret, access key, `*.tfstate`, `*.tfvars` chứa giá trị thật.

## 5. Callout

```markdown
> 💡 **Mẹo:** …
> ⚠️ **Cảnh báo:** … (chi phí, bảo mật, mất dữ liệu)
> 📝 **Thi:** … (điểm hay ra đề)
```

## 6. Cập nhật kiến thức

- Thông tin dễ thay đổi (giá, phiên bản đề thi, giới hạn dịch vụ) ghi kèm `(cập nhật: MM/YYYY)`.
- Thêm chương mới: tạo file → thêm vào `src/SUMMARY.md` → ghi vào `CHANGELOG.md`.
- Commit theo dạng: `docs(ecs): thêm phần ECS Service Connect`.

## 7. Xem trước bản build

```bash
# macOS
brew install mdbook mdbook-mermaid
mdbook-mermaid install .
mdbook serve --open      # http://localhost:3000
```
