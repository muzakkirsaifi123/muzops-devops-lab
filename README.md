<img src="dashboard/assets/logo.svg" alt="MuzOps Systems logo" width="64" height="64">

# MuzOps Systems Lab (labctl)

**A [MuzOps Systems](https://muzops-systems.vercel.app/) product** — Software That Solves Real Problems.

A menu-driven LXD lab manager for spinning up and tearing down disposable
Linux containers without memorizing `lxc` commands. Includes launch
profiles (Docker/Kubernetes/DevOps/Python/Node toolchains installed
automatically), snapshots, resource limits, a local web dashboard, and
more — all from one command.

## Requirements

- Linux (bare metal, VM, or WSL2) with `bash`
- `sudo` access (needed once, to install LXD via snap)
- `python3` — only required if you want the web dashboard (stdlib only, no
  pip packages needed)
- Nothing else. LXD itself is installed by the script on first run if it's
  missing.

## Download and install

### Option A — download a release archive

1. Go to this project's **Releases** page on GitHub.
2. Download either `labctl-vX.Y.Z.tar.gz` or `labctl-vX.Y.Z.zip` from the
   latest release.
3. Extract it:

   ```bash
   # tar.gz
   tar -xzf labctl-vX.Y.Z.tar.gz
   cd labctl-vX.Y.Z

   # or, if you downloaded the .zip instead
   unzip labctl-vX.Y.Z.zip
   cd labctl-vX.Y.Z
   ```

4. Run it straight from `bin/`, same as any normal installed CLI tool:

   ```bash
   ./bin/labstart
   ```

### Option B — clone the repo

```bash
git clone <this-repo-url>
cd labctl
./bin/labstart
```

That's it — no build step, no dependency install. The first run walks you
through installing LXD (asks for confirmation, then your `sudo` password)
if it isn't already on your system.

## Quick start

```bash
./bin/labstart
```

On startup it checks whether LXD is installed and initialized, fixing
anything that's missing (with your confirmation at each privileged step —
nothing runs silently). You're then welcomed in and land on the main menu:

```
1) Containers
2) Snapshots
3) Images
4) Networking
5) Import / Export
6) Dashboard
7) Setup
0) Exit
```

Picking a category shows its own submenu with a `0) Back` to return.

### Containers

Launch, exec into, list, start, stop, restart, delete, reset (delete +
relaunch fresh), clone, rename, run a one-off command, show info, show IP.

Launching a container walks you through:
1. **Image** — only images in the approved list can be launched (see
   below), keeping the set of container types you use intentional.
2. **Name**.
3. **Profile** — `Default`, `Docker Lab`, `Kubernetes Lab`, `DevOps Lab`,
   `Python Lab`, or `Node Lab`. Anything beyond Default automatically
   enables container nesting and installs the relevant toolchain inside
   the container after boot (e.g. Kubernetes Lab installs Docker, kind,
   kubectl, Helm, the ArgoCD CLI, k9s, jq, yq, fzf, and ripgrep).
4. **Resource limits** (optional) — CPU cores, memory, disk size.

### Snapshots

Create/list/restore/delete snapshots of any container.

### Images

Only images in the approved list can be launched. Add more from the menu
(`Images → Add Approved Image`), or inline while launching a container by
picking **"Other (add a new image)"** — type any image identifier (e.g.
`images:fedora/40`) and it's added permanently, not just for that one
launch. Custom additions are stored in `custom_images.txt` (created next to
`bin/labstart`), separate from the built-in defaults in `lib/config.sh`.

### Networking

Show a container's IP, forward a host port to a container port, or remove
an existing forward.

### Import / Export

Export a container to a `.tar.gz` you can move to another machine, or
import one back in.

### Dashboard

`Dashboard → Start Web Dashboard` launches a local web UI at
`http://127.0.0.1:8765` in the background — a live table of your
containers with Start/Stop/Restart/Delete buttons, a "Run Command" panel
per container (runs one command at a time and shows the output — not a
full interactive shell), and a way to view/add approved images from the
browser. It binds to `127.0.0.1` only, so nothing outside this machine can
reach it — no login required. Stop it with `Dashboard → Stop Web
Dashboard`.

### Setup

Install LXD, or run a **Full Reset** — deletes every LXD container on the
system, stops the dashboard, and removes labctl's own state
(`custom_images.txt`, dashboard PID/log files). Requires typing `RESET` to
confirm. LXD itself is not uninstalled.

There's also a standalone version of this you can run without going
through the menu at all — useful if you forgot to clean up and just want
to nuke everything in one command:

```bash
./bin/labstop
```

## Key points before you start

- **Only approved images can be launched.** This is intentional — edit
  `lib/config.sh`'s `APPROVED_IMAGES`, or add images at runtime via the
  menu/dashboard (persisted to `custom_images.txt`).
- **Every privileged step asks first.** Installing LXD, deleting a
  container, restoring a snapshot — anything destructive or requiring
  `sudo` shows a confirmation prompt. Nothing runs silently in the
  background except the dashboard server itself, which you start
  explicitly.
- **WSL2 users:** if your `.wslconfig` has `networkingMode=mirrored`,
  LXD's default network can fail to get a DHCP lease (something else on
  mirrored-mode WSL2 already holds the DHCP port) and, separately, Docker
  can block LXD's forwarded traffic even after that's fixed. This tool
  detects both of these automatically and offers to work around them
  (static IPs assigned via cloud-init instead of DHCP, plus the
  iptables/DOCKER-USER fix) — you'll see a prompt if either applies to
  your system. No manual `.wslconfig` changes needed.
- **The dashboard needs `python3`.** Everything else (`bin/labstart`
  itself) is pure bash + the `lxc` CLI.

## Project layout

```
bin/
  labstart              Entry point — starts the menu ("Welcome to MuzOps Systems Lab")
  labstop                 Standalone full-reset script — no menu needed
lib/
  utils.sh              Colors, prompts, confirm/select helpers
  config.sh              Approved image list, launch profile list
  install.sh             LXD install/init, WSL2 networking workarounds
  images.sh               Image listing/selection, custom image persistence
  network.sh              Static-IP fallback, show IP, port forwarding
  profiles.sh              Launch profiles: nesting + tooling install per profile
  resources.sh              CPU/memory/disk limit prompts
  containers.sh              Launch/exec/list/start/stop/.../clone/rename/reset
  snapshots.sh                Create/list/restore/delete snapshots
  dashboard.sh                 Start/stop the web dashboard process
  reset.sh                      Full reset logic, shared by the menu and bin/labstop
  menu.sh                        Grouped category menu, banner
dashboard/
  server.py               Dashboard backend — Python stdlib only, shells out to lxc
  index.html                Dashboard frontend
  assets/logo.svg            MuzOps Systems logo (favicon + header)
custom_images.txt (generated) Images added at runtime, one per line
```

## Building a release archive yourself

```bash
./package.sh v1.0.0
```

Produces `dist/labctl-v1.0.0.tar.gz` and `dist/labctl-v1.0.0.zip`, each
containing a clean copy of the app (`bin/`, `lib/`, `dashboard/`,
`README.md` — no runtime state, no dev files) ready to upload as GitHub
Release assets.

---

© 2026 MuzOps Systems. All rights reserved. [muzops-systems.vercel.app](https://muzops-systems.vercel.app/)
