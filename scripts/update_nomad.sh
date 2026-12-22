#!/usr/bin/env bash
# Update the NOMAD Oasis to the latest images of github.com/christophys/nomad-oasis-distro (NOMAD, plugins,
# dashboards EMingest / inlineHolo / fit4DSTEM / fitLARBED, NORTH tools), re-apply the two-host fixes and restart.
#
# Run from anywhere (e.g. your home directory):    bash update_nomad.sh
# It continues in the background, so you can log out right away.  Progress:
#     tail -f ~/nomad-update.log          result:  cat ~/nomad-update.status
# Options:  --foreground  (do not detach)   --no-prune  (keep the old images)
#           --restart     (restart the app and the workers even if there is no new image)
# Without new images (and no changed configuration) nothing is restarted: the log then says which image the app
# runs and since when.
# Environment: OASIS_DIR (default /data-pool), APP_WAIT_MIN (default 40: how long to wait for the app)
set -uo pipefail

OASIS_DIR="${OASIS_DIR:-/data-pool}"
APP_WAIT_MIN="${APP_WAIT_MIN:-40}"
LOG="$HOME/nomad-update.log"
STATUS="$HOME/nomad-update.status"
LOCK="$HOME/.nomad-update.lock"
RAW="https://raw.githubusercontent.com/christophys/nomad-oasis-distro/main/scripts"
HOSTS="elabftw.physik.hu-berlin.de nomad.physik.hu-berlin.de"
PRUNE=1; FOREGROUND=0; FORCE=0
for a in "$@"; do
  case "$a" in --no-prune) PRUNE=0 ;; --foreground) FOREGROUND=1 ;; --restart|--force) FORCE=1 ;; esac
done

# ------------------------------------------------------------------ newest version of this script
if [[ -z "${NOMAD_UPDATE_DETACHED:-}" && -z "${NOMAD_UPDATE_SELF:-}" ]]; then
  me="$(readlink -f "$0")"
  if curl -fsSL "$RAW/update_nomad.sh" -o "$me.new" 2>/dev/null && bash -n "$me.new" && ! cmp -s "$me" "$me.new"; then
    mv -f "$me.new" "$me"; chmod +x "$me"
    echo "update_nomad.sh was updated to the newest version from the repo"
    NOMAD_UPDATE_SELF=1 exec bash "$me" "$@"
  fi
  rm -f "$me.new"
fi

# ------------------------------------------------------------------ detach (survives logout)
if [[ $FOREGROUND == 0 && -z "${NOMAD_UPDATE_DETACHED:-}" ]]; then
  [[ -f "$LOG" ]] && mv -f "$LOG" "$LOG.previous"
  NOMAD_UPDATE_DETACHED=1 setsid nohup bash "$(readlink -f "$0")" "$@" > "$LOG" 2>&1 < /dev/null &
  echo "Update started in the background (PID $!). You can log out now."
  echo "  progress:  tail -f $LOG"
  echo "  result:    cat $STATUS"
  exit 0
fi

exec 9> "$LOCK"
if ! flock -n 9; then echo "Another update is running (lock $LOCK)."; exit 1; fi

T0=$(date +%s)
log()  { echo "[$(date '+%F %T')] $*"; }
fail() { log "FAILED: $*"; echo "FAILED $(date '+%F %T'): $*  (see $LOG)" > "$STATUS"; exit 1; }
echo "RUNNING since $(date '+%F %T') (see $LOG)" > "$STATUS"

cd "$OASIS_DIR" || fail "no folder $OASIS_DIR"
COMPOSE=docker-compose.yml; [[ -f $COMPOSE ]] || COMPOSE=docker-compose.yaml
[[ -f $COMPOSE ]] || fail "no docker-compose.yml in $OASIS_DIR"
dc() { docker compose -f "$COMPOSE" "$@"; }
docker info > /dev/null 2>&1 || fail "docker is not usable by $(whoami)"

# ------------------------------------------------------------------ 1. disk space
log "== 1. disk space"
df -h / /var/lib/docker "$OASIS_DIR" 2>/dev/null | sort -u
free_gb=$(df -BG --output=avail /var/lib/docker 2>/dev/null | tail -1 | tr -dc '0-9')
if [[ -n "$free_gb" && "$free_gb" -lt 25 ]]; then
  log "only ${free_gb} GB free for docker: removing unused images first"
  docker image prune -f
fi

