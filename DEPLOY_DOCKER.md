# Deploy ACCA TOOLS dengan Docker

Alur: `git push` ke `main` → GitHub Actions build image → simpan di GHCR
(`ghcr.io/imbank8993/acca-tools`) → SSH ke VPS → `docker compose pull` + `up -d`.
VPS tidak lagi build/pip install, dan webhook aaPanel + service systemd lama tidak dipakai.

## Sekali saja di VPS

```bash
mkdir -p /www/wwwroot && cd /www/wwwroot
git clone https://github.com/imbank8993/acca-tools.git
cd acca-tools
cat > .env <<EOF
FLASK_SECRET_KEY=$(openssl rand -hex 32)
ACCA_APP_URL=https://acca.icgowa.sch.id
# Samakan dengan TOOLS_SSO_SECRET di .env aplikasi acca
TOOLS_SSO_SECRET=
# Opsional
# GUNICORN_CMD_ARGS=--workers=2
# TOOLS_MEMORY=4g
# TOOLS_CPUS=2.0
EOF
chmod 600 .env
```

Jangan isi `--bind` di `GUNICORN_CMD_ARGS`: kontainer selalu listen `0.0.0.0:3004`
di dalam, dan compose hanya membuka `127.0.0.1:3004` di host.

## GitHub Secrets (repo acca-tools)

`VPS_HOST`, `VPS_USERNAME`, `VPS_SSH_KEY` — sama dengan repo acca/acca-cbt.
Opsional: `VPS_PORT`, `VPS_APP_DIR` (default `/www/wwwroot/acca-tools`).

## Reverse proxy (aaPanel)

`acca-tools.icgowa.sch.id` → `http://127.0.0.1:3004`
(Nginx: `client_max_body_size` cukup besar, `proxy_read_timeout 720s`).

## Perintah berguna

```bash
cd /www/wwwroot/acca-tools
docker compose ps
docker compose logs -f --tail=100
docker compose restart
```
