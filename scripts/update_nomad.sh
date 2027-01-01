#!/usr/bin/env bash
# Update the NOMAD Oasis to the latest images of github.com/christophys/nomad-oasis-distro (NOMAD, plugins,
# dashboards EMingest / Data Assistant / inlineHolo / fit4DSTEM / fitLARBED / QSTEM, NORTH tools) and restart what changed.
#
# Run in the Oasis folder (the one with docker-compose.yaml), or anywhere with OASIS_DIR=<that folder>:
#     bash update_nomad.sh
# It continues in the background, so you can log out right away.  Progress:
#     tail -f ~/nomad-update.log          result:  cat ~/nomad-update.status
# Options:  --foreground  (do not detach)   --no-prune  (keep the old images)
#           --restart     (restart the app and the workers even if there is no new image)
#           --dashboards  (only the code of the dashboards, without restarting NOMAD; see below)
# Without new images (and no changed configuration) nothing is restarted: the log then says which image the app
# runs and since when.
# --dashboards: pulls the new app image and unpacks the dashboards' packages (EMingest, Data Assistant, inlineHolo,
# fit4DSTEM, fitLARBED, QSTEM) into a folder of the running app (/tmp/nomad-dashboards/<image>), together with every other
# package that is new or changed in the image (e.g. a newer pynxtools plugin), and lets each dashboard start a second
# Solara server with that code: new page loads get the new version, open sessions stay on the old one until they are
# closed. The other packages are used by the dashboards only: NOMAD itself (API, GUI, schemas, actions, workers)
# keeps running unchanged with its old packages. A dashboard that the running NOMAD does not have yet appears only
# after a normal update. The next normal update recreates the app from the image.
# Environment: OASIS_DIR (default: the current folder if it has a docker-compose.y(a)ml, else /data-pool),
#   NOMAD_HOSTS (host names to check after the update; default: the line "# nomad_hosts: ..." of
#   configs/nginx_maps_conf, written by scripts/set_host.sh, else services.api_host of configs/nomad.yaml),
#   APP_WAIT_MIN (default 40: how long to wait for the app)
set -uo pipefail

if [[ -z "${OASIS_DIR:-}" ]]; then
  if [[ -f docker-compose.yml || -f docker-compose.yaml ]]; then OASIS_DIR="$PWD"; else OASIS_DIR=/data-pool; fi
fi
export OASIS_DIR
APP_WAIT_MIN="${APP_WAIT_MIN:-40}"
LOG="$HOME/nomad-update.log"
STATUS="$HOME/nomad-update.status"
LOCK="$HOME/.nomad-update.lock"
RAW="https://raw.githubusercontent.com/christophys/nomad-oasis-distro/main/scripts"
PRUNE=1; FOREGROUND=0; FORCE=0; DASH=0
for a in "$@"; do
  case "$a" in --no-prune) PRUNE=0 ;; --foreground) FOREGROUND=1 ;; --restart|--force) FORCE=1 ;;
               --dashboards) DASH=1 ;; esac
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
# the host names of this Oasis
HOSTS="${NOMAD_HOSTS:-}"
[[ -n "$HOSTS" ]] || HOSTS=$(sed -n 's/^# nomad_hosts:[[:space:]]*//p' configs/nginx_maps_conf 2>/dev/null | head -1)
[[ -n "$HOSTS" ]] || HOSTS=$(sed -n 's/^[[:space:]]*api_host:[[:space:]]*"\{0,1\}\([^"[:space:]#]*\).*/\1/p' configs/nomad.yaml 2>/dev/null | head -1)
# the HU server, set up before set_host.sh existed
[[ "$HOSTS" == "elabftw.physik.hu-berlin.de" ]] && HOSTS="elabftw.physik.hu-berlin.de nomad.physik.hu-berlin.de"
[[ -n "$HOSTS" ]] || fail "no host name: set NOMAD_HOSTS or run scripts/set_host.sh"
docker info > /dev/null 2>&1 || fail "docker is not usable by $(whoami)"

# the image the app runs now, and the one its tag points to
app_running_image() { docker inspect -f '{{.Image}}' "$(dc ps -q app 2>/dev/null)" 2>/dev/null; }
app_tag_image() {
  local ref; ref=$(dc config --images 2>/dev/null | grep -m1 -E 'nomad-oasis-distro(:|$)')
  [[ -n "$ref" ]] && docker image inspect -f '{{.Id}} {{.Created}}' "$ref" 2>/dev/null
}

