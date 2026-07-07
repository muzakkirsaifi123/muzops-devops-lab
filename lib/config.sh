#!/usr/bin/env bash
# Central config: the ONLY images labctl is allowed to launch.
# Add a new approved image by adding a line here — nothing else needed.

APPROVED_IMAGES=(
    "ubuntu:22.04"
    "ubuntu:24.04"
    "ubuntu:25.04"
    "images:debian/12"
    "images:rockylinux/9"
    "images:alpine/3.22"
)

# Launch profiles offered at container-launch time. Format: "key|label" —
# key is used internally, label is what's shown in the menu.
APPROVED_PROFILES=(
    "default|Default (no extra setup)"
    "docker|Docker Lab (nesting + Docker, git, curl, vim)"
    "kubernetes|Kubernetes Lab (nesting + Docker, kind, kubectl, Helm, ArgoCD CLI, k9s, jq, yq, fzf, ripgrep, git, curl, vim)"
    "devops|DevOps Lab (nesting + Docker, git, curl, vim, jq, unzip, htop)"
    "python|Python Lab (python3, pip, venv, git, curl, vim)"
    "node|Node Lab (nodejs, npm, git, curl, vim)"
)
