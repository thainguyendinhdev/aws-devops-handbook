#!/bin/bash
# ApplicationStop chạy script của bản ĐANG cài (bản cũ). Lần deploy đầu tiên chưa có service -> bỏ qua.
systemctl stop demo-web 2>/dev/null || true
