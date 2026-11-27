# AGENTS

- This is a Docker Compose media stack, not an app codebase: `docker-compose.yaml` is the source of truth. There are no build, test, lint, typecheck, codegen, or CI scripts; don't invent them.
- Compose auto-loads root `.env` (no `--env-file` needed). Treat `.env` and `./<service>/` dirs as live state, not fixtures; don't include secret values from them in responses or diffs.
- Host `/data` must exist; qbittorrent, nzbget, sonarr, radarr, lidarr, bazarr, and jellyfin mount it at `/data`.

## Commands

- Bootstrap the stack with `./setup.sh`; it creates `/data`, seeds fixed API keys, writes service configs, brings Compose up, and links Sonarr/Radarr/Lidarr/Prowlarr via their APIs. `load_env` copies Compose-only values from `.env` into shell variables without exporting them; Compose reads `.env` itself, and prompted secrets stay in memory for that run only.
- Validate config edits: `docker compose config --quiet`.
- Apply changes: `docker compose up -d`. For `latest` image upgrades: `docker compose pull && docker compose up -d`.
- Inspect: `docker compose ps`, `docker compose logs -f <service>`. Restart one service: `docker compose restart <service>`.

## Wiring gotchas

- Gluetun owns all download-side host ports: 8080 (qBittorrent WebUI), 6881 (torrent), 6789 (nzbget), 9696 (prowlarr), 8191 (flaresolverr). qbittorrent/nzbget/prowlarr/flaresolverr use `network_mode: service:gluetun`, so don't add their own `ports:`/`networks:`; qBittorrent `WEBUI_PORT=8080` must stay aligned with Gluetun.
- `servarrnetwork` is 172.39.0.0/24 with static IPs: gluetun .2, sonarr .3, radarr .4, lidarr .5, bazarr .6, seerr .7, jellyfin .9. Flaresolverr is reached through Gluetun at 172.39.0.2:8191.
- Jellyfin is on `servarrnetwork` (.9), `proxy`, and `default`; Seerr can reach it at `http://jellyfin:8096`.
- qBittorrent config pins `Session\Interface=tun0`; changing Gluetun/VPN wiring breaks downloads. Torrent port is hardcoded 6881; `FIREWALL_VPN_INPUT_PORTS` is currently unused (its compose line is commented out).
- `nzbget.conf` targets `/data/downloads/nzbget/completed` and `/data/downloads/nzbget/intermediate`; keep these aligned with the `/data` mount.
- `seerr/` must stay writable by uid 1000 (`PUID`/`PGID`); `gluetun/` may be root-owned because Gluetun starts as root.

## Traefik

- `traefik` service is local-only: comment out the whole service in production and use the existing external Traefik there.
- `proxy` is an external network named by `TRAEFIK_NETWORK` (`traefik_local` locally); create it before `docker compose up -d` and keep it declared when commenting out the local Traefik service.
- Router hosts use `BASE_DOMAIN` (`media.test` locally) and `TRAEFIK_ENTRYPOINT` (`web` locally, `websecure` on the server if configured there). Add local `/etc/hosts` entries for `*.media.test`.
- Traefik labels for qBittorrent, nzbget, prowlarr, and flaresolverr live on Gluetun because those services use `network_mode: service:gluetun` and have no network of their own; don't move them to their own containers.
