#!/bin/bash
set -euo pipefail
id demo >/dev/null 2>&1 || useradd --system --create-home --shell /sbin/nologin demo
command -v node >/dev/null 2>&1 || dnf install -y nodejs22
mkdir -p /opt/demo-web