# ------------------------------------------------------------------ --dashboards: only the dashboards' code
DASH_DISTS="emingest inlineholo fit4dstem fitlarbed nomad-data-assistant qstem"
DASH_IDS="emingest inlineholo fit4dstem fitlarbed data-assistant qstem"      # their Solara servers / URL paths
ND=/tmp/nomad-dashboards
# name==version@commit of every installed distribution (without the dashboards' own)
PY_DISTS='
import importlib.metadata as m, json, re, sys
skip = set(sys.argv[1:])
out = set()
for d in m.distributions():
    n = re.sub(r"[-_.]+", "-", (d.metadata["Name"] or "").lower())
    if not n or n in skip:
        continue
    c = ""
    try:
        c = json.loads(d.read_text("direct_url.json") or "{}").get("vcs_info", {}).get("commit_id", "")
    except Exception:
        pass
    out.add(f"{n}=={d.version}" + (f"@{c[:12]}" if c else ""))
print("\n".join(sorted(out)))
'
# a tar (to stdout) of the files of the dashboards' distributions, relative to site-packages
PY_TAR='
import importlib.metadata as m, io, os, sys, tarfile
t = tarfile.open(fileobj=sys.stdout.buffer, mode="w|")
for name in sys.argv[1:]:
    d = m.distribution(name)
    for f in d.files or []:
        if str(f).startswith(".."):
            continue
        p = str(d.locate_file(f))
        if os.path.isfile(p):
            t.add(p, arcname=str(f))
t.close()
'
PY_VERS='
import importlib.metadata as m, sys
out = []
for p in sys.argv[1:]:
    try:
        out.append(f"{p} {m.version(p)}")
    except m.PackageNotFoundError:
        out.append(f"{p} (not installed)")
print(", ".join(out))
'

