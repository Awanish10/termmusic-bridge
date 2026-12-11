#!/usr/bin/env bash
# ==============================================================================
# lib/player.sh — Playback engine, YouTube extraction, and mpv IPC controls
# ==============================================================================

CURRENT_VOLUME="${DEFAULT_VOLUME:-80}"
SHUFFLE_ACTIVE=false
IPC_TOOL=""
HAS_JQ=false
HAS_SHUF=false
LAST_ERROR_MSG=""

set_last_error() {
    LAST_ERROR_MSG="$1"
    if [[ -n "${RUNTIME_DIR:-}" && -d "${RUNTIME_DIR:-}" ]]; then
        printf '%s' "$1" > "${RUNTIME_DIR}/last_error" 2>/dev/null || true
    fi
}

clear_last_error() {
    LAST_ERROR_MSG=""
    if [[ -n "${RUNTIME_DIR:-}" ]]; then
        rm -f -- "${RUNTIME_DIR}/last_error" 2>/dev/null || true
    fi
}

get_last_error() {
    if [[ -n "${LAST_ERROR_MSG:-}" ]]; then
        printf '%s' "$LAST_ERROR_MSG"
    elif [[ -n "${RUNTIME_DIR:-}" && -f "${RUNTIME_DIR}/last_error" ]]; then
        cat -- "${RUNTIME_DIR}/last_error" 2>/dev/null || true
    fi
}

# ------------------------------------------------------------------------------
# Dependency detection
# ------------------------------------------------------------------------------
check_dependencies() {
    local missing=()

    if ! command -v mpv >/dev/null 2>&1; then
        missing+=("mpv")
    fi

    if ! command -v yt-dlp >/dev/null 2>&1; then
        missing+=("yt-dlp")
    fi

    if command -v socat >/dev/null 2>&1; then
        IPC_TOOL="socat"
    elif command -v nc >/dev/null 2>&1; then
        IPC_TOOL="nc"
    else
        missing+=("socat")
    fi

    if command -v jq >/dev/null 2>&1; then
        HAS_JQ=true
    fi

    if command -v shuf >/dev/null 2>&1; then
        HAS_SHUF=true
    fi

    if (( ${#missing[@]} > 0 )); then
        printf '%sError: Missing required dependencies:%s %s\n\n' \
            "${C_RED:-}" "${C_RESET:-}" "${missing[*]}" >&2
        if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
            printf 'Install them in Termux with:\n' >&2
            for dep in "${missing[@]}"; do
                case "$dep" in
                    mpv)
                        printf '  pkg install -y mpv\n' >&2
                        ;;
                    yt-dlp)
                        printf '  pip install --upgrade yt-dlp\n' >&2
                        ;;
                    socat)
                        printf '  pkg install -y socat\n' >&2
                        ;;
                esac
            done
        else
            printf 'Install them on Ubuntu 24.04 with:\n' >&2
            for dep in "${missing[@]}"; do
                case "$dep" in
                    mpv)
                        printf '  sudo apt update && sudo apt install -y mpv\n' >&2
                        ;;
                    yt-dlp)
                        printf '  pipx install yt-dlp   # or: sudo apt install -y yt-dlp\n' >&2
                        ;;
                    socat)
                        printf '  sudo apt update && sudo apt install -y socat\n' >&2
                        ;;
                esac
            done
        fi
        return 1
    fi

    return 0
}

# ------------------------------------------------------------------------------
# JSON & string helpers
# ------------------------------------------------------------------------------
json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\r'/\\r}"
    s="${s//$'\n'/\\n}"
    printf '%s' "$s"
}

