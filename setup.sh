#!/bin/bash
set -e

# =============================================================================
# Home NAS Media Stack Setup Script
# =============================================================================
# This script sets up the entire media stack with one command:
#   1. Checks prerequisites (Docker, Docker Compose)
#   2. Creates required directories
#   3. Generates .env configuration
#   4. Starts all containers
#   5. Auto-configures arr apps (connects them together)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# =============================================================================
# Prerequisites Check
# =============================================================================

check_docker() {
    log_info "Checking Docker installation..."

    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker first."
        echo "  Ubuntu/Debian: curl -fsSL https://get.docker.com | sh"
        echo "  Then add your user to docker group: sudo usermod -aG docker \$USER"
        exit 1
    fi

    if ! docker info &> /dev/null; then
        log_error "Docker daemon is not running or you don't have permission."
        echo "  Try: sudo systemctl start docker"
        echo "  Or add yourself to docker group: sudo usermod -aG docker \$USER && newgrp docker"
        exit 1
    fi

    log_success "Docker is installed and running"
}

check_docker_compose() {
    log_info "Checking Docker Compose..."

    # Check for docker compose (v2) or docker-compose (v1)
    if docker compose version &> /dev/null; then
        COMPOSE_CMD="docker compose"
    elif command -v docker-compose &> /dev/null; then
        COMPOSE_CMD="docker-compose"
    else
        log_error "Docker Compose is not installed."
        echo "  Docker Compose v2 should come with Docker Desktop/Engine."
        echo "  Or install standalone: https://docs.docker.com/compose/install/"
        exit 1
    fi

    log_success "Docker Compose is available ($COMPOSE_CMD)"
}

# =============================================================================
# Directory Setup
# =============================================================================

create_directories() {
    log_info "Creating directory structure..."

    # Source .env if it exists to get paths
    if [ -f .env ]; then
        source .env
    else
        # Use defaults
        CONFIG_DIR=./config
        DATA_DIR=./data
        MEDIA_VOLUME=./media
    fi

    # Config directories
    mkdir -p "$CONFIG_DIR/blocky"

    # Data directories (service configs/databases)
    mkdir -p "$DATA_DIR/prowlarr"
    mkdir -p "$DATA_DIR/radarr"
    mkdir -p "$DATA_DIR/sonarr"
    mkdir -p "$DATA_DIR/transmission/config"
    mkdir -p "$DATA_DIR/transmission/web"
    mkdir -p "$DATA_DIR/jellyfin"
    mkdir -p "$DATA_DIR/maintainerr"
    mkdir -p "$DATA_DIR/cleanuparr"
    mkdir -p "$DATA_DIR/portainer"

    # Media directories (following TRaSH Guides structure for hardlinks)
    mkdir -p "$MEDIA_VOLUME/downloads/movies"
    mkdir -p "$MEDIA_VOLUME/downloads/tv"
    mkdir -p "$MEDIA_VOLUME/movies"
    mkdir -p "$MEDIA_VOLUME/tv"

    log_success "Directory structure created"
}

# =============================================================================
# Environment Configuration
# =============================================================================

