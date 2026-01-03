#!/bin/bash
set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Check dependencies
check_dependencies() {
    log_info "Checking dependencies..."

    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker first."
        exit 1
    fi

    if ! docker compose version &> /dev/null; then
        log_error "Docker Compose is not installed. Please install Docker Compose first."
        exit 1
    fi

    log_info "All dependencies are installed."
}

# Setup environment file
setup_env() {
    if [[ ! -f ".env" ]]; then
        log_info "Creating .env from .env.example..."
        cp .env.example .env
        log_warn "Please review and edit .env file with your settings."
    else
        log_info ".env file already exists, skipping..."
    fi
}

# Load environment variables
load_env() {
    if [[ -f ".env" ]]; then
        set -a
        source .env
        set +a
    fi
}

# Create required directories
create_directories() {
    log_info "Creating required directories..."

    local data_dir="${DATA_DIR:-./data}"
    local media_volume="${MEDIA_VOLUME:-./media}"
    local config_dir="${CONFIG_DIR:-./config}"

    # Service data directories
    mkdir -p "$data_dir"/{prowlarr,radarr,sonarr,jellyfin}
    mkdir -p "$data_dir"/transmission/{config,web}

    # Media directories
    mkdir -p "$media_volume"/{downloads,data}
    mkdir -p "$media_volume"/data/{movies,tv}

    # Config directories
    mkdir -p "$config_dir"/blocky

    log_info "Directories created."
}

# Download Transmissionic web UI
setup_transmissionic() {
    local data_dir="${DATA_DIR:-./data}"
    local web_dir="$data_dir/transmission/web"

    if [[ -f "$web_dir/index.html" ]]; then
        log_info "Transmissionic already installed, skipping..."
        return
    fi

    log_info "Downloading Transmissionic web UI..."

    local latest_release
    latest_release=$(curl -s https://api.github.com/repos/6c65726f79/Transmissionic/releases/latest | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')

    if [[ -z "$latest_release" ]]; then
        log_warn "Could not fetch latest Transmissionic release, using v1.8.1"
        latest_release="v1.8.1"
    fi

    local download_url="https://github.com/6c65726f79/Transmissionic/releases/download/${latest_release}/Transmissionic-webui-${latest_release}.zip"

    local tmp_zip="/tmp/transmissionic.zip"
    curl -L -o "$tmp_zip" "$download_url"

    unzip -o "$tmp_zip" -d "$web_dir"
    rm -f "$tmp_zip"

    log_info "Transmissionic ${latest_release} installed."
}

# Validate docker-compose.yaml
validate_compose() {
    log_info "Validating docker-compose.yaml..."
    if docker compose config > /dev/null 2>&1; then
        log_info "Docker Compose configuration is valid."
    else
        log_error "Docker Compose configuration is invalid:"
        docker compose config
        exit 1
    fi
}

# Start services
start_services() {
    log_info "Starting services..."
    docker compose up -d
    log_info "Services started successfully!"
}

# Show service status
show_status() {
    echo ""
    log_info "Service URLs (replace localhost with your server IP):"
    echo ""

    load_env

    echo "  Prowlarr (Indexer):      http://localhost:${PROWLARR_PORT:-9696}"
    echo "  Radarr (Movies):         http://localhost:${RADARR_PORT:-7878}"
    echo "  Sonarr (TV Shows):       http://localhost:8989"
    echo "  Transmission:            http://localhost:9091"
    echo "  Jellyfin (Media Server): http://localhost:${JELLYFIN_HTTP_PORT:-8096}"
    echo "  Blocky (DNS):            http://localhost:4000"
    echo ""
    log_info "Setup complete!"
}

# Main
main() {
    echo ""
    echo "=================================="
    echo "   Home NAS Setup Script"
    echo "=================================="
    echo ""

    check_dependencies
    setup_env
    load_env
    create_directories
    setup_transmissionic
    validate_compose
    start_services
    show_status
}

# Run main function
main "$@"
