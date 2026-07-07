#!/usr/bin/env bash
# Full reset — an escape hatch for "I forgot to clean up." Deletes every
# LXD container on the system, stops the dashboard, and removes labctl's
# own state (custom_images.txt, dashboard PID/log). Leaves LXD itself
# installed — does not touch the snap package, storage pools, or networks,
# since those are what makes LXD usable at all, not labctl-specific state.

full_reset() {
    warn "This will delete ALL LXD containers on this system and remove labctl's own state (custom images, dashboard files)."
    warn "LXD itself will stay installed."
    local confirm
    read -r -p "Type RESET to confirm: " confirm
    if [ "$confirm" != "RESET" ]; then
        warn "Cancelled."
        return 1
    fi
    echo

    if dashboard_is_running; then
        stop_dashboard
    fi
    rm -f "$SCRIPT_DIR/dashboard/.dashboard.log"
    rm -rf "$SCRIPT_DIR/dashboard/__pycache__"

    if lxd_is_installed; then
        ensure_lxd_group_membership || return 1

        get_containers
        if [ "${#CONTAINERS[@]}" -eq 0 ]; then
            info "No containers to delete."
        else
            local c
            for c in "${CONTAINERS[@]}"; do
                [ -z "$c" ] && continue
                info "Deleting $c..."
                lxc delete "$c" --force
            done
            ok "All containers deleted."
        fi
    else
        warn "LXD not installed — skipping container cleanup."
    fi

    if [ -f "$CUSTOM_IMAGES_FILE" ]; then
        rm -f "$CUSTOM_IMAGES_FILE"
        ok "Removed custom_images.txt."
    fi

    ok "Reset complete. LXD itself is still installed — run ./bin/labstart to continue."
}
