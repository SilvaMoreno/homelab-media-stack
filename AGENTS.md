# AGENTS

- This is a Docker Compose media stack, not an app codebase: `docker-compose.yaml` is the source of truth. There are no build, test, lint, typecheck, codegen, or CI scripts; don't invent them.
- Compose auto-loads root `.env` (no `--env-file` needed). Treat `.env` and `./<service>/` dirs as live state, not fixtures; don't include secret values from them in responses or diffs.
- Host `/data` must exist; qbittorrent, nzbget, sonarr, radarr, lidarr, bazarr, and jellyfin mount it at `/data`.

## Commands

- Validate config edits: `docker compose config --quiet`.
- Apply changes: `docker compose up -d`. For `latest` image upgrades: `docker compose pull && docker compose up -d`.
- Inspect: `docker compose ps`, `docker compose logs -f <service>`. Restart one service: `docker compose restart <service>`.

## Wiring gotchas

- Gluetun owns all download-side host ports: 8080 (qBittorrent WebUI), 6881 (torrent), 6789 (nzbget), 9696 (prowlarr), 8191 (flaresolverr). qbittorrent/nzbget/prowlarr/flaresolverr use `network_mode: service:gluetun`, so don't add their own `ports:`/`networks:`; qBittorrent `WEBUI_PORT=8080` must stay aligned with Gluetun.
- `servarrnetwork` is 172.39.0.0/24 with static IPs: gluetun .2, sonarr .3, radarr .4, lidarr .5, bazarr .6, seerr .7. Flaresolverr is reached through Gluetun at 172.39.0.2:8191.
- Jellyfin has no `networks:` key, so it is not on `servarrnetwork`; don't assume servarr container names/static IPs resolve from it.
- qBittorrent config pins `Session\Interface=tun0`; changing Gluetun/VPN wiring breaks downloads. Torrent port is hardcoded 6881; `FIREWALL_VPN_INPUT_PORTS` is currently unused (its compose line is commented out).
- `nzbget.conf` targets `/downloads/completed` and `/downloads/intermediate`, but Compose only mounts `/data`; check this first when troubleshooting NZBGet paths.
- `gluetun/` and `seerr/` are root-owned on the host; file edits there may need elevated permissions.
