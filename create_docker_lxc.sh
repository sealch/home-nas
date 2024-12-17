#!/bin/bash

# Configuration
CT_ID=$NEXTID  # Container ID
CT_NAME="docker"
CT_MEMORY="4096"  # 4GB RAM
CT_SWAP="512"     # 512MB swap
CT_CORES="2"      # CPU cores
CT_DISK="50"      # Disk size in GB

get_default_storage() {
    # Try to get local-lvm first, fallback to local
    if pvesm status | grep -q "local-lvm"; then
        echo "local-lvm"
    else
        echo "local"
    fi
}

get_network_info() {
    # Get the first active bridge
    local bridge=$(ip -br link show type bridge | grep -v 'DOWN' | head -n1 | awk '{print $1}')
    
    # Get bridge IP and network
    local bridge_ip=$(ip -4 addr show $bridge | grep -oP '(?<=inet\s)\d+(\.\d+){3}')
    local bridge_net=$(ip -4 route | grep $bridge | grep -v default | head -n1 | awk '{print $1}')
    local gateway=$(ip route | grep default | awk '{print $3}')
    
    # Get next available IP in the network
    local network_prefix=${bridge_net%.*}
    local next_ip=""
    for i in {2..254}; do
        if ! ping -c 1 -W 1 "$network_prefix.$i" > /dev/null 2>&1; then
            next_ip="$network_prefix.$i"
            break
        fi
    done
    
    echo "$bridge:$next_ip:$gateway:$bridge_net"
}

# Get storage automatically
CT_STORAGE=$(get_default_storage)
echo "Using storage: $CT_STORAGE"

# Get network configuration automatically
IFS=':' read -r CT_NETWORK_BRIDGE CT_IP CT_GATEWAY CT_NETWORK <<< "$(get_network_info)"
if [ -z "$CT_NETWORK_BRIDGE" ] || [ -z "$CT_IP" ] || [ -z "$CT_GATEWAY" ]; then
    echo "Error: Could not determine network configuration automatically!"
    exit 1
fi

# Add network mask if not present
[[ "$CT_IP" != *"/"* ]] && CT_IP="$CT_IP/24"

echo "Network configuration:"
echo "Bridge: $CT_NETWORK_BRIDGE"
echo "IP: $CT_IP"
echo "Gateway: $CT_GATEWAY"
echo "Network: $CT_NETWORK"

# Check if running on Proxmox
if [ ! -f /etc/pve/local/pve-ssl.key ]; then
    echo "This script must be run on a Proxmox server!"
    exit 1
fi

# Find latest Debian stable template
echo "Finding latest Debian stable template..."
TEMPLATE=$(pveam available -section system | grep debian | grep -i stable | sort -V | tail -n1)
if [ -z "$TEMPLATE" ]; then
    echo "Error: Could not find Debian stable template!"
    exit 1
fi

# Download template if not exists
TEMPLATE_PATH="local:vztmpl/$(basename $TEMPLATE)"
if [ ! -f "/var/lib/vz/template/cache/$(basename $TEMPLATE)" ]; then
    echo "Downloading Debian template..."
    pveam download local $TEMPLATE
fi

# Create Debian container
pct create $CT_ID $TEMPLATE_PATH \
    --hostname $CT_NAME \
    --memory $CT_MEMORY \
    --swap $CT_SWAP \
    --cores $CT_CORES \
    --rootfs $CT_STORAGE:$CT_DISK \
    --net0 name=eth0,bridge=$CT_NETWORK_BRIDGE,ip=$CT_IP,gw=$CT_GATEWAY \
    --unprivileged 1 \
    --features nesting=1 \
    --start 1

# Wait for container to start
sleep 10

# Install Docker and dependencies
pct exec $CT_ID -- bash -c "apt-get update && \
    apt-get install -y \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    git"

# Add Docker's official GPG key
pct exec $CT_ID -- bash -c "mkdir -p /etc/apt/keyrings && \
    curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg"

# Set up Docker repository
pct exec $CT_ID -- bash -c "echo \
    'deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian \
    \$(lsb_release -cs) stable' | tee /etc/apt/sources.list.d/docker.list > /dev/null"

# Install Docker
pct exec $CT_ID -- bash -c "apt-get update && \
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin"

echo "Docker LXC container created successfully!"
echo "Container ID: $CT_ID"
echo "Container IP: ${CT_IP%/*}"