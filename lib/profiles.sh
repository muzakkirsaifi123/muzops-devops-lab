#!/usr/bin/env bash
# Launch profiles: nesting + tooling bundles applied on top of a plain image.
# Package names/install methods vary per distro family (apt/dnf/apk), so
# everything here is written to detect and branch on that rather than assume
# one image family.

# Prompts the user to choose a profile from APPROVED_PROFILES. Echoes the
# profile's key (e.g. "docker"), empty if cancelled.
choose_profile() {
    local labels=()
    local entry
    for entry in "${APPROVED_PROFILES[@]}"; do
        labels+=("${entry#*|}")
    done

    local chosen
    chosen="$(select_from_list "Launch Profile" "${labels[@]}")" || return 1

    for entry in "${APPROVED_PROFILES[@]}"; do
        if [ "${entry#*|}" = "$chosen" ]; then
            echo "${entry%%|*}"
            return 0
        fi
    done
    return 1
}

# Nesting must be set before the container's first start to take effect —
# it configures cgroup/apparmor/seccomp setup done at container start.
profile_needs_nesting() {
    case "$1" in
        docker|kubernetes|devops) return 0 ;;
        *) return 1 ;;
    esac
}

detect_pkg_manager() {
    local name="$1"
    if lxc exec "$name" -- which apt-get >/dev/null 2>&1; then
        echo apt
    elif lxc exec "$name" -- which dnf >/dev/null 2>&1; then
        echo dnf
    elif lxc exec "$name" -- which apk >/dev/null 2>&1; then
        echo apk
    fi
}

install_packages() {
    local name="$1" pkgmgr="$2"
    shift 2
    local pkgs=("$@")
    [ "${#pkgs[@]}" -eq 0 ] && return 0

    case "$pkgmgr" in
        apt)
            lxc exec "$name" -- apt-get update -qq
            lxc exec "$name" -- apt-get install -y -qq "${pkgs[@]}"
            ;;
        dnf)
            lxc exec "$name" -- dnf install -y -q "${pkgs[@]}"
            ;;
        apk)
            lxc exec "$name" -- apk update -q
            lxc exec "$name" -- apk add -q "${pkgs[@]}"
            ;;
    esac
}

# Docker's own convenience script covers apt/dnf-based distros in one shot;
# Alpine has no equivalent and needs its own openrc-based service setup.
install_docker() {
    local name="$1" pkgmgr="$2"
    info "Installing Docker in '$name'..."
    case "$pkgmgr" in
        apt|dnf)
            lxc exec "$name" -- sh -c "curl -fsSL https://get.docker.com | sh"
            ;;
        apk)
            lxc exec "$name" -- apk add -q docker docker-cli-compose openrc
            lxc exec "$name" -- rc-update add docker default
            lxc exec "$name" -- service docker start
            ;;
    esac
}

install_kubectl() {
    local name="$1"
    info "Installing kubectl in '$name'..."
    lxc exec "$name" -- sh -c 'curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && chmod +x /usr/local/bin/kubectl'
}

install_kind() {
    local name="$1"
    info "Installing kind in '$name'..."
    lxc exec "$name" -- sh -c 'KIND_VERSION="$(curl -fsSL https://api.github.com/repos/kubernetes-sigs/kind/releases/latest | grep "\"tag_name\"" | cut -d\" -f4)" && curl -fsSL -o /usr/local/bin/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-amd64" && chmod +x /usr/local/bin/kind'
}

install_helm() {
    local name="$1"
    info "Installing Helm in '$name'..."
    lxc exec "$name" -- sh -c 'curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash'
}

install_argocd_cli() {
    local name="$1"
    info "Installing ArgoCD CLI in '$name'..."
    lxc exec "$name" -- sh -c 'curl -fsSL -o /usr/local/bin/argocd https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64 && chmod +x /usr/local/bin/argocd'
}

install_k9s() {
    local name="$1"
    info "Installing k9s in '$name'..."
    lxc exec "$name" -- sh -c 'curl -fsSL https://github.com/derailed/k9s/releases/latest/download/k9s_Linux_amd64.tar.gz | tar xz -C /usr/local/bin k9s'
}

install_yq() {
    local name="$1"
    info "Installing yq in '$name'..."
    lxc exec "$name" -- sh -c 'curl -fsSL -o /usr/local/bin/yq https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 && chmod +x /usr/local/bin/yq'
}

wait_for_container_exec_ready() {
    local name="$1"
    local waited=0 timeout=30
    while ! lxc exec "$name" -- true >/dev/null 2>&1; do
        if [ "$waited" -ge "$timeout" ]; then
            return 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
    return 0
}

# Runs the package-install half of a profile. Must be called after the
# container has started (nesting itself is applied separately, before start
# — see profile_needs_nesting / lxc config set in launch_container).
apply_profile_packages() {
    local name="$1" profile="$2"
    [ "$profile" = "default" ] && return 0

    info "Setting up '$profile' profile in '$name' (this can take a minute)..."

    if ! wait_for_container_exec_ready "$name"; then
        warn "Container '$name' didn't become ready in time; skipping profile setup."
        return 1
    fi

    local pkgmgr
    pkgmgr="$(detect_pkg_manager "$name")"
    if [ -z "$pkgmgr" ]; then
        warn "Could not detect a package manager in '$name'; skipping tooling install."
        return 1
    fi

    install_packages "$name" "$pkgmgr" git curl vim

    case "$profile" in
        docker)
            install_docker "$name" "$pkgmgr"
            ;;
        kubernetes)
            install_packages "$name" "$pkgmgr" jq fzf ripgrep
            install_docker "$name" "$pkgmgr"
            install_kubectl "$name"
            install_kind "$name"
            install_helm "$name"
            install_argocd_cli "$name"
            install_k9s "$name"
            install_yq "$name"
            ;;
        devops)
            install_packages "$name" "$pkgmgr" jq unzip htop fzf ripgrep
            install_docker "$name" "$pkgmgr"
            ;;
        python)
            case "$pkgmgr" in
                apt) install_packages "$name" apt python3 python3-pip python3-venv ;;
                dnf) install_packages "$name" dnf python3 python3-pip ;;
                apk) install_packages "$name" apk python3 py3-pip ;;
            esac
            ;;
        node)
            install_packages "$name" "$pkgmgr" nodejs npm
            ;;
    esac

    ok "Profile '$profile' set up in '$name'."
}
