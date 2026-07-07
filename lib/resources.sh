#!/usr/bin/env bash
# Optional CPU / memory / disk limits, applied at launch time.

# Sets globals RESOURCE_CPU / RESOURCE_MEM / RESOURCE_DISK (empty = no limit).
prompt_resource_limits() {
    RESOURCE_CPU=""
    RESOURCE_MEM=""
    RESOURCE_DISK=""

    if ! confirm "Set resource limits (CPU/memory/disk)?"; then
        return 0
    fi

    read -r -p "CPU cores (blank = no limit): " RESOURCE_CPU
    read -r -p "Memory limit, e.g. 2GB (blank = no limit): " RESOURCE_MEM
    read -r -p "Disk size, e.g. 20GB (blank = no limit): " RESOURCE_DISK
}

# Must run before the container's first start, same as nesting — cpu/memory
# limits can technically be applied live, but disk size quotas need to be in
# place before the filesystem is used.
apply_resource_limits() {
    local name="$1"

    if [ -n "$RESOURCE_CPU" ]; then
        lxc config set "$name" limits.cpu="$RESOURCE_CPU"
    fi
    if [ -n "$RESOURCE_MEM" ]; then
        lxc config set "$name" limits.memory="$RESOURCE_MEM"
    fi
    if [ -n "$RESOURCE_DISK" ]; then
        if ! lxc config device override "$name" root size="$RESOURCE_DISK" 2>/dev/null; then
            warn "Could not set disk size limit (storage backend may not support quotas)."
        fi
    fi
}
