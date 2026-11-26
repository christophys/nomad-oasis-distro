# Upgrading the Oasis on 141.20.44.114

The Oasis runs from `/data-pool` on the server. This distribution adds the
inlineHolo, fit4DSTEM and EMingest plugins (dashboards and actions) to NOMAD 2.0.1.

## Changes against the template

| file | change |
|---|---|
| `pyproject.toml` | the three plugins, pinned to commits |
| `docker-compose.yaml` | `cpu_worker` service enabled (runs the actions); OAuth callback on 141.20.44.114 |
| `.github/workflows/docker-publish.yml` | builds the `cpu-action` image |
| `configs/nomad.yaml` | `api_host: "141.20.44.114"` |
| `configs/nginx_base_conf` | `location /backend/dashboards/` with websocket headers (without it the dashboards stay blank) |

## 1. Back up

```bash
cd /data-pool
docker compose ps
sudo tar czf ~/oasis-config-$(date +%F).tgz docker-compose.yaml configs .env* 2>/dev/null
docker exec nomad_oasis_mongo mongodump -d nomad_oasis_v1 -o /backup
```
Do not delete anything in `.volumes/` (uploaded files are in `.volumes/fs`).

## 2. Images

The images are built by GitHub Actions on every push to `main`:
`ghcr.io/christophys/nomad-oasis-distro` (app), `/jupyter`, `/cpu-action`.
Make the packages public, or log in on the server:
`echo <PAT with read:packages> | docker login ghcr.io -u christophys --password-stdin`.

## 3. Switch over

```bash
cd /data-pool
docker compose down
git clone https://github.com/christophys/nomad-oasis-distro /tmp/distro
cp /tmp/distro/docker-compose.yaml .
cp -r /tmp/distro/configs /tmp/distro/scripts .
[ -f .env ] || bash scripts/generate-env.sh     # keep existing .env files
sudo chown -R 1000 .volumes
docker compose pull
docker compose up -d
docker compose ps
```

## 4. Rebuild the search index (when coming from NOMAD < 2.0)

NOMAD 2.0 uses Elasticsearch 9 with a new volume:
```bash
docker compose exec app python -m nomad.cli admin uploads index --parallel 4 --print-progress 10
```
After checking the entries in the GUI: `docker volume rm nomad_oasis_elastic`.

## 5. Check

```bash
curl http://141.20.44.114/backend/alive
curl http://141.20.44.114/backend/dashboards/emingest/healthz
curl http://141.20.44.114/backend/dashboards/inlineholo/healthz
curl http://141.20.44.114/backend/dashboards/fit4dstem/healthz
```
URLs now start with `/backend/` instead of `/nomad-oasis/` (old links are redirected).

## Updating a plugin later

Change its commit hash in `pyproject.toml`, push, wait for the images, then on the
server `docker compose pull && docker compose up -d`.

## Optional: EMingest reading data on the server

Add to the `app` service: `EMINGEST_LOCAL_ROOTS: /data` under `environment:` and the
folder as a volume (e.g. `- /data-pool/microscope-data:/data:ro`).
