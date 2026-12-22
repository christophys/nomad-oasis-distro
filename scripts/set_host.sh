#!/usr/bin/env bash
# Put the host name(s) of your Oasis into the configuration of this distribution (once, after cloning).
#
#   bash scripts/set_host.sh oasis.example.org                     one host name
#   bash scripts/set_host.sh oasis.example.org nomad.example.org   several: the first is services.api_host,
#                                                                  the GUI, dashboards and NORTH tools work under each
#
# Run in the folder with docker-compose.yaml and configs/. It sets the host name in
#   configs/nomad.yaml         services.api_host
#   configs/nginx_base_conf    the addresses the proxy rewrites in config.js / env.js (GUI on the host it was opened with)
#   configs/nginx_maps_conf    the accepted host names ($nomad_public_host) and the line "# nomad_hosts: ..." that
#                              scripts/update_nomad.sh reads to check every host name after an update
# Every changed file is first copied to <file>.bak-<date-time>. Running it again with the same names changes nothing.
set -euo pipefail

[[ $# -ge 1 ]] || { sed -n '2,13p' "$0"; exit 1; }
for h in "$@"; do
  [[ "$h" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ && "$h" == *.* ]] || { echo "not a host name: $h"; exit 1; }
done
for f in configs/nomad.yaml configs/nginx_base_conf configs/nginx_maps_conf; do
  [[ -f "$f" ]] || { echo "missing $f: run this in the folder with docker-compose.yaml and configs/"; exit 1; }
done

python3 - "$@" <<'EOF'
import re, shutil, sys, time

hosts = sys.argv[1:]
first = hosts[0]
stamp = time.strftime("%Y%m%d-%H%M%S")


def write(path, old, new):
    if new == old:
        print(f"  {path}: unchanged")
        return
    shutil.copy2(path, f"{path}.bak-{stamp}")
    with open(path, "w") as f:
        f.write(new)
    print(f"  {path}: set")


# services.api_host
p = "configs/nomad.yaml"
t = open(p).read()
m = re.search(r'^(\s*api_host:\s*)"?([^"\s#]+)"?', t, re.M)
if not m:
    sys.exit(f"{p}: no services.api_host")
old_host = m.group(2)
n = t[:m.start()] + f'{m.group(1)}"{first}"' + t[m.end():]
write(p, t, n)

# the addresses rewritten in config.js / env.js must match api_host
p = "configs/nginx_base_conf"
t = open(p).read()
n = t.replace(f'"api_host": "{old_host}"', f'"api_host": "{first}"').replace(f'"https://{old_host}:443/',
                                                                            f'"https://{first}:443/')
write(p, t, n)

# accepted host names
p = "configs/nginx_maps_conf"
t = open(p).read()
alt = "|".join(re.escape(h).replace(r"\-", "-") for h in hosts)
block = ("# nomad_hosts: " + " ".join(hosts) + "\n"
         'map "$http_x_forwarded_host|$host" $nomad_public_host {\n'
         f"    default {first};\n"
         f'    "~*^(?<fwd_host>(?:{alt}))(?::\\d+)?(?:,[^|]*)?\\|"   $fwd_host;\n'
         f'    "~*^[^|]*\\|(?<req_host>(?:{alt}))$"   $req_host;\n'
         "}\n")
m = re.search(r'(?:# nomad_hosts:[^\n]*\n)?map "\$http_x_forwarded_host\|\$host" \$nomad_public_host \{.*?\n\}\n', t, re.S)
n = t[:m.start()] + block + t[m.end():] if m else t.rstrip("\n") + "\n\n" + block
write(p, t, n)
print("host names:", " ".join(hosts))
EOF
echo "Next: the OAuth callback of the north service stays empty in docker-compose.yaml (it follows the host name)."
echo "If NOMAD runs already: docker compose restart app worker cpu_worker north proxy"