dashboards_update() {
  log "== dashboards only: pulling the app image"
  local before tag created short dir cur img new_d old_d
  before=$(app_running_image)
  [[ -n "$before" ]] || fail "the app does not run: use  bash update_nomad.sh"
  dc pull --quiet app || fail "docker compose pull app"
  read -r tag created <<< "$(app_tag_image)"
  [[ -n "$tag" ]] || fail "could not find the app image"
  short=${tag#sha256:}; short=${short:0:12}
  dir="$ND/$short"
  cur=$(dc exec -T app cat "$ND/current" 2>/dev/null | tr -d '\r')
  if [[ "$tag" == "$before" ]]; then
    log "   no new image: the app already runs the newest one (built ${created:0:19}) -> nothing to do"
    echo "OK $(date '+%F %T'): no new image" > "$STATUS"; exit 0
  fi
  if [[ "$cur" == "$dir" ]]; then
    log "   the dashboards already run the code of this image (built ${created:0:19}) -> nothing to do"
    echo "OK $(date '+%F %T'): dashboards already current" > "$STATUS"; exit 0
  fi
  log "   new image built ${created:0:19}"
  # the running dashboards must know how to take new code (plugins from 22 Dec 2026 on)
  local ok; ok=$(dc exec -T app python -c '
import importlib
mods = ("emingest_nomad", "inlineholo_nomad", "fit4dstem_nomad", "fitlarbed_nomad")
print("OK" if all(hasattr(importlib.import_module(m + ".dashboards.solara_proxy"), "read_overlay") for m in mods)
      else "OLD")' 2>/dev/null | tr -d '\r' | tail -1)
  [[ "$ok" == "OK" ]] || \
    fail "the running dashboards cannot be updated in place yet: run one normal update first (bash update_nomad.sh)"
  # dashboards the running NOMAD does not have yet (they need a normal update to be mounted)
  local run_ids="" missing="" i=0 d n
  local ids=($DASH_IDS) mods=(emingest_nomad inlineholo_nomad fit4dstem_nomad fitlarbed_nomad data_assistant_nomad qstem_nomad)
  for d in "${ids[@]}"; do
    n=${mods[$i]}; i=$((i + 1))
    if dc exec -T app python -c "import importlib.util, sys; sys.exit(importlib.util.find_spec('$n') is None)" \
         > /dev/null 2>&1; then run_ids="$run_ids $d"; else missing="$missing $d"; fi
  done
  img="docker run --rm --entrypoint python $tag"
  new_d=$($img -c "$PY_DISTS" $DASH_DISTS) || fail "could not list the packages of the new image"
  old_d=$(dc exec -T app python -c "$PY_DISTS" $DASH_DISTS | tr -d '\r') || fail "could not list the packages of the app"
  # packages that are new or changed in the image: they go into the overlay too (used by the dashboards only)
  local extra=""
  if [[ "$new_d" != "$old_d" ]]; then
    log "   other packages changed in the new image as well (- running, + new):"
    diff <(echo "$old_d") <(echo "$new_d") | grep '^[<>]' | sed 's/^</     -/; s/^>/     +/' | head -60
    extra=$(comm -13 <(echo "$old_d" | sort) <(echo "$new_d" | sort) | sed 's/==.*//' | sort -u | tr '\n' ' ')
    if echo " $extra " | grep -q ' nomad-lab '; then
      log "   NOTE: NOMAD itself (nomad-lab) changed: the dashboards get the new version, NOMAD keeps the old one"
    fi
    log "   these go into the dashboards' code as well: $extra"
    log "   NOMAD itself keeps running with its old packages; a normal update (bash update_nomad.sh) brings them there"
  fi
  log "   dashboards now:  $(dc exec -T app python -c "$PY_VERS" $DASH_DISTS | tr -d '\r')"
  log "   dashboards new:  $($img -c "$PY_VERS" $DASH_DISTS)"
  log "== unpacking the new dashboard code into the app ($dir)"
  $img -c "$PY_TAR" $DASH_DISTS $extra | dc exec -T -u 0 app sh -c "
    set -e; umask 022; mkdir -p $ND; chmod 755 $ND; rm -rf $dir.tmp; mkdir $dir.tmp; tar -x -C $dir.tmp
    chmod -R go-w $dir.tmp; rm -rf $dir; mv $dir.tmp $dir" || fail "unpacking into the app"
  dc exec -T -u 0 app sh -c "
    set -e; for d in $ND/*/; do [ \"\${d%/}\" = $dir ] || [ \"\${d%/}\" = \"$cur\" ] || rm -rf \"\$d\"; done
    echo $dir > $ND/current.tmp; chmod 644 $ND/current.tmp; mv $ND/current.tmp $ND/current" || fail "switching"
  log "   size of the new code: $(dc exec -T app du -sh "$dir" 2>/dev/null | cut -f1 | tr -d '\r')"
  log "== waiting for the dashboards to start their new version (open sessions keep the old one)"
  dc exec -T app python -c '
import glob, os, sys, time
names = sys.argv[1:]
t0 = os.stat("'"$ND/current"'").st_mtime
left, t_end = set(names), time.time() + 300
while left and time.time() < t_end:
    for n in sorted(left):
        ports = glob.glob(f"/tmp/solara-{n}-*.lock.port")
        if ports and max(os.stat(p).st_mtime for p in ports) >= t0:
            print(f"   {n}: new version runs", flush=True)
            left.discard(n)
    time.sleep(2)
for n in sorted(left):
    print(f"   {n}: NOT switched within 5 min (see: docker logs nomad_oasis_app)", flush=True)
sys.exit(len(left))' $run_ids
  local problems=$?
  local h1=${HOSTS%% *} code
  for d in $run_ids; do
    code=$(curl -s -o /dev/null -w '%{http_code}' "https://$h1/backend/dashboards/$d/")
    log "   dashboard $d: $code"
    [[ "$code" == "200" ]] || problems=$((problems + 1))
  done
  local vers; vers=$(dc exec -T -e PYTHONPATH="$dir" app python -c "$PY_VERS" $DASH_DISTS | tr -d '\r')
  log "   versions of the dashboards: $vers (NOMAD itself unchanged, not restarted)"
  log "   the app still runs its old image; the next normal update recreates it from the new one"
  [[ -n "$missing" ]] && log "   NOT available yet (new dashboard, needs a normal update: bash update_nomad.sh):$missing"
  local mins=$(( ($(date +%s) - T0) / 60 ))
  if [[ $problems -gt 0 ]]; then
    echo "DONE WITH $problems PROBLEM(S) $(date '+%F %T') after $mins min -- see $LOG" > "$STATUS"
    log "finished with $problems problem(s) after $mins min"
  else
    echo "OK $(date '+%F %T') after $mins min (dashboards only${missing:+; needs a normal update:$missing}). $vers" > "$STATUS"
    log "finished OK after $mins min: reload a dashboard page to get the new version"
  fi
  exit 0
}
[[ $DASH == 1 ]] && dashboards_update

# ------------------------------------------------------------------ 1. disk space
log "== 1. disk space"
df -h / /var/lib/docker "$OASIS_DIR" 2>/dev/null | sort -u
free_gb=$(df -BG --output=avail /var/lib/docker 2>/dev/null | tail -1 | tr -dc '0-9')
if [[ -n "$free_gb" && "$free_gb" -lt 25 ]]; then
  log "only ${free_gb} GB free for docker: removing unused images first"
  docker image prune -f
fi

# ------------------------------------------------------------------ 2. host fixes (files only; HU server)
if [[ " $HOSTS " == *" nomad.physik.hu-berlin.de "* ]]; then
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
else
log "== 2. host names: $HOSTS"
fi

# ------------------------------------------------------------------ 3. pull the new images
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
for d in emingest inlineholo fit4dstem fitlarbed data-assistant qstem; do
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
for p in ("nomad-lab", "emingest", "nomad-data-assistant", "inlineholo", "fit4dstem", "fitlarbed", "qstem", "torch", "pynxtools", "pynxtools-em"):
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
