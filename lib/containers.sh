#!/usr/bin/env bash
# Launch / exec / list / start / stop / delete containers.

# Populates global array CONTAINERS with current container names.
get_containers() {
    CONTAINERS=()
    local line
    while IFS= read -r line; do
        [ -n "$line" ] && CONTAINERS+=("$line")
    done < <(lxc list --format csv --columns n 2>/dev/null)
}

list_containers() {
    if ! lxd_is_installed; then
        err "LXD is not installed. Choose 'Install LXD' from the menu first."
        return 1
    fi

    get_containers
    if [ "${#CONTAINERS[@]}" -eq 0 ]; then
        warn "No containers found."
        return 1
    fi

    lxc list --columns ns4t --format table
    return 0
}

launch_container() {
    _launch_container_flow ""
}

# preset_name: if non-empty, skips the name prompt (used by reset_container
# to relaunch under the same name right after a delete).
_launch_container_flow() {
    local preset_name="$1"

    if ! lxd_is_installed; then
        err "LXD is not installed. Choose 'Install LXD' from the menu first."
        return 1
    fi

    local image
    image="$(choose_image)" || { warn "Cancelled."; return 1; }

    local name
    if [ -n "$preset_name" ]; then
        name="$preset_name"
        info "Container name: $name"
    else
        read -r -p "Container name: " name
        if [ -z "$name" ]; then
            err "Container name cannot be empty."
            return 1
        fi
    fi

    get_containers
    for existing in "${CONTAINERS[@]}"; do
        if [ "$existing" = "$name" ]; then
            err "A container named '$name' already exists."
            return 1
        fi
    done

    local profile
    profile="$(choose_profile)" || { warn "Cancelled."; return 1; }

    prompt_resource_limits

    info "Launching '$name' from '$image'..."

    if ! lxc init "$image" "$name"; then
        err "Failed to launch container."
        return 1
    fi

    # Nesting and resource limits have to be set before first start — they
    # configure cgroup/apparmor/seccomp/quota setup that's only applied then.
    if profile_needs_nesting "$profile"; then
        lxc config set "$name" security.nesting=true
    fi
    apply_resource_limits "$name"

    if ! lxd_dhcp_enabled; then
        local ip
        ip="$(next_free_static_ip)" || { lxc delete "$name" --force; return 1; }

        if ! apply_static_network "$name" "$ip" "$image"; then
            err "Failed to apply static network config; deleting incomplete container."
            lxc delete "$name" --force
            return 1
        fi
    fi

    lxc start "$name"

    if ! lxd_dhcp_enabled; then
        info "Assigned static IP $ip (lxdbr0 has no DHCP on this system)."
    fi

    apply_profile_packages "$name" "$profile"

    ok "Container '$name' launched."
    if confirm "Exec into '$name' now?"; then
        exec_named_container "$name"
    fi
}

# Prompts the user to choose an existing container. Echoes the name, empty if cancelled/none.
pick_container() {
    local header="${1:-Existing containers}"
    get_containers
    if [ "${#CONTAINERS[@]}" -eq 0 ]; then
        warn "No containers found." >&2
        return 1
    fi

    if [ "${#CONTAINERS[@]}" -eq 1 ]; then
        echo "${CONTAINERS[0]}"
        return 0
    fi

    select_from_list "$header" "${CONTAINERS[@]}"
}

exec_named_container() {
    local name="$1"
    info "Entering '$name'..."
    if lxc exec "$name" -- which bash >/dev/null 2>&1; then
        lxc exec "$name" -- bash
    else
        lxc exec "$name" -- sh
    fi
}

exec_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed. Choose 'Install LXD' from the menu first."
        return 1
    fi

    local name
    name="$(pick_container "Existing containers")" || return 1
    exec_named_container "$name"
}

run_command_in_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Run command in which container?")" || return 1

    local cmd
    read -r -p "Command: " cmd
    if [ -z "$cmd" ]; then
        warn "No command entered."
        return 1
    fi

    lxc exec "$name" -- bash -c "$cmd"
}

start_container() {
    local name
    name="$(pick_container "Start which container?")" || return 1
    lxc start "$name" && ok "'$name' started."
}

stop_container() {
    local name
    name="$(pick_container "Stop which container?")" || return 1
    lxc stop "$name" && ok "'$name' stopped."
}

restart_container() {
    local name
    name="$(pick_container "Restart which container?")" || return 1
    lxc restart "$name" && ok "'$name' restarted."
}

delete_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Delete which container?")" || return 1

    if ! confirm "This will permanently delete '$name'. Continue?"; then
        warn "Cancelled."
        return 1
    fi

    lxc delete "$name" --force && ok "'$name' deleted."
}

show_container_info() {
    local name
    name="$(pick_container "Show info for which container?")" || return 1
    lxc info "$name"
}

# Deletes a container and immediately relaunches one under the same name —
# a shortcut for "wipe this lab and start over" without retyping the name.
reset_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Reset which container?")" || return 1

    warn "This deletes '$name' completely and launches a fresh one in its place."
    if ! confirm "Continue?"; then
        warn "Cancelled."
        return 1
    fi

    if ! lxc delete "$name" --force; then
        err "Failed to delete '$name'."
        return 1
    fi
    ok "'$name' deleted. Pick what to launch in its place:"

    _launch_container_flow "$name"
}

clone_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local source
    source="$(pick_container "Clone which container?")" || return 1

    local new_name
    read -r -p "New container name: " new_name
    if [ -z "$new_name" ]; then
        err "New container name cannot be empty."
        return 1
    fi

    get_containers
    for existing in "${CONTAINERS[@]}"; do
        if [ "$existing" = "$new_name" ]; then
            err "A container named '$new_name' already exists."
            return 1
        fi
    done

    info "Cloning '$source' to '$new_name'..."
    lxc copy "$source" "$new_name" && ok "Cloned '$source' to '$new_name'."
}

rename_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Rename which container?")" || return 1

    local new_name
    read -r -p "New name for '$name': " new_name
    if [ -z "$new_name" ]; then
        err "New name cannot be empty."
        return 1
    fi

    get_containers
    for existing in "${CONTAINERS[@]}"; do
        if [ "$existing" = "$new_name" ]; then
            err "A container named '$new_name' already exists."
            return 1
        fi
    done

    local err_output
    if err_output="$(lxc rename "$name" "$new_name" 2>&1)"; then
        ok "Renamed '$name' to '$new_name'."
        return 0
    fi

    if echo "$err_output" | grep -qi "stopped"; then
        if confirm "'$name' must be stopped to rename it. Stop it now?"; then
            lxc stop "$name" && lxc rename "$name" "$new_name" && ok "Renamed to '$new_name'."
        else
            warn "Cancelled."
        fi
    else
        err "$err_output"
        return 1
    fi
}

export_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Export which container?")" || return 1

    local default_path="./${name}-$(date +%Y%m%d-%H%M%S).tar.gz"
    local path
    read -r -p "Export to path [$default_path]: " path
    [ -z "$path" ] && path="$default_path"

    info "Exporting '$name' to $path (this can take a while)..."
    lxc export "$name" "$path" && ok "Exported to $path"
}

import_container() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local path
    read -r -p "Path to exported .tar.gz file: " path
    if [ -z "$path" ] || [ ! -f "$path" ]; then
        err "File not found: $path"
        return 1
    fi

    local new_name
    read -r -p "Import as name (blank = keep original name): " new_name

    info "Importing from $path (this can take a while)..."
    if [ -n "$new_name" ]; then
        lxc import "$path" "$new_name" && ok "Imported as '$new_name'."
    else
        lxc import "$path" && ok "Imported."
    fi
}
