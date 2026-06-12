# LumenX 部署排障指南

> 本文档记录了在 Linux (WSL2) 环境下部署 LumenX 时遇到的所有问题、根因分析及解决方案，供服务器部署参考。

---

## 环境概览

| 组件 | 版本 | 说明 |
|------|------|------|
| OS | Ubuntu 22.04 / WSL2 | Linux 6.6 |
| Python | 3.13.12 (Conda env) | `drama_env` |
| Node | 26.2.0 (nvs) | 较新版本，部分兼容问题 |
| npm | 11.13.0 | 内置 |
| 后端端口 | 17177 | FastAPI + Uvicorn |
| 前端端口 | 3008 (dev) | Next.js 14 |

---

## 问题 1: npm install 持续失败（最关键）

### 现象

```bash
cd frontend && npm install
# 报错：
npm error network request to https://registry.anpm.alibaba-inc.com/xxx.tgz failed
npm error reason: Client network socket disconnected before secure TLS connection was established
# 或：
npm error reason: connect ETIMEDOUT
```

多次重试无果，进程常常卡死。

### 根因分析

**原因 A — yarn.lock 残留了阿里内部 registry 地址**

项目原本使用 yarn 管理依赖，`frontend/yarn.lock` 中所有包的 `resolved` 字段都指向阿里内部 npm 镜像 `registry.anpm.alibaba-inc.com`。虽然 npm 不会直接读取 yarn.lock，但在某些情况下（如 node_modules 已有部分缓存、npm 内部优化逻辑），npm 会尝试沿用这些地址。该 registry 在公网环境无法访问。

```bash
# 检查 yarn.lock 中的 registry 引用
grep "anpm.alibaba" frontend/yarn.lock | head -5
# 输出示例：
#   resolved "https://registry.anpm.alibaba-inc.com/@formatjs/fast-memoize/-/fast-memoize-3.1.2.tgz"
#   resolved "https://registry.anpm.alibaba-inc.com/@formatjs/icu-messageformat-parser/-/icu-messageformat-parser-3.5.4.tgz"
```

**原因 B — Node/npm 版本过于前沿**

Node v26.2.0 + npm 11.13.0 是非常新的版本（2026 年）。在依赖安装过程中遇到以下问题：
- `npm error Exit handler never called!` — npm 自身 bug
- 多次出现进程挂死 (`Tl` 状态)，不退出也不报错，阻塞后续安装

**原因 C — 残留的僵尸 npm 进程**

多次失败的安装留下了僵尸进程：

```bash
ps aux | grep "npm install" | grep -v grep
# 输出多个 Tl 状态的进程:
# xiaozhu  10489  ... Tl   npm install   # 运行超过10分钟无响应
# xiaozhu  10524  ... Tl   npm install
```

这些进程占据文件锁和网络连接，导致后续安装全部排队等待。

### 解决方案

**Step 1: 终止所有残留 npm 进程**

```bash
# 强制杀死所有 npm 相关进程
pkill -9 -f "npm install"
# 或逐个 kill
kill -9 $(pgrep -f "npm install")
```

**Step 2: 删除 yarn.lock**

```bash
rm frontend/yarn.lock
```

该文件指向不可达的阿里内部 registry，且在公网环境不使用 yarn，保留无益。

**Step 3: 清理 node_modules 并重装**

```bash
cd frontend
rm -rf node_modules package-lock.json
npm cache clean --force
npm install
```

**关键经验**：一定要先 `pkill -9 -f "npm install"` 确保没有旧进程残留，否则新的 npm install 会排队等待（表面看起来像卡死），或被旧进程的文件锁阻塞。

---

## 问题 2: Next.js 报 "Module not found: Can't resolve 'next-intl'"

### 现象

前端启动后访问 `http://localhost:3008` 返回 HTTP 500，页面报错：

```
Module not found: Can't resolve 'next-intl'
  18 | import { useTranslations } from "next-intl";
```

### 根因

之前的 `npm install` 异常退出（进程被杀或网络中断），导致 `node_modules` 中部分包缺失。虽然 `ls node_modules/` 显示有 500+ 个目录，但 `next-intl` 等实际文件不完整。

### 解决方案

同问题 1 的 Step 3：清理并完整重装。重装后需**重启** Next.js dev server，因为运行中的 server 会缓存旧的 webpack 模块解析状态。

