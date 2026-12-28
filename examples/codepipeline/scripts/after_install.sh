#!/bin/bash
set -euo pipefail
cd /opt/demo-web
NODE_BIN=$(command -v node || command -v node-22)
sudo -u demo npm install --omit=dev
cat > /etc/systemd/system/demo-web.service <<UNIT
[Unit]
Description=demo web
After=network-online.target

[Service]
User=demo
WorkingDirectory=/opt/demo-web
Environment=PORT=3000
Environment=APP_VERSION=${DEPLOYMENT_ID}
ExecStart=${NODE_BIN} src/server.js
Restart=always

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable demo-web
