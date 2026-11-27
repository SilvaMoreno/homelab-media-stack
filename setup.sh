#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

load_env() {
  [ -f .env ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    key=${line%%=*}
    value=${line#*=}
    value=${value#\"}
    value=${value%\"}
    value=${value#\'}
    value=${value%\'}
    printf -v "$key" '%s' "$value"
  done < .env
}

load_env

PUID=${PUID:-1000}
PGID=${PGID:-1000}
BASE_DOMAIN=${BASE_DOMAIN:-media.test}
TRAEFIK_NETWORK=${TRAEFIK_NETWORK:-traefik_local}
SONARR_KEY=a1b2c3d4e5f60718293a4b5c6d7e8f90
RADARR_KEY=b2c3d4e5f60718293a4b5c6d7e8f90a1
LIDARR_KEY=c3d4e5f60718293a4b5c6d7e8f90a1b2
PROWLARR_KEY=d4e5f60718293a4b5c6d7e8f90a1b2c3
SEERR_API_KEY=e5f60718293a4b5c6d7e8f90a1b2c3d4
SONARR_ROOT=/data/media/tv
RADARR_ROOT=/data/media/movies
LIDARR_ROOT=/data/media/music
QBITTORRENT_USERNAME=admin
QBITTORRENT_PASSWORD=${QBITTORRENT_PASSWORD:-}
JELLYFIN_SERVER_NAME="Media Server"
JELLYFIN_HWACCEL=none

prompt_var() {
  name=$1
  label=$2
  hidden=${3:-}
  current=${!name:-}
  if [ -n "$current" ]; then
    return 0
  fi
  if [ "$hidden" = "secret" ]; then
    read -rsp "$label: " value
    printf '\n'
  else
    read -rp "$label: " value
  fi
  printf -v "$name" '%s' "$value"
}

if [ ! -f qbittorrent/qBittorrent/qBittorrent.conf ] || ! grep -q 'Password_PBKDF2' qbittorrent/qBittorrent/qBittorrent.conf; then
  prompt_var QBITTORRENT_PASSWORD "Senha do qBittorrent WebUI" secret
fi

if [ -z "${USENET_HOST:-}" ]; then
  read -rp "Configurar Usenet agora? [s/N] " configure_usenet
  if [[ "$configure_usenet" =~ ^[sS] ]]; then
    prompt_var USENET_HOST "Host Usenet"
    USENET_PORT=${USENET_PORT:-563}
    USENET_SSL=${USENET_SSL:-true}
    USENET_CONNECTIONS=${USENET_CONNECTIONS:-8}
    prompt_var USENET_USERNAME "Utilizador Usenet"
    prompt_var USENET_PASSWORD "Senha Usenet" secret
  fi
fi

USENET_USERNAME=${USENET_USERNAME:-${USENET_USER:-}}

api() {
  method=$1
  url=$2
  key=${3:-}
  data=${4:-}
  if [ -n "$data" ]; then
    curl -fsS -m 30 -X "$method" "$url" -H "X-Api-Key: $key" -H 'Content-Type: application/json' -d "$data"
  else
    curl -fsS -m 30 -X "$method" "$url" -H "X-Api-Key: $key"
  fi
}

has_field() {
  field=$1
  expected=$2
  python3 -c 'import json,sys; data=json.load(sys.stdin); sys.exit(0 if any(str(item.get(sys.argv[1],""))==sys.argv[2] for item in data) else 1)' "$field" "$expected"
}

wait_for() {
  name=$1
  url=$2
  key=${3:-}
  for _ in $(seq 1 90); do
    if curl -fsS -m 2 -o /dev/null -H "X-Api-Key: $key" "$url"; then
      echo "$name ready"
      return 0
    fi
    sleep 2
  done
  echo "$name did not become ready: $url" >&2
  return 1
}

post_if_missing() {
  url=$1
  key=$2
  field=$3
  value=$4
  data=$5
  if api GET "$url" "$key" | has_field "$field" "$value"; then
    echo "already present: $value"
  else
    api POST "$url" "$key" "$data" >/dev/null || true
    echo "created: $value"
  fi
}

client_payload() {
  impl=$1
  protocol=$2
  category=$3
  if [ "$impl" = "QBittorrent" ]; then
    user=$QBITTORRENT_USERNAME
    pass=$QBITTORRENT_PASSWORD
  else
    user=${NZBGET_USERNAME:-$USENET_USERNAME}
    pass=${NZBGET_PASSWORD:-$USENET_PASSWORD}
  fi
  python3 - "$impl" "$protocol" "$category" "$user" "$pass" <<'PY'
import json
import sys

impl, protocol, category, user, password = sys.argv[1:]
if impl == "QBittorrent":
    fields = [
        {"name": "host", "value": "172.39.0.2"},
        {"name": "port", "value": 8080},
        {"name": "category", "value": category},
        {"name": "username", "value": user},
        {"name": "password", "value": password},
    ]
else:
    fields = [
        {"name": "host", "value": "172.39.0.2"},
        {"name": "port", "value": 6789},
        {"name": "category", "value": category},
        {"name": "username", "value": user},
        {"name": "password", "value": password},
    ]
print(json.dumps({
    "name": impl,
    "implementation": impl,
    "configContract": impl + "Settings",
    "enable": True,
    "protocol": protocol,
    "priority": 1 if protocol == "torrent" else 2,
    "fields": fields,
}))
PY
}

application_payload() {
  impl=$1
  base_url=$2
  key=$3
  python3 - "$impl" "$base_url" "$key" <<'PY'
import json
import sys

impl, base_url, key = sys.argv[1:]
print(json.dumps({
    "name": impl,
    "syncLevel": "fullSync",
    "implementation": impl,
    "configContract": impl + "Settings",
    "enable": True,
    "fields": [
        {"name": "prowlarrUrl", "value": "http://172.39.0.2:9696"},
        {"name": "baseUrl", "value": base_url},
        {"name": "apiKey", "value": key},
    ],
}))
PY
}

echo "=== 1. Rede e estrutura de pastas ==="
docker network inspect "$TRAEFIK_NETWORK" >/dev/null 2>&1 || docker network create "$TRAEFIK_NETWORK"
mkdir -p /data/torrents/{movies,tv,music} /data/usenet/{movies,tv,music} /data/media/{movies,tv,music} 2>/dev/null || true
docker run --rm -v /data:/data -e PUID="$PUID" -e PGID="$PGID" --entrypoint sh qmcgaw/gluetun -c \
  'mkdir -p /data/torrents/movies /data/torrents/tv /data/torrents/music /data/usenet/movies /data/usenet/tv /data/usenet/music /data/media/movies /data/media/tv /data/media/music && chown -R "$PUID:$PGID" /data'
for dir in qbittorrent nzbget prowlarr sonarr radarr lidarr bazarr seerr jellyfin templates; do
  mkdir -p "$dir"
done
for dir in qbittorrent nzbget prowlarr sonarr radarr lidarr bazarr seerr jellyfin; do
  if [ -w "$dir" ]; then
    chown -R "$PUID:$PGID" "$dir" 2>/dev/null || true
  else
    docker run --rm -v "$(pwd)/$dir:/config" -e PUID="$PUID" -e PGID="$PGID" --entrypoint sh qmcgaw/gluetun -c 'chown -R "$PUID:$PGID" /config'
  fi
done

echo "=== 2. API keys fixas nos XML ==="
python3 - "$SONARR_KEY" "$RADARR_KEY" "$LIDARR_KEY" "$PROWLARR_KEY" <<'PY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

targets = [
    ("sonarr/config.xml", sys.argv[1]),
    ("radarr/config.xml", sys.argv[2]),
    ("lidarr/config.xml", sys.argv[3]),
    ("prowlarr/config.xml", sys.argv[4]),
]
values = {
    "AuthenticationMethod": "Forms",
    "AuthenticationRequired": "DisabledForLocalAddresses",
}
for path, key in targets:
    target = Path(path)
    root = ET.parse(target).getroot() if target.exists() else ET.Element("Config")
    for tag, value in {"ApiKey": key, **values}.items():
        node = root.find(tag)
        if node is None:
            node = ET.SubElement(root, tag)
        node.text = value
    ET.ElementTree(root).write(target, encoding="utf-8", xml_declaration=True)
PY

echo "=== 3. qBittorrent, NZBGet e Bazarr ==="
python3 - "$QBITTORRENT_USERNAME" "$QBITTORRENT_PASSWORD" <<'PY'
import base64
import hashlib
import os
import re
import sys
from pathlib import Path

username, password = sys.argv[1], sys.argv[2]
path = Path("qbittorrent/qBittorrent/qBittorrent.conf")
text = path.read_text() if path.exists() else "[Preferences]\n"
values = {
    r"WebUI\Username": username,
    r"WebUI\Port": "8080",
    r"WebUI\HostHeaderValidation": "false",
    r"WebUI\LocalHostAuth": "false",
    r"Session\Interface": "tun0",
}
if password:
    salt = os.urandom(16)
    digest = hashlib.pbkdf2_hmac("sha512", password.encode(), salt, 100000, 64)
    values[r"WebUI\Password_PBKDF2"] = "@ByteArray({}:{})".format(
        base64.b64encode(salt).decode(),
        base64.b64encode(digest).decode(),
    )
for key, value in values.items():
    pattern = re.compile(r"^" + re.escape(key) + r"=.*$", re.M)
    line = key + "=" + value
    text = pattern.sub(lambda _: line, text) if pattern.search(text) else text + line + "\n"
path.write_text(text)
PY

python3 - "$USENET_HOST" "$USENET_PORT" "$USENET_SSL" "$USENET_USERNAME" "$USENET_PASSWORD" "$USENET_CONNECTIONS" <<'PY'
import re
import sys
from pathlib import Path

host, port, ssl, username, password, connections = sys.argv[1:]
path = Path("nzbget/nzbget.conf")
text = path.read_text() if path.exists() else ""
values = {
    "DestDir": "/data/downloads/nzbget/completed",
    "InterDir": "/data/downloads/nzbget/intermediate",
}
if host:
    values.update({
        "Server1.Active": "yes",
        "Server1.Host": host,
        "Server1.Port": port or "563",
        "Server1.Username": username,
        "Server1.Password": password,
        "Server1.Encryption": "yes" if ssl.lower() in ("1", "true", "yes") else "no",
        "Server1.Connections": connections or "8",
    })
for key, value in values.items():
    pattern = re.compile(r"^" + re.escape(key) + r"=.*$", re.M)
    line = key + "=" + value
    text = pattern.sub(lambda _: line, text) if pattern.search(text) else text + line + "\n"
path.write_text(text)
PY

python3 - "$SONARR_KEY" "$RADARR_KEY" <<'PY'
import json
import sys
from pathlib import Path

sonarr_key, radarr_key = sys.argv[1:]
path = Path("bazarr/config/config.yaml")
values = {
    "use_sonarr": "true",
    "use_radarr": "true",
    "sonarr.ip": "sonarr",
    "sonarr.port": "8989",
    "sonarr.apikey": sonarr_key,
    "radarr.ip": "radarr",
    "radarr.port": "7878",
    "radarr.apikey": radarr_key,
}
lines = path.read_text().splitlines() if path.exists() else []

def set_value(dotted, value):
    parts = dotted.split(".")
    start = None
    for i, line in enumerate(lines):
        if line.strip().startswith(parts[0] + ":"):
            start = i
            break
    if start is None:
        lines.append(parts[0] + ":")
        start = len(lines) - 1
    for part in parts[1:]:
        base_indent = len(lines[start]) - len(lines[start].lstrip())
        found = None
        for i in range(start + 1, len(lines)):
            line = lines[i]
            if line.strip() and len(line) - len(line.lstrip()) <= base_indent:
                break
            if line.strip().startswith(part + ":"):
                found = i
                break
        if found is None:
            lines.insert(start + 1, " " * (base_indent + 2) + part + ":")
            found = start + 1
        start = found
    key = lines[start].split(":", 1)[0]
    lines[start] = key + ": " + json.dumps(str(value))

for key, value in values.items():
    set_value(key, value)
path.write_text("\n".join(lines) + "\n")
PY

echo "=== 4. Jellyfin ==="
python3 - "$JELLYFIN_SERVER_NAME" "$JELLYFIN_HWACCEL" <<'PY'
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

name, hwaccel = sys.argv[1:]
path = Path("jellyfin/system.xml")
root = ET.parse(path).getroot() if path.exists() else ET.Element("ServerConfiguration")
for tag, value in {
    "IsStartupWizardCompleted": "true",
    "ServerName": name,
    "CorsHosts": "",
    "EnableLegacyAuthorization": "false",
}.items():
    node = root.find(tag)
    if node is None:
        node = ET.SubElement(root, tag)
    node.text = value
ET.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)

if hwaccel and hwaccel != "none":
    enc_path = Path("jellyfin/encoding.xml")
    enc_root = ET.parse(enc_path).getroot() if enc_path.exists() else ET.Element("EncodingConfiguration")
    node = enc_root.find("HardwareAccelerationType")
    if node is None:
        node = ET.SubElement(enc_root, "HardwareAccelerationType")
    node.text = hwaccel
    ET.ElementTree(enc_root).write(enc_path, encoding="utf-8", xml_declaration=True)
PY

echo "=== 5. Docker Compose up ==="
SEERR_API_KEY="$SEERR_API_KEY" docker compose up -d

echo "=== 6. Aguardar APIs ==="
wait_for sonarr "http://localhost:8989/api/v3/system/status" "$SONARR_KEY"
wait_for radarr "http://localhost:7878/api/v3/system/status" "$RADARR_KEY"
wait_for lidarr "http://localhost:8686/api/v1/system/status" "$LIDARR_KEY"
wait_for prowlarr "http://localhost:9696/api/v1/system/status" "$PROWLARR_KEY"
wait_for qbittorrent "http://localhost:8080"
wait_for nzbget "http://localhost:6789"
wait_for jellyfin "http://localhost:8096/System/Status"

echo "=== 7. Root folders ==="
post_if_missing "http://localhost:8989/api/v3/rootfolder" "$SONARR_KEY" path "$SONARR_ROOT" \
  "$(python3 -c 'import json,sys; print(json.dumps({"path": sys.argv[1]}))' "$SONARR_ROOT")"
post_if_missing "http://localhost:7878/api/v3/rootfolder" "$RADARR_KEY" path "$RADARR_ROOT" \
  "$(python3 -c 'import json,sys; print(json.dumps({"path": sys.argv[1]}))' "$RADARR_ROOT")"
post_if_missing "http://localhost:8686/api/v1/rootfolder" "$LIDARR_KEY" path "$LIDARR_ROOT" \
  "$(python3 -c 'import json,sys; print(json.dumps({"path": sys.argv[1], "name": "Music", "defaultMetadataProfileId": 1, "defaultQualityProfileId": 1}))' "$LIDARR_ROOT")"

echo "=== 8. Download clients ==="
for app in sonarr:8989:api/v3:$SONARR_KEY:sonarr radarr:7878:api/v3:$RADARR_KEY:movies lidarr:8686:api/v1:$LIDARR_KEY:music; do
  IFS=: read -r name port api key category <<< "$app"
  post_if_missing "http://localhost:$port/$api/downloadclient" "$key" name QBittorrent \
    "$(client_payload QBittorrent torrent "$category")"
  post_if_missing "http://localhost:$port/$api/downloadclient" "$key" name Nzbget \
    "$(client_payload Nzbget usenet "$category")"
done

echo "=== 9. Prowlarr -> FlareSolverr e aplicações ==="
tag_id=$(api GET "http://localhost:9696/api/v1/tag" "$PROWLARR_KEY" | python3 -c 'import json,sys; data=json.load(sys.stdin); print(next((str(x.get("id","")) for x in data if x.get("label")=="flaresolverr"), ""))')
if [ -z "$tag_id" ]; then
  tag_id=$(api POST "http://localhost:9696/api/v1/tag" "$PROWLARR_KEY" '{"label":"flaresolverr"}' | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
fi
post_if_missing "http://localhost:9696/api/v1/indexerProxy" "$PROWLARR_KEY" name FlareSolverr \
  "$(python3 -c 'import json,sys; print(json.dumps({"name":"FlareSolverr","implementation":"FlareSolverr","configContract":"FlareSolverrSettings","enable":true,"tags":[int(sys.argv[1])],"fields":[{"name":"host","value":"http://172.39.0.2:8191"},{"name":"requestTimeout","value":60}]}))' "$tag_id")"
post_if_missing "http://localhost:9696/api/v1/application" "$PROWLARR_KEY" name Sonarr \
  "$(application_payload Sonarr http://172.39.0.3:8989 "$SONARR_KEY")"
post_if_missing "http://localhost:9696/api/v1/application" "$PROWLARR_KEY" name Radarr \
  "$(application_payload Radarr http://172.39.0.4:7878 "$RADARR_KEY")"
post_if_missing "http://localhost:9696/api/v1/application" "$PROWLARR_KEY" name Lidarr \
  "$(application_payload Lidarr http://172.39.0.5:8686 "$LIDARR_KEY")"

echo "=== 10. Indexers Prowlarr ==="
if [ -n "${INDEXERS_JSON:-}" ] && [ -f "$INDEXERS_JSON" ]; then
  python3 - "$INDEXERS_JSON" "$PROWLARR_KEY" <<'PY'
import json
import sys
import urllib.request
from pathlib import Path

items = json.loads(Path(sys.argv[1]).read_text())
key = sys.argv[2]
base = "http://localhost:9696/api/v1/indexer"
req = urllib.request.Request(base, headers={"X-Api-Key": key})
try:
    existing = json.loads(urllib.request.urlopen(req, timeout=10).read() or "[]")
except Exception:
    existing = []
known = {item.get("name") for item in existing}
for item in items:
    if item.get("name") in known:
        continue
    payload = json.dumps(item).encode()
    post = urllib.request.Request(
        base,
        data=payload,
        headers={"X-Api-Key": key, "Content-Type": "application/json"},
        method="POST",
    )
    try:
        urllib.request.urlopen(post, timeout=10)
    except Exception as exc:
        print("indexer skipped: {} ({})".format(item.get("name"), exc))
PY
fi

echo "=== Concluído ==="
for host in sonarr radarr lidarr prowlarr qbittorrent nzbget bazarr jellyfin seerr; do
  echo "http://$host.$BASE_DOMAIN"
done
echo "http://127.0.0.1:8080 (Traefik dashboard)"
