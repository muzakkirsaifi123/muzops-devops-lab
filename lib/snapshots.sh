#!/usr/bin/env bash
# Snapshot create / list / restore / delete.

# Populates global array SNAPSHOTS with snapshot names for the given container.
get_snapshots() {
    local name="$1"
    SNAPSHOTS=()
    local line
    while IFS= read -r line; do
        [ -n "$line" ] && SNAPSHOTS+=("$line")
    done < <(lxc query "/1.0/instances/$name/snapshots" 2>/dev/null | grep -oE '"[^"]*/snapshots/[^"]*"' | sed -E 's#.*/snapshots/##; s#"$##')
}

# Prompts the user to choose a snapshot of the given container. Echoes the
# snapshot name, empty if cancelled/none.
pick_snapshot() {
    local name="$1"
    get_snapshots "$name"
    if [ "${#SNAPSHOTS[@]}" -eq 0 ]; then
        warn "No snapshots found for '$name'." >&2
        return 1
    fi

    if [ "${#SNAPSHOTS[@]}" -eq 1 ]; then
        echo "${SNAPSHOTS[0]}"
        return 0
    fi

    select_from_list "Snapshots for '$name'" "${SNAPSHOTS[@]}"
}

create_snapshot() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Create a snapshot of which container?")" || return 1

    local snap_name
    read -r -p "Snapshot name (leave empty to auto-generate): " snap_name

    info "Creating snapshot of '$name'..."
    if [ -z "$snap_name" ]; then
        lxc snapshot "$name" && ok "Snapshot created."
    else
        lxc snapshot "$name" "$snap_name" && ok "Snapshot '$snap_name' created."
    fi
}

list_snapshots() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "List snapshots for which container?")" || return 1

    get_snapshots "$name"
    if [ "${#SNAPSHOTS[@]}" -eq 0 ]; then
        warn "No snapshots found for '$name'."
        return 1
    fi

    lxc info "$name" | awk '/^Snapshots:/{found=1} found'
}

restore_snapshot() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Restore a snapshot for which container?")" || return 1

    local snap
    snap="$(pick_snapshot "$name")" || return 1

    if ! confirm "Restore '$name' to snapshot '$snap'? Current state will be lost."; then
        warn "Cancelled."
        return 1
    fi

    lxc restore "$name" "$snap" && ok "'$name' restored to snapshot '$snap'."
}

delete_snapshot() {
    if ! lxd_is_installed; then
        err "LXD is not installed."
        return 1
    fi

    local name
    name="$(pick_container "Delete a snapshot for which container?")" || return 1

    local snap
    snap="$(pick_snapshot "$name")" || return 1

    if ! confirm "Permanently delete snapshot '$snap' of '$name'?"; then
        warn "Cancelled."
        return 1
    fi

    lxc delete "${name}/${snap}" && ok "Snapshot '$snap' deleted."
}
