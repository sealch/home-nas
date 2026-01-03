# CLAUDE.md - AI Assistant Guide for home-nas

## Project Overview

This repository contains a Docker Compose-based home NAS media server stack. It provides a complete self-hosted media management solution with automated downloading, organization, and streaming capabilities, along with DNS-level ad blocking.

## Architecture

### Services Stack

| Service | Purpose | Port | Image |
|---------|---------|------|-------|
| **Prowlarr** | Indexer manager/proxy for torrent trackers | 9696 | linuxserver/prowlarr |
| **Radarr** | Movie manager and downloader | 7878 | linuxserver/radarr |
| **Sonarr** | TV series manager and downloader | 8989 | linuxserver/sonarr |
| **Transmission** | Torrent client for downloading media | 9091, 51413 | linuxserver/transmission |
| **Jellyfin** | Personal media server (streaming) | 8096 | linuxserver/jellyfin |
| **Blocky** | DNS-level ad blocking | 53, 4000 | spx01/blocky |

### Service Dependencies

```
Prowlarr (indexer)
    ↓
Radarr ← → Transmission (downloads)
Sonarr ← → Transmission
    ↓
Jellyfin (streaming)
```

### Network

All services run on a shared Docker bridge network named `mediastack`.

## Directory Structure

```
home-nas/
├── CLAUDE.md              # This file - AI assistant guide
├── docker-compose.yaml    # Main service definitions
├── setup.sh               # Automated setup script
├── .env.example           # Example environment configuration
├── .env                   # Actual environment (gitignored)
├── .gitignore             # Git ignore rules
├── config/                # Service configuration files
│   └── blocky/
│       └── config.yaml    # Blocky DNS ad-blocking config
├── data/                  # Service data directories (gitignored)
│   ├── prowlarr/
│   ├── radarr/
│   ├── sonarr/
│   ├── jellyfin/
│   └── transmission/
│       ├── config/
│       └── web/           # Transmissionic UI
└── media/                 # Media storage (gitignored)
    ├── downloads/         # Active downloads
    └── data/              # Organized media library
        ├── movies/
        └── tv/
```

## Quick Start

Run the automated setup script:

```bash
git clone <repo-url> home-nas
cd home-nas
./setup.sh
```

The setup script will:
1. Check for Docker and Docker Compose
2. Create `.env` from `.env.example` (if not exists)
3. Create all required directories
4. Download and install Transmissionic web UI
5. Validate the Docker Compose configuration
6. Start all services

## Environment Configuration

Copy `.env.example` to `.env` and configure (or let `setup.sh` do it):

```bash
cp .env.example .env
```

### Required Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `PUID` | User ID for file permissions | `1000` |
| `PGID` | Group ID for file permissions | `1000` |
| `TZ` | Timezone | `Europe/Kiev` |
| `CONFIG_DIR` | Path to config files | `./config` |
| `DATA_DIR` | Path to service data | `./data` |
| `MEDIA_VOLUME` | Path to media storage | `./media` |
| `PROWLARR_PORT` | Prowlarr web UI port | `9696` |
| `RADARR_PORT` | Radarr web UI port | `7878` |
| `JELLYFIN_HTTP_PORT` | Jellyfin HTTP port | `8096` |

## Common Operations

### Start all services
```bash
docker compose up -d
```

### Stop all services
```bash
docker compose down
```

### View logs
```bash
docker compose logs -f [service-name]
```

### Restart a specific service
```bash
docker compose restart [service-name]
```

### Update all services
```bash
docker compose pull
docker compose up -d
```

## Development Conventions

### Adding New Services

1. Add the service definition to `docker-compose.yaml`
2. Use LinuxServer.io images when available for consistency
3. Include standard environment variables: `PUID`, `PGID`, `TZ`
4. Map volumes to `${DATA_DIR}/[service-name]:/config`
5. Use environment variables for ports in `.env.example`
6. Add `restart: unless-stopped` policy
7. Document the service in this file

### Service Configuration Template

```yaml
service-name:
  image: linuxserver/service-name:latest
  container_name: service-name
  restart: unless-stopped
  environment:
    - PUID=${PUID}
    - PGID=${PGID}
    - TZ=${TZ}
  volumes:
    - ${DATA_DIR}/service-name:/config
  ports:
    - '${SERVICE_PORT}:default-port'
```

### Configuration Files

- Place service-specific configs in `config/[service-name]/`
- Mount to appropriate container paths
- Keep sensitive configs out of version control

### File Permissions

- All services use `PUID` and `PGID` for consistent file ownership
- Default is `1000:1000` (typical first user on Linux)
- Adjust in `.env` if running as different user

## Security Notes

- `.env` file contains sensitive configuration and is gitignored
- Blocky provides DNS-level ad blocking using Quad9 (9.9.9.9)
- Consider using a reverse proxy (Traefik, Caddy) for external access
- Services are exposed on host ports - use firewall rules in production

## AI Assistant Guidelines

When modifying this repository:

1. **Docker Compose changes**: Maintain yaml formatting, use 2-space indentation
2. **New services**: Follow the LinuxServer.io pattern when possible
3. **Environment variables**: Add new variables to both `.env.example` and document here
4. **Port conflicts**: Check existing port mappings before adding new services
5. **Volume mounts**: Use `${DATA_DIR}` and `${MEDIA_VOLUME}` variables
6. **Testing**: Validate compose file with `docker compose config` before committing
7. **Documentation**: Update this CLAUDE.md when adding/removing services
