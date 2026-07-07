#!/usr/bin/env bash
# Check for / install LXD. Handles the entire first-run chain in one go:
# snap install -> group membership (re-exec under it, no new terminal needed) -> lxd init --auto,
# so a fresh user only ever has to answer one y/N prompt.

LXD_SOCKET="/var/snap/lxd/common/lxd/unix.socket"

lxd_is_installed() {
    command -v lxc >/dev/null 2>&1
}

# Blocks until the LXD unix socket file exists (created once the snap's daemon starts).
wait_for_lxd_socket() {
    local waited=0
    local timeout=60
    while [ ! -S "$LXD_SOCKET" ]; do
        if [ "$waited" -ge "$timeout" ]; then
            err "Timed out waiting for LXD socket to appear at $LXD_SOCKET."
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
    return 0
}

user_in_lxd_group() {
    id -nG "$USER" 2>/dev/null | tr ' ' '\n' | grep -qx lxd
}

# If the user was just added to the lxd group, the current process still has
# the old group list. Re-exec the whole tool under `sg lxd` so the rest of
# this run (init + menu) has socket access without needing a new terminal.
reexec_under_lxd_group() {
    if [ -n "${LABCTL_REEXECED:-}" ]; then
        err "Still not in the lxd group after re-exec; open a new terminal and try again."
        return 1
    fi
    if [ -z "${LABCTL_ENTRY:-}" ] || [ ! -f "$LABCTL_ENTRY" ]; then
        warn "Added to lxd group, but can't restart automatically. Open a new terminal (or run 'newgrp lxd') and re-run labctl."
        return 1
    fi

    info "Applying new group membership and restarting labctl..."
    LABCTL_REEXECED=1 exec sg lxd -c "'$LABCTL_ENTRY'"
}

ensure_lxd_group_membership() {
    if user_in_lxd_group; then
        return 0
    fi

    info "Adding $USER to the lxd group (sudo usermod -aG lxd $USER)..."
    sudo usermod -aG lxd "$USER"
    reexec_under_lxd_group
}

# Verifies lxd init actually produced a usable storage pool + root disk device.
lxd_is_initialized() {
    sg lxd -c "lxc storage list --format csv" 2>/dev/null | grep -q . \
        && sg lxd -c "lxc profile show default" 2>/dev/null | grep -q "path: /"
}

# Fallback for environments (e.g. WSL2 "mirrored" networking mode) where
# something else already holds UDP port 67, so lxdbr0's dnsmasq can never
# bind. Creates the same storage pool + bridge but with DHCP turned off.
# `lxc exec` still works fine without DHCP (it goes over the LXD API, not
# the container's network) — only auto-assigned IPs are lost.
create_lxd_network_without_dhcp() {
    info "Creating storage pool and DHCP-less network..."

    if ! lxc storage list --format csv 2>/dev/null | grep -q '^default,'; then
        lxc storage create default dir || return 1
    fi

    if lxc network show lxdbr0 >/dev/null 2>&1; then
        lxc network delete lxdbr0
    fi
    lxc network create lxdbr0 ipv4.address=10.90.90.1/24 ipv4.nat=true ipv4.dhcp=false ipv6.address=none || return 1

    lxc profile device list default 2>/dev/null | grep -qx root || lxc profile device add default root disk pool=default path=/
    lxc profile device list default 2>/dev/null | grep -qx eth0 || lxc profile device add default eth0 nic network=lxdbr0

    ensure_nat_masquerade
    ensure_docker_forward_accept
}