json_extract_data() {
    local json="$1"
    if [[ -z "$json" ]]; then
        return 1
    fi
    # Ignore unsolicited mpv event lines if multiple JSON lines were returned
    local reply_line
    reply_line=$(printf '%s\n' "$json" | grep -m1 '"error":' || true)
    [[ -n "$reply_line" ]] && json="$reply_line"

    if [[ "$HAS_JQ" == "true" ]]; then
        local err
        err=$(printf '%s\n' "$json" | jq -r '.error // empty' 2>/dev/null)
        if [[ "$err" != "success" ]]; then
            return 1
        fi
        printf '%s\n' "$json" | jq -r 'if .data == null then "" else (.data | tostring) end' 2>/dev/null
        return 0
    fi

    # Pure-Bash fallback when jq is unavailable
    if [[ "$json" != *'"error":"success"'* ]]; then
        return 1
    fi
    if [[ "$json" =~ \"data\":\"(([^\"\\]|\\.)*)\" ]]; then
        local val="${BASH_REMATCH[1]}"
        val="${val//\\\"/\"}"
        val="${val//\\\\/\\}"
        printf '%s' "$val"
        return 0
    elif [[ "$json" =~ \"data\":(true|false|null|-?[0-9]+(\.[0-9]+)?) ]]; then
        local val="${BASH_REMATCH[1]}"
        [[ "$val" == "null" ]] && val=""
        printf '%s' "$val"
        return 0
    fi
    return 1
}

format_time() {
    local raw="${1:-0}"
    local secs="${raw%%.*}"
    if [[ ! "$secs" =~ ^[0-9]+$ ]]; then
        printf '00:00'
        return
    fi
    local hours=$(( secs / 3600 ))
    local mins=$(( (secs % 3600) / 60 ))
    local rem=$(( secs % 60 ))
    if (( hours > 0 )); then
        printf '%d:%02d:%02d' "$hours" "$mins" "$rem"
    else
        printf '%02d:%02d' "$mins" "$rem"
    fi
}

is_url() {
    local s="$1"
    [[ "$s" =~ ^https?:// ]]
}

is_youtube_url() {
    local s="$1"
    [[ "$s" =~ ^https?://([a-zA-Z0-9-]+\.)?(youtube\.com|youtu\.be|music\.youtube\.com)/ ]]
}

is_youtube_playlist_url() {
    local s="$1"
    is_youtube_url "$s" && [[ "$s" =~ [?\&]list= ]]
}

resolve_target_for_mpv() {
    local item="$1"
    if is_url "$item" || [[ "$item" == ytdl://* || "$item" == edl://* || "$item" == file://* || -e "$item" ]]; then
        printf '%s' "$item"
    else
        printf 'ytdl://ytsearch1:%s' "$item"
    fi
}

shuffle_lines() {
    if [[ "$HAS_SHUF" == "true" ]]; then
        shuf
        return $?
    fi

    # Pure-Bash Fisher-Yates shuffle fallback
    local -a items=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] && items+=("$line")
    done
    local i j tmp
    for (( i=${#items[@]}-1; i>0; i-- )); do
        j=$(( RANDOM % (i + 1) ))
        tmp="${items[i]}"
        items[i]="${items[j]}"
        items[j]="$tmp"
    done
    for line in "${items[@]}"; do
        printf '%s\n' "$line"
    done
}

# ------------------------------------------------------------------------------
# mpv daemon & IPC management
# ------------------------------------------------------------------------------
mpv_is_running() {
    if [[ -f "$MPV_PID_FILE" ]]; then
        local pid
        pid=$(<"$MPV_PID_FILE")
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null && [[ -S "$MPV_SOCKET" ]]; then
            return 0
        fi
    fi
    return 1
}

mpv_start() {
    if mpv_is_running; then
        return 0
    fi

    init_directories || return 1
    rm -f -- "$MPV_SOCKET" "$MPV_PID_FILE"
    : > "$MPV_LOG_FILE"

    local -a mpv_args=(
        --no-video
        --idle=yes
        --really-quiet
        --ytdl=yes
        --ytdl-format="$MPV_AUDIO_FORMAT"
        --cache=yes
        --stream-lavf-o=reconnect=1,reconnect_streamed=1,reconnect_delay_max=5
        --volume="$CURRENT_VOLUME"
        --input-ipc-server="$MPV_SOCKET"
        --log-file="$MPV_LOG_FILE"
    )

    if command -v setsid >/dev/null 2>&1; then
        setsid mpv "${mpv_args[@]}" </dev/null >/dev/null 2>&1 &
    else
        nohup mpv "${mpv_args[@]}" </dev/null >/dev/null 2>&1 &
    fi

    local pid=$!
    printf '%s\n' "$pid" > "$MPV_PID_FILE"

    # Wait up to 3 seconds for IPC socket
    local i
    for (( i=0; i<30; i++ )); do
        if [[ -S "$MPV_SOCKET" ]]; then
            return 0
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            LAST_ERROR_MSG="Failed to start mpv audio engine."
            return 1
        fi
        sleep 0.1
    done

    LAST_ERROR_MSG="Timed out waiting for mpv IPC socket."
    return 1
}

mpv_stop_daemon() {
    if [[ -S "$MPV_SOCKET" ]]; then
        mpv_ipc '{"command":["quit"]}' >/dev/null 2>&1 || true
    fi
    if [[ -f "$MPV_PID_FILE" ]]; then
        local pid
        pid=$(<"$MPV_PID_FILE")
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            local i
            for (( i=0; i<10; i++ )); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.1
            done
            if kill -0 "$pid" 2>/dev/null; then
                kill -TERM "$pid" 2>/dev/null || true
                sleep 0.2
                kill -KILL "$pid" 2>/dev/null || true
            fi
        fi
    fi
    rm -f -- "$MPV_SOCKET" "$MPV_PID_FILE"
}

cleanup_runtime() {
    sleep_timer_cancel
    mpv_stop_daemon
    if [[ -n "${RUNTIME_DIR:-}" && -d "$RUNTIME_DIR" ]]; then
        rm -rf -- "$RUNTIME_DIR"
    fi
}

mpv_ipc() {
    local payload="$1"
    if [[ ! -S "$MPV_SOCKET" ]]; then
        return 1
    fi

    if [[ "$IPC_TOOL" == "socat" ]]; then
        printf '%s\n' "$payload" | socat -t 1 - UNIX-CONNECT:"$MPV_SOCKET" 2>/dev/null
    else
        printf '%s\n' "$payload" | nc -U -N -w 1 "$MPV_SOCKET" 2>/dev/null
    fi
}

mpv_get_prop() {
    local prop="$1"
    local esc_prop
    esc_prop=$(json_escape "$prop")
    local resp
    resp=$(mpv_ipc "{\"command\":[\"get_property\",\"${esc_prop}\"]}") || return 1
    json_extract_data "$resp"
}

mpv_set_prop() {
    local prop="$1"
    local val="$2"
    local is_raw="${3:-false}"
    local esc_prop
    esc_prop=$(json_escape "$prop")
    local payload
    if [[ "$is_raw" == "true" ]]; then
        payload="{\"command\":[\"set_property\",\"${esc_prop}\",${val}]}"
    else
        local esc_val
        esc_val=$(json_escape "$val")
        payload="{\"command\":[\"set_property\",\"${esc_prop}\",\"${esc_val}\"]}"
    fi
    local resp
    resp=$(mpv_ipc "$payload") || return 1
    [[ "$resp" == *'"error":"success"'* ]]
}

mpv_cmd() {
    local parts=()
    local arg
    for arg in "$@"; do
        parts+=("\"$(json_escape "$arg")\"")
    done
    local joined
    joined=$(IFS=,; printf '%s' "${parts[*]}")
    local resp
    resp=$(mpv_ipc "{\"command\":[${joined}]}") || return 1
    [[ "$resp" == *'"error":"success"'* ]]
}

# ------------------------------------------------------------------------------
# YouTube Search & Playlist Extraction (yt-dlp)
# ------------------------------------------------------------------------------
classify_ytdlp_error() {
    local err_text="$1"
    if [[ "$err_text" == *"Unable to resolve"* || "$err_text" == *"Temporary failure in name resolution"* || "$err_text" == *"Failed to establish"* || "$err_text" == *"timed out"* || "$err_text" == *"Network is unreachable"* ]]; then
        printf 'Network error: unable to reach YouTube. Check your internet connection.'
    elif [[ "$err_text" == *"Private playlist"* || "$err_text" == *"This playlist does not exist"* || "$err_text" == *"HTTP Error 404"* || "$err_text" == *"HTTP Error 400"* ]]; then
        printf 'Playlist or video not found, private, or invalid URL.'
    elif [[ "$err_text" == *"Sign in"* || "$err_text" == *"age"* ]]; then
        printf 'Video requires sign-in or age verification and cannot be streamed directly.'
    else
        local first_err
        first_err=$(printf '%s\n' "$err_text" | grep -m1 '^ERROR:' || printf '%s\n' "$err_text" | head -n1)
        printf 'YouTube extraction failed: %s' "${first_err:-unknown error}"
    fi
}

# Outputs lines of: video_id<TAB>duration<TAB>channel<TAB>title
search_youtube() {
    local query="$1"
    local count="${2:-$SEARCH_RESULTS_COUNT}"
    clear_last_error

    if [[ -z "$query" ]]; then
        set_last_error "Search query cannot be empty."
        return 1
    fi

    local err_file="${RUNTIME_DIR}/ytdlp_err.log"
    local out
    out=$(yt-dlp \
        --flat-playlist \
        --no-warnings \
        --ignore-errors \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s"$'\t'"%(duration_string)s"$'\t'"%(channel)s"$'\t'"%(title)s" \
        -- "ytsearch${count}:${query}" 2>"$err_file")
    local rc=$?

    if [[ -z "$out" ]]; then
        local err_msg=""
        [[ -f "$err_file" ]] && err_msg=$(<"$err_file")
        if [[ $rc -ne 0 && -n "$err_msg" ]]; then
            set_last_error "$(classify_ytdlp_error "$err_msg")"
        else
            set_last_error "No YouTube results found for \"$query\"."
        fi
        return 1
    fi

    printf '%s\n' "$out"
    return 0
}

# ------------------------------------------------------------------------------
# Auto-Radio (YouTube Mix), Offline Download, Sleep Timer & Audio Handoff
# ------------------------------------------------------------------------------
extract_video_id_from_target() {
    local input="$1"
    clear_last_error

    if [[ "$input" =~ [?\&]v=([a-zA-Z0-9_-]{11}) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    elif [[ "$input" =~ youtu\.be/([a-zA-Z0-9_-]{11}) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    elif [[ "$input" =~ ^[a-zA-Z0-9_-]{11}$ ]]; then
        printf '%s' "$input"
        return 0
    fi

    local err_file="${RUNTIME_DIR}/ytdlp_id_err.log"
    local vid
    vid=$(yt-dlp \
        --flat-playlist \
        --no-warnings \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s" \
        -- "ytsearch1:${input}" 2>"$err_file" | head -n1)

    if [[ -z "$vid" ]]; then
        local err_msg=""
        [[ -f "$err_file" ]] && err_msg=$(<"$err_file")
        set_last_error "$(classify_ytdlp_error "$err_msg")"
        return 1
    fi
    printf '%s' "$vid"
    return 0
}

# Outputs lines of: video_id<TAB>duration<TAB>title
extract_youtube_radio() {
    local seed="$1"
    local limit="${2:-25}"
    clear_last_error

    local vid
    vid=$(extract_video_id_from_target "$seed") || return 1

    local mix_url="https://www.youtube.com/watch?v=${vid}&list=RD${vid}"
    local err_file="${RUNTIME_DIR}/ytdlp_radio_err.log"
    local out
    out=$(yt-dlp \
        --flat-playlist \
        --yes-playlist \
        --no-warnings \
        --ignore-errors \
        --playlist-end "$limit" \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s"$'\t'"%(duration_string)s"$'\t'"%(title)s" \
        -- "$mix_url" 2>"$err_file")

    if [[ -z "$out" ]]; then
        # Fallback to single resolved track if YouTube Mix is unavailable
        printf '%s\t?:??\t%s\n' "$vid" "$seed"
        return 0
    fi

    printf '%s\n' "$out"
    return 0
}

save_offline_track() {
    local target="$1"
    clear_last_error
    mkdir -p -- "$OFFLINE_DIR" || {
        set_last_error "Could not create offline directory: $OFFLINE_DIR"
        return 1
    }

    local dl_target="$target"
    if ! is_url "$target"; then
        dl_target="ytsearch1:${target}"
    fi

    yt-dlp \
        --no-warnings \
        --socket-timeout "$YTDLP_TIMEOUT" \
        -x --audio-format opus --audio-quality 0 \
        -o "${OFFLINE_DIR}/%(title)s.%(ext)s" \
        -- "$dl_target"
}

parse_duration_seconds() {
    local raw="${1,,}"
    if [[ "$raw" =~ ^[0-9]+$ ]]; then
        printf '%d' "$raw"
        return 0
    fi
    local total=0 rest="$raw"
    if [[ "$rest" =~ ^([0-9]+)h(.*)$ ]]; then
        total=$(( total + BASH_REMATCH[1] * 3600 ))
        rest="${BASH_REMATCH[2]}"
    fi
    if [[ "$rest" =~ ^([0-9]+)m(.*)$ ]]; then
        total=$(( total + BASH_REMATCH[1] * 60 ))
        rest="${BASH_REMATCH[2]}"
    fi
    if [[ "$rest" =~ ^([0-9]+)s?$ ]] && [[ -n "${BASH_REMATCH[1]}" ]]; then
        total=$(( total + BASH_REMATCH[1] ))
        rest=""
    fi
    if [[ -n "$rest" ]] || (( total <= 0 )); then
        return 1
    fi
    printf '%d' "$total"
    return 0
}

sleep_timer_cancel() {
    if [[ -n "${SLEEP_PID_FILE:-}" && -f "$SLEEP_PID_FILE" ]]; then
        local spid
        spid=$(<"$SLEEP_PID_FILE")
        if [[ "$spid" =~ ^[0-9]+$ ]] && kill -0 "$spid" 2>/dev/null; then
            kill "$spid" 2>/dev/null || true
        fi
        rm -f -- "$SLEEP_PID_FILE"
    fi
    if [[ -n "${SLEEP_UNTIL_FILE:-}" ]]; then
        rm -f -- "$SLEEP_UNTIL_FILE" 2>/dev/null || true
    fi
}

sleep_timer_start() {
    local spec="$1"
    LAST_ERROR_MSG=""

    if [[ "${spec,,}" == "off" || "${spec,,}" == "cancel" || "$spec" == "0" ]]; then
        sleep_timer_cancel
        return 0
    fi

    local secs
    if ! secs=$(parse_duration_seconds "$spec"); then
        LAST_ERROR_MSG="Invalid duration \"$spec\". Examples: 30m, 1h, 90s, 1h15m."
        return 1
    fi

    if ! mpv_is_running; then
        LAST_ERROR_MSG="Player is not running."
        return 1
    fi

    sleep_timer_cancel
    local now until
    now=$(date +%s)
    until=$(( now + secs ))
    printf '%s\n' "$until" > "$SLEEP_UNTIL_FILE"

    local script_dir_q
    script_dir_q=$(printf '%q' "$SCRIPT_DIR")
    local timer_cmd="
        source ${script_dir_q}/config.sh
        configure_runtime_paths $( [[ "$MUSIC_DAEMON_MODE" == "true" ]] && printf 'daemon' || printf 'session' )
        source ${script_dir_q}/lib/player.sh
        while (( \$(date +%s) < $until )); do
            mpv_is_running || { rm -f -- \"\$SLEEP_PID_FILE\" \"\$SLEEP_UNTIL_FILE\"; exit 0; }
            sleep 3
        done
        if mpv_is_running; then
            cur=\$(mpv_get_prop volume 2>/dev/null || printf '80')
            cur=\${cur%%.*}
            [[ \"\$cur\" =~ ^[0-9]+$ ]] || cur=80
            for step in 4 3 2 1 0; do
                mpv_set_prop volume \$(( cur * step / 5 )) true >/dev/null 2>&1 || break
                sleep 1
            done
            mpv_stop_daemon
        fi
        rm -f -- \"\$SLEEP_PID_FILE\" \"\$SLEEP_UNTIL_FILE\"
    "

    if command -v setsid >/dev/null 2>&1; then
        setsid bash -c "$timer_cmd" </dev/null >/dev/null 2>&1 &
    else
        nohup bash -c "$timer_cmd" </dev/null >/dev/null 2>&1 &
    fi
    printf '%s\n' "$!" > "$SLEEP_PID_FILE"
    return 0
}

mpv_wait_ready_and_seek() {
    local pos_sec="${1:-0}"
    local pos_int="${pos_sec%%.*}"
    [[ ! "$pos_int" =~ ^[0-9]+$ ]] && pos_int=0

    local i idle tpos saw_active=false
    for (( i=0; i<60; i++ )); do
        sleep 0.25
        mpv_is_running || return 1
        idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'unknown')
        if [[ "$idle" == "false" ]]; then
            saw_active=true
            tpos=$(mpv_get_prop "time-pos" 2>/dev/null || true)
            if [[ -n "$tpos" ]]; then
                mpv_set_prop "mute" "false" "true" >/dev/null 2>&1 || true
                mpv_set_prop "pause" "false" "true" >/dev/null 2>&1 || true
                if (( pos_int > 1 )); then
                    mpv_cmd seek "$pos_int" absolute >/dev/null 2>&1 || true
                fi
                return 0
            fi
        elif [[ "$idle" == "true" && "$saw_active" == "true" ]]; then
            return 1
        fi
    done
    return 1
}

# Prints metadata header lines followed by target<TAB>title lines for handoff
mpv_export_handoff_state() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Nothing is currently playing in daemon."
        return 1
    fi
    local idle
    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
    if [[ "$idle" == "true" ]]; then
        LAST_ERROR_MSG="Daemon is idle — nothing to hand off."
        return 1
    fi

    local pos vol ppos source_name=""
    pos=$(mpv_get_prop "time-pos" 2>/dev/null || printf '0')
    vol=$(mpv_get_prop "volume" 2>/dev/null || printf '%s' "$CURRENT_VOLUME")
    vol="${vol%%.*}"
    ppos=$(mpv_get_prop "playlist-pos" 2>/dev/null || printf '0')
    [[ ! "$ppos" =~ ^[0-9]+$ ]] && ppos=0
    if [[ -f "$QUEUE_META_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$QUEUE_META_FILE" 2>/dev/null || true
        source_name="${SOURCE:-Handoff}"
    fi

    printf 'META\t%s\t%s\t%s\t%s\n' "$vol" "$pos" "$ppos" "${source_name:-Handoff}"

    if [[ "$HAS_JQ" == "true" ]]; then
        local pl_json reply_line
        pl_json=$(mpv_ipc '{"command":["get_property","playlist"]}' 2>/dev/null || true)
        reply_line=$(printf '%s\n' "$pl_json" | grep -m1 '"error":' || true)
        [[ -n "$reply_line" ]] && pl_json="$reply_line"
        if [[ -n "$pl_json" ]]; then
            local rows
            rows=$(printf '%s\n' "$pl_json" | jq -r '.data[]? | [(.filename // ""), (.title // .filename // "")] | @tsv' 2>/dev/null || true)
            if [[ -n "$rows" ]]; then
                printf '%s\n' "$rows"
                return 0
            fi
        fi
    fi

    local path title
    path=$(mpv_get_prop "path" 2>/dev/null || true)
    title=$(mpv_get_prop "media-title" 2>/dev/null || printf '%s' "$path")
    if [[ -z "$path" ]]; then
        LAST_ERROR_MSG="Could not read active track path."
        return 1
    fi
    printf '%s\t%s\n' "$path" "$title"
    return 0
}

find_active_playback_runtime() {
    configure_runtime_paths "daemon"
    if mpv_is_running; then
        local idle
        idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
        if [[ "$idle" == "false" ]]; then
            return 0
        fi
    fi

    local dir idle
    while IFS= read -r dir; do
        [[ -d "$dir" ]] || continue
        [[ "$dir" == "${RUNTIME_BASE}/music-player-daemon" ]] && continue
        configure_runtime_paths "$dir"
        if mpv_is_running; then
            idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
            if [[ "$idle" == "false" ]]; then
                return 0
            fi
        fi
    done < <(ls -dt "${RUNTIME_BASE}"/music-player-* 2>/dev/null || true)

    return 1
}

handoff_current_playback() {
    local target="${1:-}"
    if [[ -z "$target" ]]; then
        if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
            target="laptop"
        else
            target="phone"
        fi
    fi

    local state_blob
    if ! state_blob=$(mpv_export_handoff_state); then
        return 1
    fi

    local remote_host env_prefix
    if [[ "$target" == "laptop" ]]; then
        remote_host="${MUSIC_LAPTOP_HOST:-laptop}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH" XDG_RUNTIME_DIR="/run/user/$(id -u)"'
    elif [[ "$target" == "phone" ]]; then
        remote_host="${MUSIC_PHONE_HOST:-phone}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH"'
    else
        LAST_ERROR_MSG="Unknown handoff target: $target (use 'phone' or 'laptop')."
        return 1
    fi

    if printf '%s\n' "$state_blob" | ssh -o BatchMode=yes "$remote_host" "${env_prefix} music ctl _handoff_load"; then
        player_stop >/dev/null 2>&1 || true
        return 0
    fi
    LAST_ERROR_MSG="Failed to reach \"$remote_host\". Run \"music-pair\" to link devices (or check sshd)."
    return 1
}

pull_playback_from_peer() {
    local source_peer="${1:-}"
    local local_role
    if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
        local_role="phone"
        [[ -z "$source_peer" ]] && source_peer="laptop"
    else
        local_role="laptop"
        [[ -z "$source_peer" ]] && source_peer="phone"
    fi

    local remote_host env_prefix
    if [[ "$source_peer" == "laptop" ]]; then
        remote_host="${MUSIC_LAPTOP_HOST:-laptop}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH" XDG_RUNTIME_DIR="/run/user/$(id -u)"'
    elif [[ "$source_peer" == "phone" ]]; then
        remote_host="${MUSIC_PHONE_HOST:-phone}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH"'
    else
        LAST_ERROR_MSG="Unknown source device: $source_peer (use 'phone' or 'laptop')."
        return 1
    fi

    if ! ssh -o BatchMode=yes "$remote_host" "${env_prefix} music handoff ${local_role}"; then
        LAST_ERROR_MSG="Could not pull from \"$remote_host\". Ensure a song is playing there and run \"music-pair\" if unpaired."
        return 1
    fi
}

# Outputs lines of: video_id<TAB>duration<TAB>title
extract_youtube_playlist() {
    local url="$1"
    clear_last_error

    if ! is_youtube_url "$url"; then
        set_last_error "Invalid YouTube URL: $url"
        return 1
    fi

    local err_file="${RUNTIME_DIR}/ytdlp_pl_err.log"
    local out
    out=$(yt-dlp \
        --flat-playlist \
        --yes-playlist \
        --no-warnings \
        --ignore-errors \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s"$'\t'"%(duration_string)s"$'\t'"%(title)s" \
        -- "$url" 2>"$err_file")
    local rc=$?

    if [[ -z "$out" ]]; then
        local err_msg=""
        [[ -f "$err_file" ]] && err_msg=$(<"$err_file")
        if [[ -n "$err_msg" ]]; then
            set_last_error "$(classify_ytdlp_error "$err_msg")"
        elif [[ $rc -ne 0 ]]; then
            set_last_error "Failed to load YouTube playlist."
        else
            set_last_error "Playlist is empty or unavailable."
        fi
        return 1
    fi

    printf '%s\n' "$out"
    return 0
}

# ------------------------------------------------------------------------------
# Auto-Radio (YouTube Mix), Offline Download, Sleep Timer & Audio Handoff
# ------------------------------------------------------------------------------
extract_video_id_from_target() {
    local input="$1"
    clear_last_error

    if [[ "$input" =~ [?\&]v=([a-zA-Z0-9_-]{11}) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    elif [[ "$input" =~ youtu\.be/([a-zA-Z0-9_-]{11}) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    elif [[ "$input" =~ ^[a-zA-Z0-9_-]{11}$ ]]; then
        printf '%s' "$input"
        return 0
    fi

    local err_file="${RUNTIME_DIR}/ytdlp_id_err.log"
    local vid
    vid=$(yt-dlp \
        --flat-playlist \
        --no-warnings \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s" \
        -- "ytsearch1:${input}" 2>"$err_file" | head -n1)

    if [[ -z "$vid" ]]; then
        local err_msg=""
        [[ -f "$err_file" ]] && err_msg=$(<"$err_file")
        set_last_error "$(classify_ytdlp_error "$err_msg")"
        return 1
    fi
    printf '%s' "$vid"
    return 0
}

# Outputs lines of: video_id<TAB>duration<TAB>title
extract_youtube_radio() {
    local seed="$1"
    local limit="${2:-25}"
    clear_last_error

    local vid
    vid=$(extract_video_id_from_target "$seed") || return 1

    local mix_url="https://www.youtube.com/watch?v=${vid}&list=RD${vid}"
    local err_file="${RUNTIME_DIR}/ytdlp_radio_err.log"
    local out
    out=$(yt-dlp \
        --flat-playlist \
        --yes-playlist \
        --no-warnings \
        --ignore-errors \
        --playlist-end "$limit" \
        --socket-timeout "$YTDLP_TIMEOUT" \
        --print "%(id)s"$'\t'"%(duration_string)s"$'\t'"%(title)s" \
        -- "$mix_url" 2>"$err_file")

    if [[ -z "$out" ]]; then
        # Fallback to single resolved track if YouTube Mix is unavailable
        printf '%s\t?:??\t%s\n' "$vid" "$seed"
        return 0
    fi

    printf '%s\n' "$out"
    return 0
}

save_offline_track() {
    local target="$1"
    clear_last_error
    mkdir -p -- "$OFFLINE_DIR" || {
        set_last_error "Could not create offline directory: $OFFLINE_DIR"
        return 1
    }

    local dl_target="$target"
    if ! is_url "$target"; then
        dl_target="ytsearch1:${target}"
    fi

    yt-dlp \
        --no-warnings \
        --socket-timeout "$YTDLP_TIMEOUT" \
        -x --audio-format opus --audio-quality 0 \
        -o "${OFFLINE_DIR}/%(title)s.%(ext)s" \
        -- "$dl_target"
}

parse_duration_seconds() {
    local raw="${1,,}"
    if [[ "$raw" =~ ^[0-9]+$ ]]; then
        printf '%d' "$raw"
        return 0
    fi
    local total=0 rest="$raw"
    if [[ "$rest" =~ ^([0-9]+)h(.*)$ ]]; then
        total=$(( total + BASH_REMATCH[1] * 3600 ))
        rest="${BASH_REMATCH[2]}"
    fi
    if [[ "$rest" =~ ^([0-9]+)m(.*)$ ]]; then
        total=$(( total + BASH_REMATCH[1] * 60 ))
        rest="${BASH_REMATCH[2]}"
    fi
    if [[ "$rest" =~ ^([0-9]+)s?$ ]] && [[ -n "${BASH_REMATCH[1]}" ]]; then
        total=$(( total + BASH_REMATCH[1] ))
        rest=""
    fi
    if [[ -n "$rest" ]] || (( total <= 0 )); then
        return 1
    fi
    printf '%d' "$total"
    return 0
}

sleep_timer_cancel() {
    if [[ -n "${SLEEP_PID_FILE:-}" && -f "$SLEEP_PID_FILE" ]]; then
        local spid
        spid=$(<"$SLEEP_PID_FILE")
        if [[ "$spid" =~ ^[0-9]+$ ]] && kill -0 "$spid" 2>/dev/null; then
            kill "$spid" 2>/dev/null || true
        fi
        rm -f -- "$SLEEP_PID_FILE"
    fi
    if [[ -n "${SLEEP_UNTIL_FILE:-}" ]]; then
        rm -f -- "$SLEEP_UNTIL_FILE" 2>/dev/null || true
    fi
}

sleep_timer_start() {
    local spec="$1"
    LAST_ERROR_MSG=""

    if [[ "${spec,,}" == "off" || "${spec,,}" == "cancel" || "$spec" == "0" ]]; then
        sleep_timer_cancel
        return 0
    fi

    local secs
    if ! secs=$(parse_duration_seconds "$spec"); then
        LAST_ERROR_MSG="Invalid duration \"$spec\". Examples: 30m, 1h, 90s, 1h15m."
        return 1
    fi

    if ! mpv_is_running; then
        LAST_ERROR_MSG="Player is not running."
        return 1
    fi

    sleep_timer_cancel
    local now until
    now=$(date +%s)
    until=$(( now + secs ))
    printf '%s\n' "$until" > "$SLEEP_UNTIL_FILE"

    local script_dir_q
    script_dir_q=$(printf '%q' "$SCRIPT_DIR")
    local timer_cmd="
        source ${script_dir_q}/config.sh
        configure_runtime_paths $( [[ "$MUSIC_DAEMON_MODE" == "true" ]] && printf 'daemon' || printf 'session' )
        source ${script_dir_q}/lib/player.sh
        while (( \$(date +%s) < $until )); do
            mpv_is_running || { rm -f -- \"\$SLEEP_PID_FILE\" \"\$SLEEP_UNTIL_FILE\"; exit 0; }
            sleep 3
        done
        if mpv_is_running; then
            cur=\$(mpv_get_prop volume 2>/dev/null || printf '80')
            cur=\${cur%%.*}
            [[ \"\$cur\" =~ ^[0-9]+$ ]] || cur=80
            for step in 4 3 2 1 0; do
                mpv_set_prop volume \$(( cur * step / 5 )) true >/dev/null 2>&1 || break
                sleep 1
            done
            mpv_stop_daemon
        fi
        rm -f -- \"\$SLEEP_PID_FILE\" \"\$SLEEP_UNTIL_FILE\"
    "

    if command -v setsid >/dev/null 2>&1; then
        setsid bash -c "$timer_cmd" </dev/null >/dev/null 2>&1 &
    else
        nohup bash -c "$timer_cmd" </dev/null >/dev/null 2>&1 &
    fi
    printf '%s\n' "$!" > "$SLEEP_PID_FILE"
    return 0
}

mpv_wait_ready_and_seek() {
    local pos_sec="${1:-0}"
    local pos_int="${pos_sec%%.*}"
    [[ ! "$pos_int" =~ ^[0-9]+$ ]] && pos_int=0

    local i idle tpos saw_active=false
    for (( i=0; i<60; i++ )); do
        sleep 0.25
        mpv_is_running || return 1
        idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'unknown')
        if [[ "$idle" == "false" ]]; then
            saw_active=true
            tpos=$(mpv_get_prop "time-pos" 2>/dev/null || true)
            if [[ -n "$tpos" ]]; then
                mpv_set_prop "mute" "false" "true" >/dev/null 2>&1 || true
                mpv_set_prop "pause" "false" "true" >/dev/null 2>&1 || true
                if (( pos_int > 1 )); then
                    mpv_cmd seek "$pos_int" absolute >/dev/null 2>&1 || true
                fi
                return 0
            fi
        elif [[ "$idle" == "true" && "$saw_active" == "true" ]]; then
            return 1
        fi
    done
    return 1
}

# Prints metadata header lines followed by target<TAB>title lines for handoff
mpv_export_handoff_state() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Nothing is currently playing in daemon."
        return 1
    fi
    local idle
    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
    if [[ "$idle" == "true" ]]; then
        LAST_ERROR_MSG="Daemon is idle — nothing to hand off."
        return 1
    fi

    local pos vol ppos source_name=""
    pos=$(mpv_get_prop "time-pos" 2>/dev/null || printf '0')
    vol=$(mpv_get_prop "volume" 2>/dev/null || printf '%s' "$CURRENT_VOLUME")
    vol="${vol%%.*}"
    ppos=$(mpv_get_prop "playlist-pos" 2>/dev/null || printf '0')
    [[ ! "$ppos" =~ ^[0-9]+$ ]] && ppos=0
    if [[ -f "$QUEUE_META_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$QUEUE_META_FILE" 2>/dev/null || true
        source_name="${SOURCE:-Handoff}"
    fi

    printf 'META\t%s\t%s\t%s\t%s\n' "$vol" "$pos" "$ppos" "${source_name:-Handoff}"

    if [[ "$HAS_JQ" == "true" ]]; then
        local pl_json reply_line
        pl_json=$(mpv_ipc '{"command":["get_property","playlist"]}' 2>/dev/null || true)
        reply_line=$(printf '%s\n' "$pl_json" | grep -m1 '"error":' || true)
        [[ -n "$reply_line" ]] && pl_json="$reply_line"
        if [[ -n "$pl_json" ]]; then
            local rows
            rows=$(printf '%s\n' "$pl_json" | jq -r '.data[]? | [(.filename // ""), (.title // .filename // "")] | @tsv' 2>/dev/null || true)
            if [[ -n "$rows" ]]; then
                printf '%s\n' "$rows"
                return 0
            fi
        fi
    fi

    local path title
    path=$(mpv_get_prop "path" 2>/dev/null || true)
    title=$(mpv_get_prop "media-title" 2>/dev/null || printf '%s' "$path")
    if [[ -z "$path" ]]; then
        LAST_ERROR_MSG="Could not read active track path."
        return 1
    fi
    printf '%s\t%s\n' "$path" "$title"
    return 0
}

find_active_playback_runtime() {
    configure_runtime_paths "daemon"
    if mpv_is_running; then
        local idle
        idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
        if [[ "$idle" == "false" ]]; then
            return 0
        fi
    fi

    local dir idle
    while IFS= read -r dir; do
        [[ -d "$dir" ]] || continue
        [[ "$dir" == "${RUNTIME_BASE}/music-player-daemon" ]] && continue
        configure_runtime_paths "$dir"
        if mpv_is_running; then
            idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
            if [[ "$idle" == "false" ]]; then
                return 0
            fi
        fi
    done < <(ls -dt "${RUNTIME_BASE}"/music-player-* 2>/dev/null || true)

    return 1
}

handoff_current_playback() {
    local target="${1:-}"
    if [[ -z "$target" ]]; then
        if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
            target="laptop"
        else
            target="phone"
        fi
    fi

    local state_blob
    if ! state_blob=$(mpv_export_handoff_state); then
        return 1
    fi

    local remote_host env_prefix
    if [[ "$target" == "laptop" ]]; then
        remote_host="${MUSIC_LAPTOP_HOST:-laptop}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH" XDG_RUNTIME_DIR="/run/user/$(id -u)"'
    elif [[ "$target" == "phone" ]]; then
        remote_host="${MUSIC_PHONE_HOST:-phone}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH"'
    else
        LAST_ERROR_MSG="Unknown handoff target: $target (use 'phone' or 'laptop')."
        return 1
    fi

    if printf '%s\n' "$state_blob" | ssh -o BatchMode=yes "$remote_host" "${env_prefix} music ctl _handoff_load"; then
        player_stop >/dev/null 2>&1 || true
        return 0
    fi
    LAST_ERROR_MSG="Failed to reach \"$remote_host\". Run \"music-pair\" to link devices (or check sshd)."
    return 1
}

pull_playback_from_peer() {
    local source_peer="${1:-}"
    local local_role
    if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
        local_role="phone"
        [[ -z "$source_peer" ]] && source_peer="laptop"
    else
        local_role="laptop"
        [[ -z "$source_peer" ]] && source_peer="phone"
    fi

    local remote_host env_prefix
    if [[ "$source_peer" == "laptop" ]]; then
        remote_host="${MUSIC_LAPTOP_HOST:-laptop}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH" XDG_RUNTIME_DIR="/run/user/$(id -u)"'
    elif [[ "$source_peer" == "phone" ]]; then
        remote_host="${MUSIC_PHONE_HOST:-phone}"
        env_prefix='PATH="$HOME/bin:$HOME/.local/bin:$PATH"'
    else
        LAST_ERROR_MSG="Unknown source device: $source_peer (use 'phone' or 'laptop')."
        return 1
    fi

    if ! ssh -o BatchMode=yes "$remote_host" "${env_prefix} music handoff ${local_role}"; then
        LAST_ERROR_MSG="Could not pull from \"$remote_host\". Ensure a song is playing there and run \"music-pair\" if unpaired."
        return 1
    fi
}

# ------------------------------------------------------------------------------
# Playback actions
# ------------------------------------------------------------------------------
save_queue_meta() {
    local source_name="$1"
    local shuffle_flag="$2"
    {
        printf 'SOURCE=%q\n' "$source_name"
        printf 'SHUFFLE=%q\n' "$shuffle_flag"
    } > "$QUEUE_META_FILE"
}

play_single_target() {
    local target="$1"
    local display_title="${2:-$target}"
    LAST_ERROR_MSG=""

    mpv_start || return 1
    SHUFFLE_ACTIVE=false
    save_queue_meta "$display_title" "false"

    local mpv_target
    mpv_target=$(resolve_target_for_mpv "$target")
    : > "$MPV_LOG_FILE"

    if ! mpv_cmd loadfile "$mpv_target" replace; then
        LAST_ERROR_MSG="Failed to send track to mpv."
        return 1
    fi
    mpv_set_prop "pause" "false" "true" >/dev/null 2>&1 || true

    # Wait briefly to detect immediate extraction/network failures
    local i idle saw_active=false
    for (( i=0; i<24; i++ )); do
        sleep 0.25
        idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'unknown')
        if [[ "$idle" == "false" ]]; then
            saw_active=true
            local tpos
            tpos=$(mpv_get_prop "time-pos" 2>/dev/null || true)
            if [[ -n "$tpos" ]]; then
                return 0
            fi
        elif [[ "$idle" == "true" ]] && { [[ "$saw_active" == "true" ]] || (( i >= 16 )); }; then
            # Returned to idle after trying to load single item, or timed out idle
            local log_err=""
            if [[ -f "$MPV_LOG_FILE" ]]; then
                log_err=$(tail -n 20 "$MPV_LOG_FILE" | grep -E '^\[[^]]+\]\[[ef]\]|ERROR:' | tail -n 1 || true)
            fi
            if [[ -n "$log_err" ]]; then
                LAST_ERROR_MSG="Playback failed: $log_err"
            else
                LAST_ERROR_MSG="Could not play \"$display_title\". Check URL, song name, or network."
            fi
            return 1
        fi
    done

    return 0
}

# Reads lines of: raw_target<TAB>display_title from stdin or file
play_queue_from_stream() {
    local source_name="${1:-Queue}"
    local shuffle="${2:-false}"
    local start_index="${3:-0}"
    LAST_ERROR_MSG=""

    local -a raw_lines=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] && raw_lines+=("$line")
    done

    if (( ${#raw_lines[@]} == 0 )); then
        LAST_ERROR_MSG="No playable tracks found in $source_name."
        return 1
    fi

    if [[ "$shuffle" == "true" ]]; then
        local -a shuffled=()
        while IFS= read -r line; do
            [[ -n "$line" ]] && shuffled+=("$line")
        done < <(printf '%s\n' "${raw_lines[@]}" | shuffle_lines)
        raw_lines=("${shuffled[@]}")
        SHUFFLE_ACTIVE=true
        start_index=0
    else
        SHUFFLE_ACTIVE=false
    fi

    # Rotate array if start_index > 0 so chosen track starts immediately while keeping all tracks in queue
    if (( start_index > 0 && start_index < ${#raw_lines[@]} )); then
        local -a rotated=()
        local idx
        for (( idx=start_index; idx<${#raw_lines[@]}; idx++ )); do
            rotated+=("${raw_lines[idx]}")
        done
        for (( idx=0; idx<start_index; idx++ )); do
            rotated+=("${raw_lines[idx]}")
        done
        raw_lines=("${rotated[@]}")
    fi

    mpv_start || return 1
    save_queue_meta "$source_name" "$SHUFFLE_ACTIVE"
    : > "$MPV_LOG_FILE"

    local first=true
    local target mpv_target
    for line in "${raw_lines[@]}"; do
        target="${line%%$'\t'*}"
        mpv_target=$(resolve_target_for_mpv "$target")
        if [[ "$first" == "true" ]]; then
            if ! mpv_cmd loadfile "$mpv_target" replace; then
                LAST_ERROR_MSG="Failed to load first track into mpv."
                return 1
            fi
            first=false
        else
            mpv_cmd loadfile "$mpv_target" append >/dev/null 2>&1 || true
        fi
    done

    mpv_set_prop "pause" "false" "true" >/dev/null 2>&1 || true
    return 0
}

player_toggle_pause() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Nothing is currently playing."
        return 1
    fi
    local idle
    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
    if [[ "$idle" == "true" ]]; then
        LAST_ERROR_MSG="Player is idle. Play a song or playlist first."
        return 1
    fi
    mpv_cmd cycle pause
}

player_pause() {
    mpv_is_running || return 1
    mpv_set_prop "pause" "true" "true"
}

player_resume() {
    mpv_is_running || return 1
    mpv_set_prop "pause" "false" "true"
}

player_stop() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Player is already stopped."
        return 0
    fi
    mpv_cmd stop >/dev/null 2>&1 || true
    mpv_cmd playlist-clear >/dev/null 2>&1 || true
    SHUFFLE_ACTIVE=false
    rm -f -- "$QUEUE_META_FILE"
    return 0
}

player_next() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Nothing is currently playing."
        return 1
    fi
    local pos count
    pos=$(mpv_get_prop "playlist-pos" 2>/dev/null || printf '-1')
    count=$(mpv_get_prop "playlist-count" 2>/dev/null || printf '0')
    if [[ ! "$count" =~ ^[0-9]+$ ]] || (( count == 0 )); then
        LAST_ERROR_MSG="Playback queue is empty."
        return 1
    fi
    if [[ "$pos" =~ ^[0-9]+$ ]] && (( pos + 1 >= count )); then
        LAST_ERROR_MSG="Already at the last track ($((pos + 1))/$count)."
        return 1
    fi
    mpv_cmd playlist-next
}

player_prev() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Nothing is currently playing."
        return 1
    fi
    local pos count
    pos=$(mpv_get_prop "playlist-pos" 2>/dev/null || printf '-1')
    count=$(mpv_get_prop "playlist-count" 2>/dev/null || printf '0')
    if [[ ! "$count" =~ ^[0-9]+$ ]] || (( count == 0 )); then
        LAST_ERROR_MSG="Playback queue is empty."
        return 1
    fi
    if [[ "$pos" =~ ^[0-9]+$ ]] && (( pos <= 0 )); then
        LAST_ERROR_MSG="Already at the first track (1/$count)."
        return 1
    fi
    mpv_cmd playlist-prev
}

player_shuffle_active_queue() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="No active queue to shuffle."
        return 1
    fi
    local count
    count=$(mpv_get_prop "playlist-count" 2>/dev/null || printf '0')
    if [[ ! "$count" =~ ^[0-9]+$ ]] || (( count < 2 )); then
        LAST_ERROR_MSG="Need at least 2 tracks in queue to shuffle."
        return 1
    fi
    if mpv_cmd playlist-shuffle; then
        SHUFFLE_ACTIVE=true
        return 0
    fi
    LAST_ERROR_MSG="Failed to shuffle active queue."
    return 1
}

player_set_volume() {
    local vol="$1"
    LAST_ERROR_MSG=""
    if [[ ! "$vol" =~ ^[0-9]+$ ]] || (( vol < 0 || vol > MAX_VOLUME )); then
        LAST_ERROR_MSG="Volume must be between 0 and $MAX_VOLUME."
        return 1
    fi
    CURRENT_VOLUME="$vol"
    if mpv_is_running; then
        mpv_set_prop "volume" "$CURRENT_VOLUME" "true" || {
            LAST_ERROR_MSG="Failed to update volume."
            return 1
        }
    fi
    return 0
}

player_adjust_volume() {
    local delta="$1"
    local cur="$CURRENT_VOLUME"
    if mpv_is_running; then
        local live_vol
        live_vol=$(mpv_get_prop "volume" 2>/dev/null || true)
        if [[ -n "$live_vol" ]]; then
            cur="${live_vol%%.*}"
        fi
    fi
    local next=$(( cur + delta ))
    (( next < 0 )) && next=0
    (( next > MAX_VOLUME )) && next=$MAX_VOLUME
    player_set_volume "$next"
}

player_toggle_mute() {
    LAST_ERROR_MSG=""
    if ! mpv_is_running; then
        LAST_ERROR_MSG="Player is not running."
        return 1
    fi
    mpv_cmd cycle mute
}

# Populates global STATUS_* variables for UI rendering
player_refresh_status() {
    STATUS_STATE="stopped"
    STATUS_TITLE="Nothing playing"
    STATUS_TIME_POS="00:00"
    STATUS_DURATION="00:00"
    STATUS_POS_SEC=0
    STATUS_DUR_SEC=0
    STATUS_TRACK_POS=0
    STATUS_TRACK_COUNT=0
    STATUS_VOLUME="$CURRENT_VOLUME"
    STATUS_MUTE="no"
    STATUS_SOURCE=""

    if [[ -f "$QUEUE_META_FILE" ]]; then
        # shellcheck source=/dev/null
        source "$QUEUE_META_FILE" 2>/dev/null || true
        STATUS_SOURCE="${SOURCE:-}"
    fi

    if ! mpv_is_running; then
        return 0
    fi

    local vol mute
    vol=$(mpv_get_prop "volume" 2>/dev/null || printf '%s' "$CURRENT_VOLUME")
    [[ -n "$vol" ]] && STATUS_VOLUME="${vol%%.*}" && CURRENT_VOLUME="$STATUS_VOLUME"
    mute=$(mpv_get_prop "mute" 2>/dev/null || printf 'no')
    [[ "$mute" == "true" ]] && STATUS_MUTE="yes" || STATUS_MUTE="no"

    local idle
    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
    if [[ "$idle" == "true" ]]; then
        STATUS_STATE="stopped"
        return 0
    fi

    local paused
    paused=$(mpv_get_prop "pause" 2>/dev/null || printf 'false')
    if [[ "$paused" == "true" ]]; then
        STATUS_STATE="paused"
    else
        STATUS_STATE="playing"
    fi

    local title
    title=$(mpv_get_prop "media-title" 2>/dev/null || true)
    if [[ -z "$title" ]]; then
        title=$(mpv_get_prop "filename" 2>/dev/null || printf 'Loading...')
    fi
    # Clean raw ytdl:// prefix while stream is resolving
    title="${title#ytdl://}"
    if [[ "$title" == ytsearch1:* ]]; then
        title="Resolving: ${title#ytsearch1:}"
    fi
    STATUS_TITLE="$title"

    local pos_raw dur_raw
    pos_raw=$(mpv_get_prop "time-pos" 2>/dev/null || printf '0')
    dur_raw=$(mpv_get_prop "duration" 2>/dev/null || printf '0')
    STATUS_POS_SEC="${pos_raw%%.*}"
    STATUS_DUR_SEC="${dur_raw%%.*}"
    [[ ! "$STATUS_POS_SEC" =~ ^[0-9]+$ ]] && STATUS_POS_SEC=0
    [[ ! "$STATUS_DUR_SEC" =~ ^[0-9]+$ ]] && STATUS_DUR_SEC=0
    STATUS_TIME_POS=$(format_time "$STATUS_POS_SEC")
    STATUS_DURATION=$(format_time "$STATUS_DUR_SEC")

    local ppos pcnt
    ppos=$(mpv_get_prop "playlist-pos" 2>/dev/null || printf '0')
    pcnt=$(mpv_get_prop "playlist-count" 2>/dev/null || printf '0')
    [[ "$ppos" =~ ^[0-9]+$ ]] && STATUS_TRACK_POS=$(( ppos + 1 ))
    [[ "$pcnt" =~ ^[0-9]+$ ]] && STATUS_TRACK_COUNT="$pcnt"
}

player_print_status() {
    player_refresh_status
    printf 'State   : %s\n' "$STATUS_STATE"
    printf 'Track   : %s\n' "$STATUS_TITLE"
    if [[ -n "$STATUS_SOURCE" ]]; then
        printf 'Source  : %s\n' "$STATUS_SOURCE"
    fi
    if (( STATUS_TRACK_COUNT > 0 )); then
        printf 'Queue   : %d/%d\n' "$STATUS_TRACK_POS" "$STATUS_TRACK_COUNT"
    fi
    printf 'Time    : %s / %s\n' "$STATUS_TIME_POS" "$STATUS_DURATION"
    printf 'Volume  : %s%% (Mute: %s)\n' "$STATUS_VOLUME" "$STATUS_MUTE"
    if [[ -n "${SLEEP_UNTIL_FILE:-}" && -f "$SLEEP_UNTIL_FILE" ]]; then
        local until now rem
        until=$(<"$SLEEP_UNTIL_FILE")
        now=$(date +%s)
        if [[ "$until" =~ ^[0-9]+$ ]] && (( until > now )); then
            rem=$(( until - now ))
            printf 'Sleep   : %s remaining\n' "$(format_time "$rem")"
        fi
    fi
}
