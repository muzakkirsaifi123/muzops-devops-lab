#!/usr/bin/env bash
# Main interactive menu — grouped into categories to keep each screen short.

print_banner() {
    local width=46
    local title="Welcome to MuzOps Systems Lab"
    local pad_left=$(( (width - ${#title}) / 2 ))
    local pad_right=$(( width - pad_left - ${#title} ))
    local border="" i
    for ((i = 0; i < width; i++)); do border+="═"; done

    echo -e "${C_BOLD}${C_CYAN}"
    printf '╔%s╗\n' "$border"
    printf '║%*s%s%*s║\n' "$pad_left" '' "$title" "$pad_right" ''
    printf '╚%s╝\n' "$border"
    echo -e "${C_RESET}"
    echo -e "${C_BOLD}            labctl — LXD Lab Manager${C_RESET}"
    echo
}

# Generic category submenu runner: run_submenu "Title" "func:Label" ...
# Loops until the user picks 0 (Back).
run_submenu() {
    local title="$1"
    shift
    local items=("$@")

    while true; do
        print_banner
        echo -e "${C_BOLD}${title}${C_RESET}"
        local i=1 item label
        for item in "${items[@]}"; do
            label="${item#*:}"
            printf "%2d) %s\n" "$i" "$label"
            i=$((i + 1))
        done
        echo " 0) Back"

        local choice
        read -r -p "Choose: " choice
        echo

        if [ "$choice" = "0" ]; then
            return 0
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#items[@]}" ]; then
            item="${items[$((choice - 1))]}"
            "${item%%:*}"
        else
            warn "Invalid choice."
        fi

        echo
        pause
        clear
    done
}

containers_menu() {
    run_submenu "Containers" \
        "launch_container:Launch Container" \
        "exec_container:Exec into Container" \
        "list_containers:List Containers" \
        "start_container:Start Container" \
        "stop_container:Stop Container" \
        "restart_container:Restart Container" \
        "delete_container:Delete Container" \
        "reset_container:Reset Container (delete + relaunch)" \
        "clone_container:Clone Container" \
        "rename_container:Rename Container" \
        "run_command_in_container:Run Command in Container" \
        "show_container_info:Show Container Info" \
        "show_container_ip:Show Container IP"
}

snapshots_menu() {
    run_submenu "Snapshots" \
        "create_snapshot:Create Snapshot" \
        "list_snapshots:List Snapshots" \
        "restore_snapshot:Restore Snapshot" \
        "delete_snapshot:Delete Snapshot"
}

images_menu() {
    run_submenu "Images" \
        "list_images:List Approved Images" \
        "add_approved_image:Add Approved Image"
}

networking_menu() {
    run_submenu "Networking" \
        "port_forward_container:Port Forward Container" \
        "remove_port_forward:Remove Port Forward"
}

import_export_menu() {
    run_submenu "Import / Export" \
        "export_container:Export Container" \
        "import_container:Import Container"
}

dashboard_menu() {
    run_submenu "Dashboard" \
        "start_dashboard:Start Web Dashboard" \
        "stop_dashboard:Stop Web Dashboard"
}

setup_menu() {
    run_submenu "Setup" \
        "install_lxd:Install LXD" \
        "full_reset:Full Reset (delete ALL containers + labctl state)"
}

main_menu() {
    while true; do
        print_banner
        cat <<EOF
1) Containers
2) Snapshots
3) Images
4) Networking
5) Import / Export
6) Dashboard
7) Setup
0) Exit
EOF
        local choice
        read -r -p "Choose: " choice
        echo

        case "$choice" in
            1) containers_menu ;;
            2) snapshots_menu ;;
            3) images_menu ;;
            4) networking_menu ;;
            5) import_export_menu ;;
            6) dashboard_menu ;;
            7) setup_menu ;;
            0) echo "Bye."; exit 0 ;;
            *) warn "Invalid choice." ;;
        esac

        clear
    done
}
