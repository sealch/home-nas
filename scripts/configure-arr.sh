#!/bin/bash
set -e

# =============================================================================
# Arr Stack Auto-Configuration Script
# =============================================================================
# Automatically configures arr apps after first boot:
#   - Adds Transmission as download client in Radarr/Sonarr
#   - Configures root folders for movies and TV shows
#   - Connects Prowlarr to Radarr/Sonarr for indexer sync
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR/.."

# Load environment
source .env 2>/dev/null || true

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Service URLs
PROWLARR_URL="http://localhost:${PROWLARR_PORT:-9696}"
RADARR_URL="http://localhost:${RADARR_PORT:-7878}"
SONARR_URL="http://localhost:${SONARR_PORT:-8989}"
TRANSMISSION_URL="http://localhost:${TRANSMISSION_PORT:-9091}"

# Data directory
DATA_DIR="${DATA_DIR:-./data}"

# =============================================================================
# Utility Functions
# =============================================================================

wait_for_service() {
    local name=$1
    local url=$2
    local max_attempts=${3:-60}
    local attempt=1

    log_info "Waiting for $name to be ready..."

    while [ $attempt -le $max_attempts ]; do
        if curl -sf "${url}/ping" > /dev/null 2>&1; then
            log_success "$name is ready"
            return 0
        fi
        sleep 2
        attempt=$((attempt + 1))
    done

    log_error "$name failed to start after $max_attempts attempts"
    return 1
}

wait_for_transmission() {
    local max_attempts=${1:-60}
    local attempt=1

    log_info "Waiting for Transmission to be ready..."

    while [ $attempt -le $max_attempts ]; do
        if curl -sf "${TRANSMISSION_URL}/transmission/web/" > /dev/null 2>&1; then
            log_success "Transmission is ready"
            return 0
        fi
        sleep 2
        attempt=$((attempt + 1))
    done

    log_error "Transmission failed to start after $max_attempts attempts"
    return 1
}

get_api_key() {
    local service=$1
    local config_file="${DATA_DIR}/${service}/config.xml"
    local max_attempts=30
    local attempt=1

    # Wait for config file to be created
    while [ ! -f "$config_file" ] && [ $attempt -le $max_attempts ]; do
        sleep 2
        attempt=$((attempt + 1))
    done

    if [ ! -f "$config_file" ]; then
        log_error "Config file not found: $config_file"
        return 1
    fi

    # Extract API key from XML
    grep -oP '(?<=<ApiKey>)[^<]+' "$config_file" 2>/dev/null || {
        log_error "Could not extract API key from $config_file"
        return 1
    }
}

api_call() {
    local method=$1
    local url=$2
    local api_key=$3
    local data=$4

    if [ -n "$data" ]; then
        curl -sf -X "$method" "$url" \
            -H "Content-Type: application/json" \
            -H "X-Api-Key: $api_key" \
            -d "$data" 2>/dev/null
    else
        curl -sf -X "$method" "$url" \
            -H "Content-Type: application/json" \
            -H "X-Api-Key: $api_key" 2>/dev/null
    fi
}

# =============================================================================
# Configuration Functions
# =============================================================================

