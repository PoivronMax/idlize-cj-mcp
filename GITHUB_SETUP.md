# GitHub 仓库设置指南

## 当前状态

✅ 代码已提交到本地 Git 仓库  
✅ 分支已重命名为 `main`  
✅ `.gitignore` 已创建并配置  
⏳ 等待创建 GitHub 远程仓库

## 快速设置步骤

### 步骤 1: 创建 GitHub 仓库

访问 [GitHub 新建仓库页面](https://github.com/new)，填写以下信息：

- **Repository name**: `cj-mcp-server`
- **Description**: `CJ-MCP Server for Cangjie project documentation`
- **Visibility**: 选择 Public 或 Private（根据你的需求）
- ⚠️ **重要**: 不要勾选以下选项（我们已经有了）：
  - ❌ Add a README file
  - ❌ Add .gitignore
  - ❌ Choose a license

点击 **"Create repository"** 按钮。

### 步骤 2: 连接并推送代码

创建仓库后，GitHub 会显示仓库地址。在终端运行以下命令：

```bash
cd /home/maxime/ws/my_mcp_server

# 添加远程仓库
git remote add origin https://github.com/PoivronMax/cj-mcp-server.git

# 推送代码到 GitHub
git push -u origin main
```

如果提示输入用户名和密码，请使用：
- **用户名**: 你的 GitHub 用户名
- **密码**: 使用 Personal Access Token（不是 GitHub 密码）

> 💡 **提示**: 如果还没有 Personal Access Token，可以在 [GitHub Settings > Developer settings > Personal access tokens](https://github.com/settings/tokens) 创建一个。

### 步骤 3: 验证

推送成功后，访问以下地址查看你的仓库：

https://github.com/PoivronMax/cj-mcp-server

## 使用脚本自动设置

你也可以使用提供的脚本：

```bash
./setup_github.sh
```

脚本会引导你完成整个过程。

## 已包含的文件

以下文件已准备好并已提交：

- ✅ `server.py` - MCP 服务器主程序
- ✅ `README.md` - 完整的项目文档
- ✅ `requirements.txt` - Python 依赖
- ✅ `.gitignore` - Git 忽略规则
- ✅ `prompts.json` - 提示模板配置
- ✅ `resources/` - 所有文档资源（包括增量引擎、UI 模块等）

## 后续操作

推送成功后，你可以：

1. **添加仓库描述和标签**：在 GitHub 仓库页面添加描述、主题标签等
2. **设置仓库可见性**：如果需要，可以在 Settings 中修改
3. **添加 LICENSE**：如果需要，可以添加许可证文件
4. **配置 GitHub Actions**：如果需要 CI/CD，可以添加工作流

## 故障排除

### 问题：推送时提示认证失败

**解决方案**：
1. 使用 Personal Access Token 而不是密码
2. 或者配置 SSH 密钥并使用 SSH URL：
   ```bash
   git remote set-url origin git@github.com:PoivronMax/cj-mcp-server.git
   ```

### 问题：远程仓库已存在

**解决方案**：
```bash
git remote remove origin
git remote add origin https://github.com/PoivronMax/cj-mcp-server.git
```

### 问题：分支名称不匹配

**解决方案**：
```bash
git branch -M main  # 重命名当前分支为 main
git push -u origin main
```

## 需要帮助？

如果遇到问题，请检查：
- Git 是否正确配置（`git config --list`）
- GitHub 账户是否有创建仓库的权限
- 网络连接是否正常

