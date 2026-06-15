#!/bin/bash
set -e

if [ -z "$1" ]; then
  echo "❌ 错误: 请提供您的 Docker Hub 用户名！"
  echo "用法: ./publish_dockerhub.sh <your_dockerhub_username>"
  exit 1
fi

DOCKER_USER=$1

echo "📦 准备发布到 Docker Hub: $DOCKER_USER"

echo "🚀 正在构建 LumenX Backend 镜像..."
docker build -t ${DOCKER_USER}/lumenx-backend:latest -f Dockerfile.backend .

echo "🚀 正在构建 LumenX Frontend 镜像..."
docker build -t ${DOCKER_USER}/lumenx-frontend:latest -f Dockerfile.frontend .

echo "☁️ 正在推送到 Docker Hub (请确保您已经执行过 docker login)..."
docker push ${DOCKER_USER}/lumenx-backend:latest
docker push ${DOCKER_USER}/lumenx-frontend:latest

echo ""
echo "✅ 发布完成！"
echo ""
echo "👉 接下来在您的服务器上部署时："
echo "1. 下载 docker-compose.hub.yml 和 .env 到服务器"
echo "2. 把 docker-compose.hub.yml 里的 YOUR_DOCKERHUB_USERNAME 替换为: $DOCKER_USER"
echo "3. 运行: docker-compose -f docker-compose.hub.yml up -d"
