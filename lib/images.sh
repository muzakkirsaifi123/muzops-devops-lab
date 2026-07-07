#!/usr/bin/env bash
# Image selection — only images listed in config.sh's APPROVED_IMAGES (plus
# anything appended to custom_images.txt) may be used.

CUSTOM_IMAGES_FILE="$SCRIPT_DIR/custom_images.txt"

# Merges custom_images.txt (one image per line) into APPROVED_IMAGES. Called
# once at startup, after config.sh has set the built-in defaults.
load_custom_images() {
    [ -f "$CUSTOM_IMAGES_FILE" ] || return 0
    local line existing already_present
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        already_present=0
        for existing in "${APPROVED_IMAGES[@]}"; do
            if [ "$existing" = "$line" ]; then
                already_present=1
                break
            fi
        done
        [ "$already_present" -eq 0 ] && APPROVED_IMAGES+=("$line")
    done < "$CUSTOM_IMAGES_FILE"
}

list_images() {
    echo -e "${C_BOLD}Available Images${C_RESET}"
    local i=1
    for img in "${APPROVED_IMAGES[@]}"; do
        echo "  $i) $img"
        i=$((i + 1))
    done
}

# Prompts for a new image string, adds it to APPROVED_IMAGES (this session)
# and persists it to custom_images.txt (future sessions, and the dashboard
# reads the same file).
add_approved_image() {
    local image
    read -r -p "Image to add (e.g. images:fedora/40 or ubuntu:20.04): " image
    if [ -z "$image" ]; then
        err "Image cannot be empty."
        return 1
    fi

    local existing
    for existing in "${APPROVED_IMAGES[@]}"; do
        if [ "$existing" = "$image" ]; then
            warn "'$image' is already in the approved list."
            return 0
        fi
    done

    APPROVED_IMAGES+=("$image")
    echo "$image" >> "$CUSTOM_IMAGES_FILE"
    ok "Added '$image' to the approved image list."
}

# Echoes the chosen image string (e.g. "ubuntu:24.04"), empty if cancelled.
# Includes an "Other" entry that lets the user add a brand new image on the
# spot — it gets persisted to the approved list, not just used once.
choose_image() {
    local other_label="Other (add a new image)"
    local chosen
    chosen="$(select_from_list "Available Images" "${APPROVED_IMAGES[@]}" "$other_label")" || return 1

    if [ "$chosen" = "$other_label" ]; then
        add_approved_image || return 1
        echo "${APPROVED_IMAGES[-1]}"
        return 0
    fi

    echo "$chosen"
}
