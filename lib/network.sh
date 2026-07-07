#!/usr/bin/env bash
# Static-IP fallback for environments where lxdbr0 has DHCP disabled
# (see install.sh's create_lxd_network_without_dhcp — the WSL2 mirrored-mode
# workaround). On a normal system with DHCP enabled, none of this runs and
# launch_container behaves exactly like a plain `lxc launch`.

LXD_BRIDGE="lxdbr0"

lxd_dhcp_enabled() {
    local val
    val="$(lxc network get "$LXD_BRIDGE" ipv4.dhcp 2>/dev/null)"
    [ "$val" != "false" ]
}

# Echoes the bridge's subnet prefix, e.g. "10.90.90" from "10.90.90.1/24".
lxdbr0_subnet_prefix() {
    local addr
    addr="$(lxc network get "$LXD_BRIDGE" ipv4.address 2>/dev/null)"
    addr="${addr%/*}"   # drop /24
    echo "${addr%.*}"   # drop last octet
}

# Echoes the next unused address in the bridge's subnet (.2-.254, skipping
# the gateway at .1), based on what's already assigned to other containers'
# user.network-config.
next_free_static_ip() {
    local prefix
    prefix="$(lxdbr0_subnet_prefix)"
    [ -z "$prefix" ] && prefix="10.90.90"

    local used=()
    get_containers
    local c ip
    for c in "${CONTAINERS[@]}"; do
        ip="$(lxc config get "$c" user.network-config 2>/dev/null | grep 'addresses:' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+')"
        [ -n "$ip" ] && used+=("$ip")
    done

    local i candidate
    for i in $(seq 2 254); do
        candidate="${prefix}.${i}"
        if ! printf '%s\n' "${used[@]}" | grep -qx "$candidate"; then
            echo "$candidate"
            return 0
        fi
    done

    err "No free static IP left in ${prefix}.0/24."
    return 1
}

# Alpine ships no cloud-init, so push a static /etc/network/interfaces and
# /etc/resolv.conf directly into the (not-yet-started) container's filesystem.
apply_static_network_alpine() {
    local name="$1" ip="$2"
    local prefix gateway tmp
    prefix="$(lxdbr0_subnet_prefix)"
    [ -z "$prefix" ] && prefix="10.90.90"
    gateway="${prefix}.1"

    tmp="$(mktemp)"
    cat > "$tmp" <<EOF
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet static
    address $ip
    netmask 255.255.255.0
    gateway $gateway
EOF
    lxc file push "$tmp" "$name/etc/network/interfaces"

    printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > "$tmp"
    lxc file push "$tmp" "$name/etc/resolv.conf"
    rm -f "$tmp"
}

# Ubuntu/Debian/Rocky images ship cloud-init wired to LXD's datasource, which
# reads the "user.network-config" instance key independently of DHCP state
# (LXD's NIC-level ipv4.address is only a DHCP-reservation hint and is
# rejected outright when the network has DHCP disabled, so that key can't be
# used here).
apply_static_network_cloudinit() {
    local name="$1" ip="$2"
    local prefix gateway
    prefix="$(lxdbr0_subnet_prefix)"
    [ -z "$prefix" ] && prefix="10.90.90"
    gateway="${prefix}.1"

    lxc config set "$name" user.network-config - <<EOF
version: 2
ethernets:
  eth0:
    dhcp4: false
    addresses: [$ip/24]
    routes:
      - to: default
        via: $gateway
    nameservers:
      addresses: [8.8.8.8, 1.1.1.1]
EOF
}

apply_static_network() {
    local name="$1" ip="$2" image="$3"

    if [[ "$image" == *alpine* ]]; then
        apply_static_network_alpine "$name" "$ip"
    else
        apply_static_network_cloudinit "$name" "$ip"
    fi
}

show_container_ip() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Show IP for which container?")" || return 1

    local ip
    ip="$(lxc list "$name" --format csv --columns 4 2>/dev/null | head -1 | cut -d' ' -f1)"
    if [ -z "$ip" ]; then
        warn "No IP address found for '$name' (not running, or still booting)."
        return 1
    fi

    ok "$name: $ip"
}

# Echoes the names of any proxy (port-forward) devices on the container.
list_port_forwards() {
    local name="$1"
    lxc config device show "$name" 2>/dev/null | awk '
        /^[a-zA-Z0-9_-]+:$/ { dev=$1; sub(":", "", dev) }
        /type: proxy/ { print dev }
    '
}

port_forward_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Set up port forwarding for which container?")" || return 1

    local host_port container_port
    read -r -p "Host port (on this machine): " host_port
    read -r -p "Container port: " container_port

    if [ -z "$host_port" ] || [ -z "$container_port" ]; then
        err "Both host port and container port are required."
        return 1
    fi

    local device_name="fwd-${host_port}"
    if lxc config device get "$name" "$device_name" >/dev/null 2>&1; then
        err "A forward for host port $host_port already exists on '$name'."
        return 1
    fi

    lxc config device add "$name" "$device_name" proxy \
        listen=tcp:0.0.0.0:"$host_port" connect=tcp:127.0.0.1:"$container_port" \
        && ok "Forwarding host:$host_port -> $name:$container_port"
}

remove_port_forward() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Remove a port forward from which container?")" || return 1

    local devices=()
    local d
    while IFS= read -r d; do
        [ -n "$d" ] && devices+=("$d")
    done < <(list_port_forwards "$name")

    if [ "${#devices[@]}" -eq 0 ]; then
        warn "No port forwards found on '$name'."
        return 1
    fi

    local device
    if [ "${#devices[@]}" -eq 1 ]; then
        device="${devices[0]}"
    else
        device="$(select_from_list "Port forwards on '$name'" "${devices[@]}")" || return 1
    fi

    lxc config device remove "$name" "$device" && ok "Removed port forward '$device' from '$name'."
}
