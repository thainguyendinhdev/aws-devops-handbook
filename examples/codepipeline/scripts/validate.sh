#!/bin/bash
# ValidateService thất bại -> CodeDeploy đánh dấu deployment failed (và rollback nếu bật auto rollback)
for i in $(seq 1 20); do
  if curl -fsS http://127.0.0.1:3000/health >/dev/null; then
    echo "healthy"; exit 0
  fi
  sleep 3
done
echo "app không healthy sau 60 giây" >&2
exit 1