# LXD's own nftables NAT rule (ipv4.nat=true, in its "inet lxd" table) can
# still not be enough on hosts that also run Docker: Docker's FORWARD chain
# defaults to DROP and only allowlists its own bridges, and since FORWARD is
# evaluated across every table hooked at that point, Docker's DROP overrides
# LXD's separate ACCEPT for lxdbr0 traffic. So this adds the matching NAT
# rule via iptables directly (see ensure_docker_forward_accept below for the
# other half — the FORWARD/DOCKER-USER fix — which is what actually lets the
# traffic through).
ensure_nat_masquerade() {
    local subnet cidr
    subnet="$(lxc network get lxdbr0 ipv4.address 2>/dev/null)"
    [ -z "$subnet" ] && subnet="10.90.90.1/24"
    cidr="${subnet%.*}.0/24"

    if sudo iptables -t nat -C POSTROUTING -s "$cidr" ! -o lxdbr0 -j MASQUERADE 2>/dev/null; then
        return 0
    fi

    info "Adding iptables MASQUERADE rule for $cidr (LXD's own nftables NAT isn't forwarding on this system)..."
    sudo iptables -t nat -A POSTROUTING -s "$cidr" ! -o lxdbr0 -j MASQUERADE || return 1

    if command -v netfilter-persistent >/dev/null 2>&1; then
        sudo netfilter-persistent save
    elif confirm "Install iptables-persistent so this rule survives a WSL/system restart?"; then
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y iptables-persistent
        sudo netfilter-persistent save
    else
        warn "Rule added for this session only — you may need to re-run labctl after a restart."
    fi
}

# Docker sets the FORWARD chain's default policy to DROP and only allows
# traffic through its own DOCKER-USER/DOCKER-FORWARD chains. DOCKER-USER is
# the chain Docker specifically reserves for user-added rules — it runs
# first and Docker won't overwrite it on restart — so that's where the fix
# belongs, rather than editing FORWARD directly.
ensure_docker_forward_accept() {
    if ! sudo iptables -L DOCKER-USER -n >/dev/null 2>&1; then
        return 0   # Docker not installed / no DOCKER-USER chain — nothing to fix
    fi

    local changed=0
    if ! sudo iptables -C DOCKER-USER -i lxdbr0 -j ACCEPT 2>/dev/null; then
        sudo iptables -I DOCKER-USER -i lxdbr0 -j ACCEPT
        changed=1
    fi
    if ! sudo iptables -C DOCKER-USER -o lxdbr0 -j ACCEPT 2>/dev/null; then
        sudo iptables -I DOCKER-USER -o lxdbr0 -j ACCEPT
        changed=1
    fi

    if [ "$changed" -eq 1 ]; then
        info "Added DOCKER-USER ACCEPT rules for lxdbr0 (Docker's FORWARD DROP policy was blocking LXD traffic)."
        command -v netfilter-persistent >/dev/null 2>&1 && sudo netfilter-persistent save
    fi
}

ensure_lxd_initialized() {
    if lxd_is_initialized; then
        return 0
    fi

    info "Initializing LXD (sudo lxd init --auto)..."
    local init_output
    init_output="$(sudo lxd init --auto 2>&1)"
    echo "$init_output"

    if lxd_is_initialized; then
        return 0
    fi

    if echo "$init_output" | grep -q "dnsmasq: failed to bind DHCP server socket"; then
        warn "LXD's default network failed because another service already holds the DHCP port (a known WSL2 mirrored-networking-mode conflict)."
        if confirm "Create the LXD network with DHCP disabled instead? (containers won't get an automatic IP)"; then
            create_lxd_network_without_dhcp
            if lxd_is_initialized; then
                ok "LXD initialized with a static-only (no-DHCP) bridge."
                return 0
            fi
        fi
    fi

    err "LXD init did not produce a storage pool / root disk device."
    err "Run 'sudo lxd init' manually to configure storage interactively."
    return 1
}

install_lxd() {
    if lxd_is_installed; then
        ok "LXD already installed ($(command -v lxc))."
        return 0
    fi

    warn "LXD not found."
    if ! confirm "Install LXD via snap now?"; then
        warn "Skipped install."
        return 1
    fi

    if ! command -v snap >/dev/null 2>&1; then
        err "snap is not available on this system. Install snapd first, then re-run."
        return 1
    fi

    info "Installing LXD (sudo snap install lxd)..."
    sudo snap install lxd

    info "Waiting for LXD daemon to come up..."
    wait_for_lxd_socket || return 1

    ensure_lxd_group_membership || return 1
    ensure_lxd_initialized || return 1

    ok "LXD installed and initialized successfully."
    return 0
}

# Called at startup: install if missing, otherwise report and move on.
ensure_lxd() {
    if lxd_is_installed; then
        ok "LXD already installed."
        ensure_lxd_group_membership
        ensure_lxd_initialized
        if ! lxd_dhcp_enabled; then
            ensure_nat_masquerade
            ensure_docker_forward_accept
        fi
    else
        install_lxd || return 1
    fi
}
