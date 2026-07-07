#!/usr/bin/env bash
# Start/stop the local web dashboard (dashboard/server.py).
# Binds to 127.0.0.1 only — no auth, since nothing outside this machine can
# reach it. Runs as a background process tracked via a PID file.

DASHBOARD_PORT=8765
DASHBOARD_PID_FILE="$SCRIPT_DIR/dashboard/.dashboard.pid"
DASHBOARD_LOG_FILE="$SCRIPT_DIR/dashboard/.dashboard.log"

dashboard_is_running() {
    [ -f "$DASHBOARD_PID_FILE" ] || return 1
    local pid
    pid="$(cat "$DASHBOARD_PID_FILE" 2>/dev/null)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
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
    if ! dashboard_is_running; then
        warn "Dashboard is not running."
        return 0
    fi

    local pid
    pid="$(cat "$DASHBOARD_PID_FILE")"
    kill "$pid" 2>/dev/null
    rm -f "$DASHBOARD_PID_FILE"
    ok "Dashboard stopped."
}