configure_radarr() {
    local api_key=$1

    log_info "Configuring Radarr..."

    # Check if Transmission is already configured
    local existing=$(api_call GET "${RADARR_URL}/api/v3/downloadclient" "$api_key")
    if echo "$existing" | grep -q "Transmission"; then
        log_info "Transmission already configured in Radarr, skipping"
    else
        # Add Transmission as download client
        local payload=$(cat <<EOF
{
    "enable": true,
    "protocol": "torrent",
    "priority": 1,
    "name": "Transmission",
    "fields": [
        {"name": "host", "value": "transmission"},
        {"name": "port", "value": 9091},
        {"name": "useSsl", "value": false},
        {"name": "urlBase", "value": "/transmission/"},
        {"name": "username", "value": ""},
        {"name": "password", "value": ""},
        {"name": "movieCategory", "value": "movies"},
        {"name": "movieDirectory", "value": "/data/downloads/movies"},
        {"name": "recentMoviePriority", "value": 0},
        {"name": "olderMoviePriority", "value": 0},
        {"name": "addPaused", "value": false}
    ],
    "implementationName": "Transmission",
    "implementation": "Transmission",
    "configContract": "TransmissionSettings",
    "tags": []
}
EOF
)
        if api_call POST "${RADARR_URL}/api/v3/downloadclient" "$api_key" "$payload" > /dev/null; then
            log_success "Added Transmission to Radarr"
        else
            log_warn "Failed to add Transmission to Radarr"
        fi
    fi

    # Check if root folder exists
    local root_folders=$(api_call GET "${RADARR_URL}/api/v3/rootfolder" "$api_key")
    if echo "$root_folders" | grep -q "/data/movies"; then
        log_info "Root folder already configured in Radarr, skipping"
    else
        # Add root folder
        local payload='{"path": "/data/movies"}'
        if api_call POST "${RADARR_URL}/api/v3/rootfolder" "$api_key" "$payload" > /dev/null; then
            log_success "Added root folder /data/movies to Radarr"
        else
            log_warn "Failed to add root folder to Radarr"
        fi
    fi
}

configure_sonarr() {
    local api_key=$1

    log_info "Configuring Sonarr..."

    # Check if Transmission is already configured
    local existing=$(api_call GET "${SONARR_URL}/api/v3/downloadclient" "$api_key")
    if echo "$existing" | grep -q "Transmission"; then
        log_info "Transmission already configured in Sonarr, skipping"
    else
        # Add Transmission as download client
        local payload=$(cat <<EOF
{
    "enable": true,
    "protocol": "torrent",
    "priority": 1,
    "name": "Transmission",
    "fields": [
        {"name": "host", "value": "transmission"},
        {"name": "port", "value": 9091},
        {"name": "useSsl", "value": false},
        {"name": "urlBase", "value": "/transmission/"},
        {"name": "username", "value": ""},
        {"name": "password", "value": ""},
        {"name": "tvCategory", "value": "tv"},
        {"name": "tvDirectory", "value": "/data/downloads/tv"},
        {"name": "recentTvPriority", "value": 0},
        {"name": "olderTvPriority", "value": 0},
        {"name": "addPaused", "value": false}
    ],
    "implementationName": "Transmission",
    "implementation": "Transmission",
    "configContract": "TransmissionSettings",
    "tags": []
}
EOF
)
        if api_call POST "${SONARR_URL}/api/v3/downloadclient" "$api_key" "$payload" > /dev/null; then
            log_success "Added Transmission to Sonarr"
        else
            log_warn "Failed to add Transmission to Sonarr"
        fi
    fi

    # Check if root folder exists
    local root_folders=$(api_call GET "${SONARR_URL}/api/v3/rootfolder" "$api_key")
    if echo "$root_folders" | grep -q "/data/tv"; then
        log_info "Root folder already configured in Sonarr, skipping"
    else
        # Add root folder
        local payload='{"path": "/data/tv"}'
        if api_call POST "${SONARR_URL}/api/v3/rootfolder" "$api_key" "$payload" > /dev/null; then
            log_success "Added root folder /data/tv to Sonarr"
        else
            log_warn "Failed to add root folder to Sonarr"
        fi
    fi
}