# ------------------------------------------------------------------ 2. host fixes (files only)
log "== 2. two-host fixes (configs/nginx_*_conf, $COMPOSE)"
mkdir -p scripts
if curl -fsSL "$RAW/fix_two_hosts.sh" -o scripts/fix_two_hosts.sh.new; then
  mv -f scripts/fix_two_hosts.sh.new scripts/fix_two_hosts.sh
else
  rm -f scripts/fix_two_hosts.sh.new
  log "could not download fix_two_hosts.sh, using the copy in $OASIS_DIR/scripts"
fi
[[ -f scripts/fix_two_hosts.sh ]] || fail "scripts/fix_two_hosts.sh missing"
OASIS_DIR="$OASIS_DIR" bash scripts/fix_two_hosts.sh --files-only || fail "fix_two_hosts.sh"

# ------------------------------------------------------------------ 3. pull the new images
# the image the app runs now, and the one its tag points to
app_running_image() { docker inspect -f '{{.Image}}' "$(dc ps -q app 2>/dev/null)" 2>/dev/null; }
app_tag_image() {
  local ref; ref=$(dc config --images 2>/dev/null | grep -m1 -E 'nomad-oasis-distro(:|$)')
  [[ -n "$ref" ]] && docker image inspect -f '{{.Id}} {{.Created}}' "$ref" 2>/dev/null
}
BEFORE=$(app_running_image)
log "== 3. pulling images (NOMAD with plugins and dashboards, NORTH tools)"
for i in 1 2 3; do
  dc pull --quiet && break
  log "pull failed (attempt $i), retrying in 60 s"; sleep 60
  [[ $i == 3 ]] && fail "docker compose pull"
done
# images of the NORTH tools (started by the hub on demand) -- from configs/nomad.yaml
for img in $(grep -oE 'image:[[:space:]]*[^[:space:]#]+' configs/nomad.yaml 2>/dev/null | awk '{print $2}' | sort -u); do
  log "   tool image $img"
  docker pull --quiet "$img" > /dev/null || log "   (could not pull $img -- keeping the old one)"
done

# ------------------------------------------------------------------ 4. restart
read -r TAG_ID TAG_CREATED <<< "$(app_tag_image)"
if [[ -n "$TAG_ID" && "$TAG_ID" == "$BEFORE" && $FORCE == 0 ]]; then
  since=$(docker inspect -f '{{.State.StartedAt}}' "$(dc ps -q app)" 2>/dev/null | cut -c1-19 | tr T ' ')
  log "   no new image: the app already runs the newest one (built ${TAG_CREATED:0:19}, app running since $since UTC)"
  log "   -> nothing to restart; use  bash update_nomad.sh --restart  to restart the app and the workers anyway"
elif [[ -n "$TAG_ID" && "$TAG_ID" == "$BEFORE" ]]; then
  log "   no new image (built ${TAG_CREATED:0:19}); --restart: the app and the workers are restarted anyway"
elif [[ -n "$TAG_ID" ]]; then
  log "   new image for the app (built ${TAG_CREATED:0:19}): the app and the workers will be restarted"
fi
log "== 4. restarting (containers with new images or configuration are recreated)"
# NB: "docker compose up" returns an error when the app is not yet healthy within its health-check time
# ("dependency failed to start: container nomad_oasis_app is unhealthy") -- normal while NOMAD starts up.
# The services that wait for the app are started again below, once it is ready.
if ! dc up -d --remove-orphans; then
  log "docker compose up reported an error (usually: the app is still starting) -- waiting for the app"
fi
if [[ $FORCE == 1 ]]; then
  # only NOMAD itself (app, workers); databases, search index and temporal keep running
  svc=$(dc config --services 2>/dev/null | grep -xE 'app|worker|cpu_worker|.*_worker' | tr '\n' ' ')
  log "   --restart: recreating $svc"
  dc up -d --no-deps --force-recreate $svc || log "docker compose up --force-recreate reported an error -- waiting for the app"
fi

# ------------------------------------------------------------------ 5. wait for the app
log "== 5. waiting for the app (up to $APP_WAIT_MIN min; usually 5-15)"
deadline=$(( $(date +%s) + APP_WAIT_MIN * 60 ))
state=""; app_ok=0
first_host=${HOSTS%% *}
while :; do
  cid=$(dc ps -q app 2>/dev/null)
  state=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$cid" 2>/dev/null)
  if [[ "$state" == "healthy" ]]; then app_ok=1; break; fi
  # no health check in this docker-compose.yml: "running" + the API answers
  if [[ "$state" == "running" ]] && \
     [[ $(curl -s -o /dev/null -w '%{http_code}' "https://$first_host/backend/alive") == 200 ]]; then app_ok=1; break; fi
  if [[ $(date +%s) -gt $deadline ]]; then
    log "WARNING: app not ready after $APP_WAIT_MIN min (state: ${state:-none}) -- restarting north and proxy anyway"
    dc ps
    dc logs --tail 60 app
    break
  fi
  log "   app: ${state:-starting} ..."
  sleep 60
