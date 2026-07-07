#!/usr/bin/env bash
# Shared helpers: colors, prompts, confirmations.

C_RESET='\033[0m'
C_BOLD='\033[1m'
C_GREEN='\033[0;32m'
C_RED='\033[0;31m'
C_YELLOW='\033[0;33m'
C_CYAN='\033[0;36m'

info()  { echo -e "${C_CYAN}${1}${C_RESET}"; }
ok()    { echo -e "${C_GREEN}${1}${C_RESET}"; }
warn()  { echo -e "${C_YELLOW}${1}${C_RESET}"; }
err()   { echo -e "${C_RED}${1}${C_RESET}" >&2; }

pause() {
    read -r -p "Press Enter to continue..." _
}

# confirm "Are you sure?" -> returns 0 for yes, 1 for no. Default is No.
confirm() {
    local prompt="${1:-Are you sure?}"
    local reply
    read -r -p "${prompt} [y/N]: " reply
    case "$reply" in
        [yY][eE][sS]|[yY]) return 0 ;;
        *) return 1 ;;
    esac
}

# select_from_list "Header text" "opt1" "opt2" ... -> echoes chosen item, empty if cancelled
# Usage: choice="$(select_from_list "Pick one" a b c)"
select_from_list() {
    local header="$1"
    shift
    local items=("$@")

    if [ "${#items[@]}" -eq 0 ]; then
        return 1
    fi

    echo -e "${C_BOLD}${header}${C_RESET}" >&2
    local i=1
    for item in "${items[@]}"; do
        echo "  $i) $item" >&2
        i=$((i + 1))
    done
    echo "  0) Cancel" >&2

    local choice
    read -r -p "Choose: " choice

    if ! [[ "$choice" =~ ^[0-9]+$ ]]; then
        return 1
    fi
    if [ "$choice" -eq 0 ] 2>/dev/null; then
        return 1
    fi
    local idx=$((choice - 1))
    if [ "$idx" -lt 0 ] || [ "$idx" -ge "${#items[@]}" ]; then
        return 1
    fi

    echo "${items[$idx]}"
    return 0
}