setup_env() {
    if [ -f .env ]; then
        log_info ".env file already exists"
        read -p "Do you want to reconfigure? (y/N): " reconfigure
        if [[ ! "$reconfigure" =~ ^[Yy]$ ]]; then
            log_info "Keeping existing .env configuration"
            return
        fi
    fi

    log_info "Setting up environment configuration..."

    # Copy template
    cp .env.example .env

    # Detect PUID/PGID
    CURRENT_PUID=$(id -u)
    CURRENT_PGID=$(id -g)

    echo ""
    echo "=== User Configuration ==="
    read -p "PUID (current user: $CURRENT_PUID) [default: $CURRENT_PUID]: " input_puid
    PUID=${input_puid:-$CURRENT_PUID}

    read -p "PGID (current group: $CURRENT_PGID) [default: $CURRENT_PGID]: " input_pgid
    PGID=${input_pgid:-$CURRENT_PGID}

    # Detect timezone
    if [ -f /etc/timezone ]; then
        CURRENT_TZ=$(cat /etc/timezone)
    elif [ -L /etc/localtime ]; then
        CURRENT_TZ=$(readlink /etc/localtime | sed 's|.*/zoneinfo/||')
    else
        CURRENT_TZ="UTC"
    fi

    read -p "Timezone [default: $CURRENT_TZ]: " input_tz
    TZ=${input_tz:-$CURRENT_TZ}

    echo ""
    echo "=== Directory Paths ==="
    echo "You can use absolute paths for external drives (e.g., /mnt/storage/media)"
    read -p "Media volume path [default: ./media]: " input_media
    MEDIA_VOLUME=${input_media:-./media}

    read -p "Data directory path [default: ./data]: " input_data
    DATA_DIR=${input_data:-./data}

    # Update .env file
    sed -i "s|^PUID=.*|PUID=$PUID|" .env
    sed -i "s|^PGID=.*|PGID=$PGID|" .env
    sed -i "s|^TZ=.*|TZ=$TZ|" .env
    sed -i "s|^MEDIA_VOLUME=.*|MEDIA_VOLUME=$MEDIA_VOLUME|" .env
    sed -i "s|^DATA_DIR=.*|DATA_DIR=$DATA_DIR|" .env

    log_success "Environment configured"
    echo ""
    echo "Configuration saved to .env:"
    echo "  PUID=$PUID, PGID=$PGID"
    echo "  TZ=$TZ"
    echo "  Media: $MEDIA_VOLUME"
    echo "  Data: $DATA_DIR"
}

# =============================================================================
# Blocky Configuration
# =============================================================================

setup_blocky_config() {
    if [ -f "$CONFIG_DIR/blocky/config.yaml" ]; then
        log_info "Blocky config already exists, skipping"
        return
    fi

    log_info "Creating Blocky DNS configuration..."

    source .env 2>/dev/null || true
    CONFIG_DIR=${CONFIG_DIR:-./config}

    cat > "$CONFIG_DIR/blocky/config.yaml" << 'EOF'
upstream:
  default:
    - 9.9.9.9  # Quad9 DNS

blocking:
  denylists:
    ads:
      - https://s3.amazonaws.com/lists.disconnect.me/simple_ad.txt
      - https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts
  clientGroupsBlock:
    default:
      - ads

ports:
  dns: 53
  http: 4000

log:
  level: info
EOF

    log_success "Blocky configuration created"
}

# =============================================================================
# Start Services
# =============================================================================

start_services() {
    log_info "Starting all services..."

    $COMPOSE_CMD up -d

    log_success "Services started"
    echo ""
    echo "Waiting for services to initialize (this may take a minute)..."
}

# =============================================================================
# Main
# =============================================================================

main() {
    echo ""
    echo "╔═══════════════════════════════════════════════════════════════╗"
    echo "║           Home NAS Media Stack Setup                          ║"
    echo "╚═══════════════════════════════════════════════════════════════╝"
    echo ""

    check_docker
    check_docker_compose
    setup_env
    create_directories
    setup_blocky_config
    start_services

    # Run the arr configuration script
    if [ -f "./scripts/configure-arr.sh" ]; then
        log_info "Running arr stack auto-configuration..."
        bash ./scripts/configure-arr.sh
    else
        log_warn "configure-arr.sh not found, skipping auto-configuration"
    fi

    echo ""
    echo "╔═══════════════════════════════════════════════════════════════╗"
    echo "║                    Setup Complete!                            ║"
    echo "╚═══════════════════════════════════════════════════════════════╝"
    echo ""
    echo "Access your services:"
    source .env
    HOST_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "localhost")
    echo "  Prowlarr:     http://$HOST_IP:${PROWLARR_PORT:-9696}"
    echo "  Radarr:       http://$HOST_IP:${RADARR_PORT:-7878}"
    echo "  Sonarr:       http://$HOST_IP:${SONARR_PORT:-8989}"
    echo "  Transmission: http://$HOST_IP:${TRANSMISSION_PORT:-9091}"
    echo "  Jellyfin:     http://$HOST_IP:${JELLYFIN_PORT:-8096}"
    echo "  Portainer:    http://$HOST_IP:9000"
    echo ""
    echo "Next steps:"
    echo "  1. Add indexers in Prowlarr (they will sync to Radarr/Sonarr)"
    echo "  2. Configure quality profiles in Radarr/Sonarr"
    echo "  3. Add your media libraries in Jellyfin"
    echo ""
}

main "$@"