done
[[ $app_ok == 1 ]] && log "app is ready after $(( ($(date +%s) - T0) / 60 )) min"

# NOMAD keeps its /info answer (with the list of plugins and dashboards the GUI shows) for a day in MongoDB:
# without clearing it, new dashboards appear only the next day
log "== clearing NOMAD's cache (list of plugins and dashboards)"
dc exec -T app python -c 'from nomad import infrastructure; infrastructure.setup_mongo()
from nomad.mongo.cache import MongoCache; print("   removed", MongoCache.objects.delete(), "cache entries")' \
  || log "WARNING: could not clear the cache"

# NORTH and the proxy once more, now that the app answers (hub login, fresh config.js)
log "== starting the remaining services, restarting north and proxy (in $OASIS_DIR)"
dc up -d --remove-orphans || log "WARNING: docker compose up -d failed again"
dc restart north proxy || log "WARNING: docker compose restart north proxy failed"
sleep 20

# ------------------------------------------------------------------ 6. checks
log "== 6. checks"
problems=0
[[ $app_ok == 1 ]] || problems=$((problems + 1))
dc exec -T proxy nginx -t || problems=$((problems + 1))
for h in $HOSTS; do
  alive=$(curl -s -o /dev/null -w '%{http_code}' "https://$h/backend/alive")
  api=$(curl -s "https://$h/config.js" | grep -o '"api_host": "[^"]*"' | head -1)
  cb=$(curl -s -o /dev/null -D - "https://$h/backend/north/hub/oauth_login?next=" | tr -d '\r' \
       | grep -i '^location:' | grep -o 'redirect_uri=[^&]*' \
       | python3 -c 'import sys, urllib.parse as u; print(u.unquote(sys.stdin.read().strip()))' 2>/dev/null)
  log "   $h: alive $alive | $api | NORTH $cb"
  [[ "$alive" == "200" ]] || problems=$((problems + 1))
  [[ "$api" == *"$h"* ]] || problems=$((problems + 1))
  [[ -z "$cb" || "$cb" == *"$h"* ]] || problems=$((problems + 1))
done
h1=${HOSTS%% *}
for d in emingest inlineholo fit4dstem fitlarbed; do
  code=$(curl -s -o /dev/null -w '%{http_code}' "https://$h1/backend/dashboards/$d/healthz")
  log "   dashboard $d: $code"
  [[ "$code" == "200" ]] || problems=$((problems + 1))
done
if [[ "$(dc logs --since 2h app 2>/dev/null | grep -c 'failed to mount dashboard')" != "0" ]]; then
  log "   dashboards that NOMAD could not mount:"
  dc logs --since 2h app 2>/dev/null | grep -A3 'failed to mount dashboard' | tail -20
  problems=$((problems + 1))
fi
vers=$(dc exec -T app python -c '
import importlib.metadata as m
out = []
for p in ("nomad-lab", "emingest", "inlineholo", "fit4dstem", "fitlarbed", "torch", "pynxtools", "pynxtools-em"):
    try:
        out.append(f"{p} {m.version(p)}")
    except m.PackageNotFoundError:
        pass
print(", ".join(out))
' 2>/dev/null)
log "   versions: ${vers:-?}"
dc ps --format 'table {{.Service}}\t{{.Status}}'

# ------------------------------------------------------------------ 7. clean up
if [[ $PRUNE == 1 ]]; then
  log "== 7. removing replaced images"
  docker image prune -f
fi
df -h /var/lib/docker 2>/dev/null | tail -1

mins=$(( ($(date +%s) - T0) / 60 ))
if [[ $problems -gt 0 ]]; then
  echo "DONE WITH $problems PROBLEM(S) $(date '+%F %T') after $mins min -- see $LOG" > "$STATUS"
  log "finished with $problems problem(s) after $mins min"
else
  echo "OK $(date '+%F %T') after $mins min. ${vers:-}" > "$STATUS"
  log "finished OK after $mins min"
fi
