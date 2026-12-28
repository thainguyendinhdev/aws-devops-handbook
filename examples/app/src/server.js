'use strict';

const os = require('node:os');
const express = require('express');

const PORT = Number(process.env.PORT) || 3000;
const APP_VERSION = process.env.APP_VERSION || 'v1';
const APP_ENV = process.env.APP_ENV || 'local';
const startedAt = new Date();

const app = express();
app.disable('x-powered-by');

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[c]);
}

app.get('/health', (req, res) => {
  res.status(200).json({ status: 'ok' });
});

app.get('/', (req, res) => {
  const rows = {
    Hostname: os.hostname(),
    Version: APP_VERSION,
    Environment: APP_ENV,
    'Node.js': process.version,
    'Started at': startedAt.toISOString(),
    'Client IP': req.headers['x-forwarded-for'] || req.socket.remoteAddress,
  };
  const tableRows = Object.entries(rows)
    .map(([k, v]) => `<tr><th>${escapeHtml(k)}</th><td>${escapeHtml(v)}</td></tr>`)
    .join('\n');

  res.type('html').send(`<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="utf-8">
  <title>demo-web ${escapeHtml(APP_VERSION)}</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 640px; margin: 48px auto; color: #232f3e; }
    h1 { color: #ff9900; }
    table { border-collapse: collapse; width: 100%; }
    th, td { text-align: left; padding: 8px 12px; border-bottom: 1px solid #ddd; }
    th { width: 35%; color: #555; }
  </style>
</head>
<body>
  <h1>Hello from demo-web 👋</h1>
  <table>
${tableRows}
  </table>
</body>
</html>`);
});

const server = app.listen(PORT, () => {
  console.log(JSON.stringify({ level: 'info', msg: 'server started', port: PORT, version: APP_VERSION, env: APP_ENV }));
});

// ECS / systemd send SIGTERM before stopping the process: finish in-flight requests, then exit.
function shutdown(signal) {
  console.log(JSON.stringify({ level: 'info', msg: 'shutting down', signal }));
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(1), 10000).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
