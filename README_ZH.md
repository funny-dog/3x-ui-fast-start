# 3x-ui 一键部署工具

[English](./README.md)

> 基于 [3x-ui](https://github.com/MHSanaei/3x-ui) 官方 Docker 镜像的独立安装器。**不是** 3x-ui 的 fork，而是一层"薄封装"——用声明式配置 + Docker Compose 实现一键部署与可控更新。

## 特性

- **一条命令部署** — 在本地笔记本上执行一个命令，即可把完整的 3x-ui 面板部署到任意 VPS
- **Docker 化运行** — 使用官方 `ghcr.io/mhsanaei/3x-ui` 镜像，通过 Docker Compose 启动
- **声明式配置** — 面板设置和入站节点以 JSON 模板 + 环境变量的形式管理
- **幂等部署** — 随时可以重新运行来收敛配置，适合更新场景
- **版本钉住** — 通过 `upstream.version` 文件控制上游版本，不盲目追踪 `master`
- **安全优先** — 面板默认监听 `127.0.0.1`（通过 SSH 隧道访问），自动配置 UFW 和 fail2ban

## 前置条件

**本地机器：** Python 3.10+、`uv`、可以 SSH 到目标 VPS

**远程 VPS：** Ubuntu 22/24，root SSH 权限（其余依赖由脚本自动安装）

## 快速上手

### 1. 配置环境变量

```bash
cp .env.example .env
# 编辑 .env — 填写 SERVER_HOST、密码、UUID、Reality 密钥等
```

### 2. 一键部署

```bash
bash scripts/vps/deploy_remote.sh
```

该命令会：
1. 把脚本和配置推送到远端服务器
2. 安装 Docker、fail2ban、UFW 等依赖
3. 用钉住的版本启动 3x-ui 容器
4. 将面板账号、密码、端口、路径和预置节点写入数据库
5. 配置防火墙规则
6. 输出面板访问方式和 VLESS 链接

### 3. 访问面板

面板仅监听 `127.0.0.1`，需要通过 SSH 隧道访问：

```bash
ssh -N -L 22829:127.0.0.1:22829 root@你的服务器IP
# 然后打开: http://127.0.0.1:22829/panel/
```

## 项目结构

```
.
├── .env.example                          # 安全的环境变量模板（复制为 .env 使用）
├── pyproject.toml                        # Python 项目配置（uv）
├── scripts/vps/
│   ├── upstream.version                  # 钉住的上游镜像版本
│   ├── docker-compose.yml.template       # Compose 模板
│   ├── nodes.defaults.json              # 默认入站节点定义
│   ├── render_3x_ui_manifest.py         # 合并默认值 + 环境变量 → manifest JSON
│   ├── apply_3x_ui_state.py            # 将 manifest 写入 x-ui SQLite 数据库
│   ├── bootstrap_3x_ui.sh              # 主编排脚本
│   ├── deploy_remote.sh                # 本地 → 远端的部署入口
│   └── sync_3x_ui_upstream.sh          # 获取上游最新版本
└── tests/
    ├── test_bootstrap_3x_ui.py          # 单元测试 + Docker 集成测试
    └── test_sync_3x_ui_upstream.py      # 上游同步测试
```

## 更新上游版本

```bash
# 1. 检查上游新版本
bash scripts/vps/sync_3x_ui_upstream.sh

# 2. 运行本地测试
uv run python -m unittest discover tests -v

# 3. 部署更新
bash scripts/vps/deploy_remote.sh
```

## 本地开发与测试

### 单元测试（无需 Docker）

```bash
uv run python -m unittest discover tests -v
```

### Docker 集成测试

测试套件包含一个 Docker 集成测试，它会：
- 拉取真实的 `3x-ui` 镜像
- 用临时卷启动容器
- 渲染并应用配置
- 验证 SQLite 数据库中包含预期的面板设置和节点

```bash
# 需要 Docker（如 Docker Desktop、OrbStack）
uv run python -m unittest tests.test_bootstrap_3x_ui.Bootstrap3XUITest.test_docker_integration -v
```

### 本地模拟完整部署

```bash
sudo bash scripts/vps/bootstrap_3x_ui.sh bootstrap-local $PWD/.env
```

## 配置参考

完整配置项见 [`.env.example`](.env.example)：

| 变量 | 说明 | 默认值 |
|---|---|---|
| `SERVER_HOST` | VPS IP 或域名 | *（必填）* |
| `PANEL_USERNAME` | 面板登录用户名 | `admin` |
| `PANEL_PASSWORD` | 面板登录密码 | *（必填）* |
| `PANEL_PORT` | 面板 Web 端口 | `22829` |
| `PANEL_BASE_PATH` | 面板 URL 路径前缀 | `panel` |
| `PANEL_LISTEN_IP` | 面板监听地址 | `127.0.0.1` |
| `MAIN_PORT` | 主 VLESS 端口 | `443` |
| `ENABLE_XHTTP` | 启用 xHTTP 入站 | `true` |
| `XHTTP_PORT` | xHTTP 入站端口 | `3443` |

## 许可证

MIT
