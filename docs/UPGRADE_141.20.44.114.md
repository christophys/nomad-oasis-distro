# Upgrading the Oasis on 141.20.44.114

The Oasis runs from `/data-pool` on the server. This distribution adds the
inlineHolo, fit4DSTEM and EMingest plugins (dashboards and actions) to NOMAD 2.0.1.

## Changes against the template

| file | change |
|---|---|
| `pyproject.toml` | the three plugins, pinned to commits |
| `docker-compose.yaml` | `cpu_worker` service enabled (runs the actions); `configs/nomad.yaml` mounted into all NOMAD services; API port 443 and OAuth callback on https://elabftw.physik.hu-berlin.de |
| `.github/workflows/docker-publish.yml` | builds the `cpu-action` image |
| `configs/nomad.yaml` | `api_host: "elabftw.physik.hu-berlin.de"`, `api_port: 443`, `https: true` |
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

## HTTPS

The Oasis is served over HTTPS as https://elabftw.physik.hu-berlin.de. The `proxy` service in
`docker-compose.yaml` of the server mounts `configs/nginx_https.conf` and the TLS certificate (see the template
README, "Configuring Secure HTTP and HTTPS Connections"). Keep these lines when copying a new
`docker-compose.yaml` to the server.

`configs/nomad.yaml` is mounted into the app and the workers: after editing it, restart them with
`docker compose restart app worker cpu_worker` (the app needs several minutes to start).

## Where the data of this Oasis are

The installation before the upgrade ran from `/data-pool/nomad_data`. Its data stay there:

* files (uploads, Jupyter work folders): `/data-pool/nomad_data/.volumes/fs`. The server's `docker-compose.yaml`
  mounts this folder (`- /data-pool/nomad_data/.volumes/fs:/app/.volumes/fs`) and sets
  `NOMAD_FS_EXTERNAL_WORKING_DIRECTORY: "/data-pool/nomad_data"` for the app (north mounts uploads into the
  Jupyter containers with this path); files must belong to user 1000;
* database: `nomad_v1` in the volume `nomad_oasis_mongo` (`mongo.db_name` in `configs/nomad.yaml`).

Keep these lines when copying a new `docker-compose.yaml` to the server.

## 5. Check

```bash
curl https://elabftw.physik.hu-berlin.de/backend/alive
curl https://elabftw.physik.hu-berlin.de/backend/dashboards/emingest/healthz
curl https://elabftw.physik.hu-berlin.de/backend/dashboards/inlineholo/healthz
curl https://elabftw.physik.hu-berlin.de/backend/dashboards/fit4dstem/healthz
```
URLs now start with `/backend/` instead of `/nomad-oasis/` (old links are redirected).

## Package overrides

`[tool.uv] override-dependencies` in `pyproject.toml` (and `uv-overrides.txt` for the plugin tests of the CI):

* `zarr>=3.1`: abTEM (fit4DSTEM's Bloch-wave analysis, extra `bloch`) needs zarr 3, while pyxem (through
  pynxtools-em) declares zarr<3. The plugins' tests pass with zarr 3; rosettasciio's `.zspy` format is the one
  reader that still needs zarr 2.
* `pynxtools` from the commit of FAIRmat-NFDI/pynxtools#911 (validation without copying the data arrays). Once
  a pynxtools release contains it, remove the override and the `pynxtools @ git+...` line of the plugins.

## Updating a plugin later

Change its commit hash in `pyproject.toml`, push, wait for the images, then on the
server `docker compose pull && docker compose up -d`.

## Optional: EMingest reading data on the server

Add to the `app` service: `EMINGEST_LOCAL_ROOTS: /data` under `environment:` and the
folder as a volume (e.g. `- /data-pool/microscope-data:/data:ro`).
