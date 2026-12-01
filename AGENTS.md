# AGENTS.md — Lobby

## What this is

A FastAPI backend that proxies a Jellyfin media server. Serves a static SPA (`static/index.html`). No database, no async workers. Single-file Python backend (`main.py`).

## Quick start

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/uvicorn main:app --host 0.0.0.0 --port 8080 --env-file .env
```

Or install the systemd unit (recommended, loads `.env` and restarts on failure):

```bash
sudo ./lobby-service.sh install
```

## Systemd service

`sudo ./lobby-service.sh install|uninstall|start|stop|restart|enable|disable|status`

`install` regenerates `/etc/systemd/system/lobby.service`; `LOBBY_HOST` and `LOBBY_PORT` are expanded from `.env` at start, so changing them only needs a restart, not a reinstall. Logs: `journalctl -u lobby -f`.

## Config

All via env vars:

| Env | Default | Required |
|---|---|---|
| `JELLYFIN_URL` | `http://localhost:8096` | y |
| `JELLYFIN_API_KEY` | `""` | y |
| `LOBBY_PORT` | `8888` | n |
| `LOBBY_HOST` | `0.0.0.0` | n |

The systemd unit loads `.env` via `EnvironmentFile`; for manual runs pass `--env-file .env` to uvicorn.

## Endpoints

- `GET /api/movies` — movies from Jellyfin
- `GET /api/series` — series from Jellyfin
- `GET /api/series/{series_id}/counts` — season/episode counts and season numbers for a series (called async by frontend; needed because Jellyfin doesn't return `ChildCount`/`RecursiveItemCount` in batch queries)
- `GET /api/proxy/{item_id}/{img_type}` — image proxy (types: `poster`, `backdrop`, `logo`); hides API key from browser; cache 24h; validates item_id with `^[a-zA-Z0-9\-]+$` (max 64 chars)
- `GET /` — serves `static/index.html`
- Static files mounted at `/` from `static/` directory

## Developer notes

- **Stack:** Backend: FastAPI + httpx + uvicorn (pinned). Frontend: single-file vanilla HTML/CSS/JS (~1481 lines).
- **Python:** 3.12+
- No tests, linting, typecheck, or formatter config. No CI.
- Requires a reachable Jellyfin instance (`JELLYFIN_URL` + `JELLYFIN_API_KEY`).
- Jellyfin 12 disables legacy auth by default: `X-Emby-Token`/`api_key` are ignored. Requests use `Authorization: MediaBrowser Token="<key>"` (`_HEADERS` in `main.py`), which also works on 10.x.
- `docs_url=None, redoc_url=None` — no auto-generated API docs.
- DESIGN.md references a Next.js/React/Tailwind UI that does not match the current vanilla frontend; treat as aspirational/outdated.