configure_prowlarr() {
    local prowlarr_key=$1
    local radarr_key=$2
    local sonarr_key=$3

    log_info "Configuring Prowlarr..."

    # Check existing applications
    local existing=$(api_call GET "${PROWLARR_URL}/api/v1/applications" "$prowlarr_key")

    # Add Radarr as application
    if echo "$existing" | grep -q "Radarr"; then
        log_info "Radarr already connected to Prowlarr, skipping"
    else
        local payload=$(cat <<EOF
{
    "syncLevel": "fullSync",
    "name": "Radarr",
    "fields": [
        {"name": "prowlarrUrl", "value": "http://prowlarr:9696"},
        {"name": "baseUrl", "value": "http://radarr:7878"},
        {"name": "apiKey", "value": "${radarr_key}"},
        {"name": "syncCategories", "value": [2000, 2010, 2020, 2030, 2040, 2045, 2050, 2060, 2070, 2080]}
    ],
    "implementationName": "Radarr",
    "implementation": "Radarr",
    "configContract": "RadarrSettings",
    "tags": []
}
EOF
)
        if api_call POST "${PROWLARR_URL}/api/v1/applications" "$prowlarr_key" "$payload" > /dev/null; then
            log_success "Connected Radarr to Prowlarr"
        else
            log_warn "Failed to connect Radarr to Prowlarr"
        fi
    fi

    # Add Sonarr as application
    if echo "$existing" | grep -q "Sonarr"; then
        log_info "Sonarr already connected to Prowlarr, skipping"
    else
        local payload=$(cat <<EOF
{
    "syncLevel": "fullSync",
    "name": "Sonarr",
    "fields": [
        {"name": "prowlarrUrl", "value": "http://prowlarr:9696"},
        {"name": "baseUrl", "value": "http://sonarr:8989"},
        {"name": "apiKey", "value": "${sonarr_key}"},
        {"name": "syncCategories", "value": [5000, 5010, 5020, 5030, 5040, 5045, 5050, 5060, 5070, 5080]}
    ],
    "implementationName": "Sonarr",
    "implementation": "Sonarr",
    "configContract": "SonarrSettings",
    "tags": []
}
EOF
)
        if api_call POST "${PROWLARR_URL}/api/v1/applications" "$prowlarr_key" "$payload" > /dev/null; then
            log_success "Connected Sonarr to Prowlarr"
        else
            log_warn "Failed to connect Sonarr to Prowlarr"
        fi
    fi
}

# =============================================================================
# Main
# =============================================================================

main() {
    echo ""
    log_info "Starting arr stack auto-configuration..."
    echo ""

    # Wait for all services
    wait_for_service "Prowlarr" "$PROWLARR_URL" || exit 1
    wait_for_service "Radarr" "$RADARR_URL" || exit 1
    wait_for_service "Sonarr" "$SONARR_URL" || exit 1
    wait_for_transmission || exit 1

    echo ""

    # Get API keys
    log_info "Retrieving API keys..."

    PROWLARR_KEY=$(get_api_key "prowlarr") || {
        log_error "Failed to get Prowlarr API key"
        exit 1
    }
    log_success "Got Prowlarr API key"

    RADARR_KEY=$(get_api_key "radarr") || {
        log_error "Failed to get Radarr API key"
        exit 1
    }
    log_success "Got Radarr API key"

    SONARR_KEY=$(get_api_key "sonarr") || {
        log_error "Failed to get Sonarr API key"
        exit 1
    }
    log_success "Got Sonarr API key"

    echo ""

    # Configure services
    configure_radarr "$RADARR_KEY"
    echo ""
    configure_sonarr "$SONARR_KEY"
    echo ""
    configure_prowlarr "$PROWLARR_KEY" "$RADARR_KEY" "$SONARR_KEY"

    echo ""
    log_success "Arr stack auto-configuration complete!"
    echo ""
    echo "Your services are now connected:"
    echo "  - Prowlarr syncs indexers to Radarr and Sonarr"
    echo "  - Radarr uses Transmission for downloads (/data/downloads/movies)"
    echo "  - Sonarr uses Transmission for downloads (/data/downloads/tv)"
    echo ""
    echo "Next: Add indexers in Prowlarr - they will automatically sync to Radarr/Sonarr"
    echo ""
}

main "$@"
