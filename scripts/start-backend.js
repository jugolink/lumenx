const { spawn, execSync } = require('child_process');
const path = require('path');
const fs = require('fs');
const os = require('os');

// 直接使用 PATH 中的 python（即你激活的 conda 环境中的 python）
const pythonPath = 'python';

const env = {
  ...process.env,
  NO_PROXY: '*.aliyuncs.com,localhost,127.0.0.1',
  no_proxy: '*.aliyuncs.com,localhost,127.0.0.1'
};

// 加载 API Keys 到子进程环境（从 scripts/export-keys.sh）
const keysFile = path.join(__dirname, 'export-keys.sh');
if (fs.existsSync(keysFile)) {
  try {
    const output = execSync(`bash -c 'set -a; source "${keysFile}"; env'`, {
      encoding: 'utf-8',
      stdio: ['ignore', 'pipe', 'ignore']
    });
    for (const line of output.split('\n')) {
      const eqIdx = line.indexOf('=');
      if (eqIdx > 0) {
        const key = line.slice(0, eqIdx);
        const val = line.slice(eqIdx + 1);
        // 只注入 LumenX 相关的变量，避免覆盖系统变量
        if (!env[key]) {
          env[key] = val;
        }
      }
    }
    console.log('[start-backend] API keys loaded from scripts/export-keys.sh');
  } catch (e) {
    console.warn('[start-backend] Failed to load export-keys.sh:', e.message);
  }
} else {
  console.warn(
    '[start-backend] ⚠️  scripts/export-keys.sh not found. ' +
    'Copy scripts/export-keys.sh.example and fill in your API keys.'
  );
}

const backend = spawn(pythonPath, [
  '-m', 'uvicorn', 'src.apps.comic_gen.api:app',
  '--reload', '--port', '17177', '--host', '0.0.0.0'
], {
  stdio: 'inherit',
  env
});

backend.on('exit', (code) => process.exit(code || 0));