```bash
# 如果前端正在运行，先停掉
kill $(pgrep -f "next-server")

# 确认清理完成
cd frontend && ls node_modules/ | wc -l  # 应为 0

# 重装
npm install

# 重新启动
node ./node_modules/next/dist/bin/next dev --port 3008 &
```

---

## 问题 3: 端口冲突 (EADDRINUSE)

### 现象

```bash
node ./node_modules/next/dist/bin/next dev --port 3008
# Error: listen EADDRINUSE: address already in use :::3008
```

### 根因

之前启动的 Next.js 进程（pid 11548）仍在运行，占用 3008 端口。

### 解决方案

```bash
# 检查端口占用
ss -tlnp | grep 3008

# 终止占用进程
kill <PID>

# 或强制终止
kill -9 <PID>

# 确认端口已释放
ss -tlnp | grep 3008  # 应无输出
```

---

## 问题 4: .env 中 API Key 硬编码

### 现象

`.env` 文件中 DashScope API Key 和 DeepSeek API Key 以明文硬编码：

```bash
DASHSCOPE_API_KEY=sk-0bcf89e665764217a35e62aff647bc79
OPENAI_API_KEY=sk-2121313ce0a449138e2363a63dddade0
```

### 风险

- 如果仓库被推送至公开 GitHub，API Key 会泄露
- `.gitignore` 虽然排除了 `.env`，但操作失误仍可能导致泄露

### 建议

- 确认 `.gitignore` 包含 `.env` 行
- 服务器部署时使用环境变量注入而非文件存储
- 定期轮换 Key

---

## 完整部署检查清单

在服务器上从头部署时，按以下步骤执行：

```bash
### 1. 环境准备

# Python (推荐 3.11+)
python --version

# Node (推荐 LTS 18/20，避免使用过于前沿的版本)
node --version  # 如果 > 22，考虑用 nvm/nvs 降级

# 确认 npm registry
npm config get registry
# 应为 https://registry.npmjs.org/ 或可用镜像
# 如果指向内网地址，执行：
npm config set registry https://registry.npmjs.org/

### 2. 清理残留

# 终止所有与本项目相关的旧进程
pkill -9 -f "uvicorn"
pkill -9 -f "next-server"
pkill -9 -f "npm install"

# 确认端口空闲
ss -tlnp | grep -E "17177|3008"  # 应无输出

### 3. 后端

cd /path/to/lumenx
pip install -r requirements.txt

# 配置 .env
cp .env.example .env
# 编辑 .env，至少填写 DASHSCOPE_API_KEY 和 LLM 相关配置

# 启动后端
python -m uvicorn src.apps.comic_gen.api:app --reload --port 17177 --host 0.0.0.0 &
# 验证
curl http://localhost:17177/docs  # 应返回 200

### 4. 前端

cd frontend

# 如果存在 yarn.lock 且不在公司内网，删除之
rm -f yarn.lock

# 清理旧依赖
rm -rf node_modules package-lock.json
npm cache clean --force

# 安装
npm install

# 启动
node ./node_modules/next/dist/bin/next dev --port 3008 &
# 验证
curl http://localhost:3008  # 应返回 200

### 5. 一键启动（可选）

# 回到项目根目录
cd /path/to/lumenx
npm run dev
# 该命令同时启动后端、前端，并打开浏览器
```

---

## 常见问题 FAQ

### Q: npm install 一直卡住不动？

A: 执行 `pkill -9 -f "npm install"` 杀掉旧进程，然后 `rm -rf node_modules package-lock.json && npm cache clean --force && npm install`。

### Q: 前端页面空白或 500 错误？

A: 检查 `node_modules` 是否完整安装（`ls node_modules | wc -l` 应 > 500）。如果不完整，按问题 1 的步骤重装后**重启** Next.js server。

### Q: 后端启动报 ModuleNotFoundError？

A: 确保在项目根目录执行，且 Python 环境已安装 `requirements.txt` 中的所有依赖。

### Q: 如何查看后端详细日志？

A: 日志默认输出到 `~/.lumen-x/logs/app.log`。

### Q: 生产环境如何部署？

A: 推荐使用 Docker Compose：

```bash
docker compose up -d
# 后端: http://localhost:17177
# 前端: http://localhost:3000  (nginx 静态文件)
```

或构建前端为静态文件由 FastAPI 直接托管：

```bash
cd frontend && npm run build  # 输出到 ../static/
cd .. && python main.py        # 桌面模式启动
```

---

*最后更新: 2026-06-12*
