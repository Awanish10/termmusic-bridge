#!/usr/bin/env bash
# ==============================================================================
# config.sh — Configuration for Terminal YouTube Music Player
# ==============================================================================

APP_NAME="TermMusic"
APP_VERSION="1.0.0"

# Directories
PLAYLIST_DIR="${MUSIC_PLAYLIST_DIR:-$HOME/Music/Playlists}"
OFFLINE_DIR="${MUSIC_OFFLINE_DIR:-$HOME/Music/Offline}"
USER_CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/music-player/config.sh"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/music-player"
RUNTIME_BASE="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
MUSIC_DAEMON_MODE="${MUSIC_DAEMON_MODE:-false}"

# Configure runtime directory and IPC paths ("session", "daemon", or explicit dir)
configure_runtime_paths() {
    local mode="${1:-session}"
    if [[ "$mode" == "daemon" ]]; then
        MUSIC_DAEMON_MODE="true"
        RUNTIME_DIR="${RUNTIME_BASE}/music-player-daemon"
    elif [[ "$mode" == "session" ]]; then
        MUSIC_DAEMON_MODE="false"
        RUNTIME_DIR="${RUNTIME_BASE}/music-player-$$"
    else
        MUSIC_DAEMON_MODE="false"
        RUNTIME_DIR="$mode"
    fi
    MPV_SOCKET="${RUNTIME_DIR}/mpv.sock"
    MPV_PID_FILE="${RUNTIME_DIR}/mpv.pid"
    MPV_LOG_FILE="${RUNTIME_DIR}/mpv.log"
    QUEUE_META_FILE="${RUNTIME_DIR}/queue.meta"
    SLEEP_PID_FILE="${RUNTIME_DIR}/sleep.pid"
    SLEEP_UNTIL_FILE="${RUNTIME_DIR}/sleep.until"
}

if [[ "$MUSIC_DAEMON_MODE" == "true" ]]; then
    configure_runtime_paths "daemon"
else
    configure_runtime_paths "session"
fi

# Playback defaults
DEFAULT_VOLUME=80
MAX_VOLUME=130
VOLUME_STEP=10
SEARCH_RESULTS_COUNT=8
MPV_AUDIO_FORMAT="bestaudio/best"
YTDLP_TIMEOUT=25
EDITOR_CMD="${EDITOR:-nano}"

# UI settings
ENABLE_COLORS=true

# Load optional user overrides without overwriting user files
if [[ -f "$USER_CONFIG_FILE" && -r "$USER_CONFIG_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$USER_CONFIG_FILE"
fi

# Disable colors when NO_COLOR is set or stdout is not a terminal
if [[ -n "${NO_COLOR:-}" ]] || [[ ! -t 1 ]]; then
    ENABLE_COLORS=false
fi

if [[ "$ENABLE_COLORS" == "true" ]]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RED=$'\033[38;5;203m'
    C_GREEN=$'\033[38;5;114m'
    C_YELLOW=$'\033[38;5;221m'
    C_BLUE=$'\033[38;5;75m'
    C_MAGENTA=$'\033[38;5;177m'
    C_CYAN=$'\033[38;5;87m'
    C_WHITE=$'\033[38;5;255m'
    C_GRAY=$'\033[38;5;244m'
else
    C_RESET=""
    C_BOLD=""
    C_DIM=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
    C_MAGENTA=""
    C_CYAN=""
    C_WHITE=""
    C_GRAY=""
fi

init_directories() {
    mkdir -p -- "$PLAYLIST_DIR" "$RUNTIME_DIR" "$CACHE_DIR" 2>/dev/null || {
        printf 'Error: Could not initialize application directories (%s, %s).\n' \
            "$PLAYLIST_DIR" "$RUNTIME_DIR" >&2
        return 1
    }
    chmod 700 -- "$RUNTIME_DIR" 2>/dev/null || true
    return 0
}
