# 3x-ui Fast Start

[中文文档](./README_ZH.md)

> An independent, one-command installer for [3x-ui](https://github.com/MHSanaei/3x-ui). This is **not** a fork — it wraps the official Docker image with declarative configuration management and automated deployment.

## Features

- **One-command deployment** — deploy a fully configured 3x-ui panel to any VPS from your laptop
- **Docker-based** — runs the official `ghcr.io/mhsanaei/3x-ui` image via Docker Compose
- **Declarative configuration** — panel settings & inbound nodes defined as JSON templates + env vars
- **Idempotent** — re-run at any time to converge configuration; safe for updates
- **Version-pinned upstream** — controlled updates via `upstream.version`, not blind `master` tracking
- **Security-first** — panel listens on `127.0.0.1` by default (SSH tunnel access), UFW auto-configured, fail2ban enabled

## Prerequisites

**Local machine:** Python 3.10+, `uv`, SSH access to your VPS

**Remote VPS:** Ubuntu 22/24 with root SSH access (everything else is installed automatically)

## Quick Start

### 1. Configure

```bash
cp .env.example .env
# Edit .env — fill in your SERVER_HOST, passwords, UUIDs, Reality keys, etc.
```

### 2. Deploy

```bash
bash scripts/vps/deploy_remote.sh
```

This will:
1. Push scripts and config to the remote server
2. Install Docker, fail2ban, UFW, and other dependencies
3. Start the 3x-ui container with your pinned version
4. Apply panel credentials, port, path, and inbound nodes to the database
5. Configure firewall rules
6. Print your panel access info and VLESS links

### 3. Access Panel

The panel only listens on `127.0.0.1`. Use an SSH tunnel:

```bash
ssh -N -L 22829:127.0.0.1:22829 root@your-server-ip
# Then open: http://127.0.0.1:22829/panel/
```

## Project Structure

```
.
├── .env.example                          # Safe env template (copy to .env)
├── pyproject.toml                        # Python project config (uv)
├── scripts/vps/
│   ├── upstream.version                  # Pinned upstream image tag
│   ├── docker-compose.yml.template       # Compose template
│   ├── nodes.defaults.json              # Default inbound node definitions
│   ├── render_3x_ui_manifest.py         # Merges defaults + env → manifest JSON
│   ├── apply_3x_ui_state.py            # Writes manifest into x-ui SQLite DB
│   ├── bootstrap_3x_ui.sh              # Main orchestration script
│   ├── deploy_remote.sh                # Local → remote deployment entry point
│   └── sync_3x_ui_upstream.sh          # Fetch latest upstream version
└── tests/
    ├── test_bootstrap_3x_ui.py          # Unit + Docker integration tests
    └── test_sync_3x_ui_upstream.py      # Upstream sync tests
```

## Updating Upstream Version

```bash
# 1. Check for new upstream release
bash scripts/vps/sync_3x_ui_upstream.sh

# 2. Run local tests
uv run python -m unittest discover tests -v

# 3. Deploy the update
bash scripts/vps/deploy_remote.sh
```

## Local Development & Testing

### Unit Tests (no Docker required)

```bash
uv run python -m unittest discover tests -v
```

### Docker Integration Test

The test suite includes a Docker integration test that:
- Pulls the real `3x-ui` image
- Starts a container with a temporary volume
- Renders and applies configuration
- Verifies the SQLite database contains expected panel settings and nodes

```bash
# Requires Docker (e.g. Docker Desktop, OrbStack)
uv run python -m unittest tests.test_bootstrap_3x_ui.Bootstrap3XUITest.test_docker_integration -v
```

### Local Bootstrap (simulate full deployment)

```bash
sudo bash scripts/vps/bootstrap_3x_ui.sh bootstrap-local $PWD/.env
```

## Configuration Reference

See [`.env.example`](.env.example) for all available configuration options including:

| Variable | Description | Default |
|---|---|---|
| `SERVER_HOST` | VPS IP or domain | *(required)* |
| `PANEL_USERNAME` | Panel login username | `admin` |
| `PANEL_PASSWORD` | Panel login password | *(required)* |
| `PANEL_PORT` | Panel web port | `22829` |
| `PANEL_BASE_PATH` | Panel URL base path | `panel` |
| `PANEL_LISTEN_IP` | Panel listen address | `127.0.0.1` |
| `MAIN_PORT` | Primary VLESS port | `443` |
| `ENABLE_XHTTP` | Enable xHTTP inbound | `true` |
| `XHTTP_PORT` | xHTTP inbound port | `3443` |

## License

MIT
