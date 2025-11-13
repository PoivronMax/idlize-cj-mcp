#!/bin/bash
# GitHub 仓库创建和推送脚本

REPO_NAME="cj-mcp-server"
GITHUB_USER="PoivronMax"

echo "=========================================="
echo "CJ-MCP Server - GitHub 仓库设置"
echo "=========================================="
echo ""
echo "仓库名称: $REPO_NAME"
echo "GitHub 用户: $GITHUB_USER"
echo ""

# 检查是否已配置远程仓库
if git remote | grep -q origin; then
    echo "⚠️  已存在远程仓库配置"
    git remote -v
    read -p "是否要移除现有配置并创建新仓库? (y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        git remote remove origin
    else
        echo "已取消操作"
        exit 1
    fi
fi

echo ""
echo "请按照以下步骤操作："
echo ""
echo "1. 在浏览器中访问: https://github.com/new"
echo "2. 填写仓库信息："
echo "   - Repository name: $REPO_NAME"
echo "   - Description: CJ-MCP Server for Cangjie project documentation"
echo "   - Visibility: 选择 Public 或 Private"
echo "   - 不要初始化 README、.gitignore 或 license（我们已经有了）"
echo ""
echo "3. 点击 'Create repository'"
echo ""
read -p "创建完成后，按 Enter 继续..."

echo ""
echo "正在添加远程仓库..."
git remote add origin "https://github.com/$GITHUB_USER/$REPO_NAME.git"

echo ""
echo "正在推送代码..."
git branch -M main
git push -u origin main

echo ""
echo "✅ 完成！"
echo ""
echo "仓库地址: https://github.com/$GITHUB_USER/$REPO_NAME"
echo ""

