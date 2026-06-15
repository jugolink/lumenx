#!/bin/bash
set -e

echo "🚀 Building LumenX Backend Image..."
docker build -t lumenx-backend:latest -f Dockerfile.backend .

echo "🚀 Building LumenX Frontend Image..."
docker build -t lumenx-frontend:latest -f Dockerfile.frontend .

echo "📦 Packaging images into lumenx-images.tar..."
docker save lumenx-backend:latest lumenx-frontend:latest > lumenx-images.tar

echo "✅ Done!"
echo ""
echo "You can now distribute the project to your server."
echo ""
echo "Transfer these 3 files to your server:"
echo "  1. lumenx-images.tar"
echo "  2. docker-compose.prod.yml"
echo "  3. .env"
echo ""
echo "On your server, run the following commands:"
echo "  docker load < lumenx-images.tar"
echo "  mv docker-compose.prod.yml docker-compose.yml"
echo "  docker-compose up -d"
