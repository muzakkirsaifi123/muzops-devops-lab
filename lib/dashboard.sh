#!/usr/bin/env bash
# Start/stop the local web dashboard (dashboard/server.py).
# Binds to 127.0.0.1 only — no auth, since nothing outside this machine can
# reach it. Runs as a background process tracked via a PID file, with a
# port-based fallback in case that file ever goes stale (e.g. the process
# was started outside the normal flow) — see dashboard_port_pid.

DASHBOARD_PORT=8765
DASHBOARD_PID_FILE="$SCRIPT_DIR/dashboard/.dashboard.pid"
DASHBOARD_LOG_FILE="$SCRIPT_DIR/dashboard/.dashboard.log"

# Best-effort: PID of whatever's actually bound to DASHBOARD_PORT, straight
# from the kernel — independent of our own PID-file bookkeeping.
dashboard_port_pid() {
    command -v fuser >/dev/null 2>&1 || return 0
    fuser "${DASHBOARD_PORT}/tcp" 2>/dev/null | tr -d ' '
}

dashboard_is_running() {
    if [ -f "$DASHBOARD_PID_FILE" ]; then
        local pid
        pid="$(cat "$DASHBOARD_PID_FILE" 2>/dev/null)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            return 0
        fi
    fi
    # PID file missing or stale — fall back to checking the real port.
    [ -n "$(dashboard_port_pid)" ]
}

start_dashboard() {
    if dashboard_is_running; then
        ok "Dashboard already running: http://127.0.0.1:${DASHBOARD_PORT}"
        return 0
    fi

    if ! command -v python3 >/dev/null 2>&1; then
        err "python3 is required for the dashboard but isn't installed."
        return 1
    fi

    nohup python3 "$SCRIPT_DIR/dashboard/server.py" >"$DASHBOARD_LOG_FILE" 2>&1 &
    disown
    echo $! > "$DASHBOARD_PID_FILE"

    sleep 1
    if dashboard_is_running; then
        ok "Dashboard started: http://127.0.0.1:${DASHBOARD_PORT}"
    else
        err "Dashboard failed to start. Check $DASHBOARD_LOG_FILE"
        rm -f "$DASHBOARD_PID_FILE"
        return 1
    fi
}

stop_dashboard() {
    local stopped=0

    if [ -f "$DASHBOARD_PID_FILE" ]; then
        local pid
        pid="$(cat "$DASHBOARD_PID_FILE" 2>/dev/null)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null
            stopped=1
        fi
    fi

    # Also kill whatever's actually bound to the port, in case the PID file
    # was stale/missing/wrong (e.g. the process was started outside the
    # normal start_dashboard flow).
    local port_pid
    port_pid="$(dashboard_port_pid)"
    if [ -n "$port_pid" ]; then
        kill "$port_pid" 2>/dev/null
        stopped=1
    fi

    rm -f "$DASHBOARD_PID_FILE"

    if [ "$stopped" -eq 1 ]; then
        ok "Dashboard stopped."
    else
        warn "Dashboard is not running."
    fi
}
