#!/usr/bin/env bash
# ==============================================================================
# lib/ui.sh — Terminal user interface, menus, and live player dashboard
# ==============================================================================

SELECTED_PLAYLIST=""
UI_FLASH_MSG=""
UI_FLASH_TYPE=""

# ------------------------------------------------------------------------------
# Formatting & terminal helpers
# ------------------------------------------------------------------------------
ui_clear() {
    if [[ -t 1 ]]; then
        printf '\033[2J\033[H'
    fi
}

ui_term_width() {
    local cols
    cols=$(tput cols 2>/dev/null || printf '80')
    [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
    (( cols < 50 )) && cols=50
    (( cols > 100 )) && cols=100
    printf '%d' "$cols"
}

ui_truncate() {
    local text="$1"
    local max_len="$2"
    if (( ${#text} > max_len && max_len > 3 )); then
        printf '%s...' "${text:0:$((max_len - 3))}"
    else
        printf '%s' "$text"
    fi
}

ui_hr() {
    local w
    w=$(ui_term_width)
    local line
    printf -v line '%*s' "$w" ''
    printf '%s%s%s\n' "$C_GRAY" "${line// /─}" "$C_RESET"
}

ui_header() {
    ui_clear
    printf '%s%s  ♫  %s%s  %sTerminal YouTube Music Player v%s%s\n' \
        "$C_BOLD" "$C_CYAN" "$APP_NAME" "$C_RESET" "$C_GRAY" "$APP_VERSION" "$C_RESET"
    ui_hr
}

ui_msg_ok()   { printf '%s✓ %s%s\n' "$C_GREEN" "$1" "$C_RESET"; }
ui_msg_err()  { printf '%s✗ %s%s\n' "$C_RED" "$1" "$C_RESET" >&2; }
ui_msg_warn() { printf '%s! %s%s\n' "$C_YELLOW" "$1" "$C_RESET"; }
ui_msg_info() { printf '%s• %s%s\n' "$C_BLUE" "$1" "$C_RESET"; }

set_flash() {
    UI_FLASH_TYPE="$1"
    UI_FLASH_MSG="$2"
}

show_flash() {
    if [[ -z "$UI_FLASH_MSG" ]]; then
        return
    fi
    case "$UI_FLASH_TYPE" in
        ok)   ui_msg_ok "$UI_FLASH_MSG" ;;
        err)  ui_msg_err "$UI_FLASH_MSG" ;;
        warn) ui_msg_warn "$UI_FLASH_MSG" ;;
        *)    ui_msg_info "$UI_FLASH_MSG" ;;
    esac
    UI_FLASH_MSG=""
    UI_FLASH_TYPE=""
}

ui_pause_prompt() {
    printf '\n%sPress Enter to continue...%s' "$C_GRAY" "$C_RESET"
    read -r _ || true
}

ui_confirm() {
    local prompt="${1:-Are you sure?}"
    local ans
    printf '%s%s [y/N]: %s' "$C_YELLOW" "$prompt" "$C_RESET"
    read -r ans || return 1
    [[ "$ans" =~ ^[Yy]([Ee][Ss])?$ ]]
}

ui_progress_bar() {
    local pos="$1"
    local dur="$2"
    local width="${3:-28}"
    local filled=0

    if (( dur > 0 && pos >= 0 )); then
        filled=$(( pos * width / dur ))
        (( filled > width )) && filled=$width
    fi
    local empty=$(( width - filled ))

    local bar_fill="" bar_empty=""
    (( filled > 0 )) && printf -v bar_fill '%*s' "$filled" '' && bar_fill="${bar_fill// /█}"
    (( empty > 0 )) && printf -v bar_empty '%*s' "$empty" '' && bar_empty="${bar_empty// /░}"

    printf '%s[%s%s%s%s%s]%s' \
        "$C_GRAY" "$C_CYAN" "$bar_fill" "$C_GRAY" "$bar_empty" "$C_GRAY" "$C_RESET"
}

ui_volume_bar() {
    local vol="$1"
    local mute="$2"
    local width="${3:-14}"
    if [[ "$mute" == "yes" ]]; then
        printf '%s[MUTED (%s%%)]%s' "$C_YELLOW" "$vol" "$C_RESET"
        return
    fi
    local capped=$vol
    (( capped > 100 )) && capped=100
    local filled=$(( capped * width / 100 ))
    local empty=$(( width - filled ))
    local bar_fill="" bar_empty=""
    (( filled > 0 )) && printf -v bar_fill '%*s' "$filled" '' && bar_fill="${bar_fill// /█}"
    (( empty > 0 )) && printf -v bar_empty '%*s' "$empty" '' && bar_empty="${bar_empty// /░}"
    printf '%s[%s%s%s%s]%s %s%s%%%s' \
        "$C_GRAY" "$C_GREEN" "$bar_fill" "$C_GRAY" "$bar_empty" "$C_RESET" \
        "$C_WHITE" "$vol" "$C_RESET"
}

ui_now_playing_box() {
    player_refresh_status
    local w
    w=$(ui_term_width)
    local title_max=$(( w - 16 ))

    local state_badge
    case "$STATUS_STATE" in
        playing) state_badge="${C_GREEN}${C_BOLD}▶ PLAYING${C_RESET}" ;;
        paused)  state_badge="${C_YELLOW}${C_BOLD}⏸ PAUSED ${C_RESET}" ;;
        *)       state_badge="${C_GRAY}${C_BOLD}⏹ STOPPED${C_RESET}" ;;
    esac

    local display_title
    display_title=$(ui_truncate "$STATUS_TITLE" "$title_max")

    local shuffle_badge="${C_GRAY}OFF${C_RESET}"
    [[ "$SHUFFLE_ACTIVE" == "true" ]] && shuffle_badge="${C_MAGENTA}ON${C_RESET}"

    local vol_label="${STATUS_VOLUME}%"
    [[ "$STATUS_MUTE" == "yes" ]] && vol_label="${C_YELLOW}MUTED${C_RESET}"

    local track_info=""
    if (( STATUS_TRACK_COUNT > 0 )); then
        track_info="  ${C_GRAY}|${C_RESET}  Track ${C_WHITE}${STATUS_TRACK_POS}/${STATUS_TRACK_COUNT}${C_RESET}"
    fi

    printf '  %s  %s%s%s\n' "$state_badge" "$C_WHITE" "$display_title" "$C_RESET"
    if [[ "$STATUS_STATE" != "stopped" ]]; then
        printf '  %s  %s%s / %s%s%s  %s|%s  Shuffle: %s  %s|%s  Vol: %s%s%s\n' \
            "$(ui_progress_bar "$STATUS_POS_SEC" "$STATUS_DUR_SEC" 22)" \
            "$C_CYAN" "$STATUS_TIME_POS" "$STATUS_DURATION" "$C_RESET" \
            "$track_info" \
            "$C_GRAY" "$C_RESET" "$shuffle_badge" \
            "$C_GRAY" "$C_RESET" "$C_GREEN" "$vol_label" "$C_RESET"
    else
        printf '  %sIdle — choose an option below to start listening%s  %s|%s  Vol: %s%s%s\n' \
            "$C_GRAY" "$C_RESET" "$C_GRAY" "$C_RESET" "$C_GREEN" "$vol_label" "$C_RESET"
    fi
    ui_hr
}

# ------------------------------------------------------------------------------
# Live Mini-Player Dashboard
# ------------------------------------------------------------------------------
ui_live_player() {
    local mode="${1:-direct}" # "direct" (CLI playback) or "menu" (opened from menu)
    local has_started=false
    local idle_ticks=0

    trap 'tput cnorm 2>/dev/null || true' RETURN
    tput civis 2>/dev/null || true
    ui_clear

    while true; do
        player_refresh_status

        if [[ "$STATUS_STATE" == "playing" || "$STATUS_STATE" == "paused" ]]; then
            has_started=true
            idle_ticks=0
        elif [[ "$STATUS_STATE" == "stopped" ]]; then
            (( idle_ticks++ ))
            if [[ "$mode" == "direct" ]]; then
                if [[ "$has_started" == "true" ]] || (( idle_ticks >= 20 )); then
                    break
                fi
            fi
        fi

        printf '\033[H'
        local w
        w=$(ui_term_width)
        printf '%s%s  ♫  %s — Now Playing%s\033[K\n' "$C_BOLD" "$C_CYAN" "$APP_NAME" "$C_RESET"
        ui_hr

        local state_str
        case "$STATUS_STATE" in
            playing) state_str="${C_GREEN}${C_BOLD}▶ PLAYING${C_RESET}" ;;
            paused)  state_str="${C_YELLOW}${C_BOLD}⏸ PAUSED${C_RESET}" ;;
            *)       state_str="${C_GRAY}⏳ LOADING / STOPPED${C_RESET}" ;;
        esac

        local title_trunc
        title_trunc=$(ui_truncate "$STATUS_TITLE" $(( w - 12 )))

        printf '  Status : %s\033[K\n' "$state_str"
        printf '  Track  : %s%s%s\033[K\n' "$C_WHITE" "$title_trunc" "$C_RESET"

        if [[ -n "$STATUS_SOURCE" ]]; then
            printf '  Source : %s%s%s\033[K\n' "$C_GRAY" "$(ui_truncate "$STATUS_SOURCE" $(( w - 12 )))" "$C_RESET"
        fi

        if (( STATUS_TRACK_COUNT > 0 )); then
            printf '  Queue  : %s%d / %d%s\033[K\n' "$C_CYAN" "$STATUS_TRACK_POS" "$STATUS_TRACK_COUNT" "$C_RESET"
        fi

        printf '\n  %s  %s%s / %s%s\033[K\n' \
            "$(ui_progress_bar "$STATUS_POS_SEC" "$STATUS_DUR_SEC" 32)" \
            "$C_CYAN" "$STATUS_TIME_POS" "$STATUS_DURATION" "$C_RESET"

        local shuf_str="${C_GRAY}OFF${C_RESET}"
        [[ "$SHUFFLE_ACTIVE" == "true" ]] && shuf_str="${C_MAGENTA}ON${C_RESET}"
        printf '  Volume : %s   Shuffle: %s\033[K\n' \
            "$(ui_volume_bar "$STATUS_VOLUME" "$STATUS_MUTE" 14)" "$shuf_str"

        printf '\033[K\n'
        ui_hr
        if [[ "$mode" == "menu" ]]; then
            printf '  %s[Space/p]%s Pause  %s[←/→]%s Seek  %s[n/b]%s Track  %s[+/-]%s Vol  %s[m]%s Mute  %s[s]%s Shuffle  %s[q]%s Menu\033[K\n' \
                "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" \
                "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_YELLOW" "$C_RESET"
        else
            printf '  %s[Space/p]%s Pause  %s[←/→]%s Seek  %s[n/b]%s Track  %s[+/-]%s Vol  %s[m]%s Mute  %s[q]%s Detach  %s[x]%s Stop\033[K\n' \
                "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" \
                "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_YELLOW" "$C_RESET" "$C_RED" "$C_RESET"
        fi
        printf '\033[J'

        local key=""
        IFS= read -rsn1 -t 1 key || true
        if [[ "$key" == $'\033' ]]; then
            local seq=""
            IFS= read -rsn2 -t 0.05 seq || true
            case "$seq" in
                "[C") player_seek 10 >/dev/null 2>&1 || true ;;
                "[D") player_seek -10 >/dev/null 2>&1 || true ;;
            esac
            continue
        fi
        case "$key" in
            " "|p|P)
                player_toggle_pause >/dev/null 2>&1 || true
                ;;
            ">"|".")
                player_seek 10 >/dev/null 2>&1 || true
                ;;
            "<"|",")
                player_seek -10 >/dev/null 2>&1 || true
                ;;
            n|N)
                player_next >/dev/null 2>&1 || true
                ;;
            b|B)
                player_prev >/dev/null 2>&1 || true
                ;;
            +|"=")
                player_adjust_volume "$VOLUME_STEP" >/dev/null 2>&1 || true
                ;;
            -|_)
                player_adjust_volume "-$VOLUME_STEP" >/dev/null 2>&1 || true
                ;;
            m|M)
                player_toggle_mute >/dev/null 2>&1 || true
                ;;
            s|S)
                player_shuffle_active_queue >/dev/null 2>&1 || true
                ;;
            q|Q|d|D)
                if [[ "$mode" != "menu" ]]; then
                    CLEANUP_ON_EXIT=false
                fi
                break
                ;;
            x|X)
                if [[ "$mode" != "menu" ]]; then
                    CLEANUP_ON_EXIT=true
                    player_stop >/dev/null 2>&1 || true
                    break
                fi
                ;;
        esac
    done

    tput cnorm 2>/dev/null || true
    printf '\n'
}

# ------------------------------------------------------------------------------
# Playlist Selection Helper (sets SELECTED_PLAYLIST)
# ------------------------------------------------------------------------------
ui_select_playlist() {
    local header_title="${1:-Select a Local Playlist}"
    SELECTED_PLAYLIST=""

    local -a files=()
    local f
    while IFS= read -r f; do
        [[ -n "$f" ]] && files+=("$f")
    done < <(list_playlists)

    if (( ${#files[@]} == 0 )); then
        ui_msg_warn "No playlists found in ${PLAYLIST_DIR}."
        return 1
    fi

    printf '%s%s%s\n\n' "$C_BOLD" "$header_title" "$C_RESET"
    local i=1 base count
    for f in "${files[@]}"; do
        base=$(basename -- "$f")
        count=$(count_playlist_songs "$f")
        printf '  %s%2d.%s %-30s %s(%d songs)%s\n' \
            "$C_CYAN" "$i" "$C_RESET" "$base" "$C_GRAY" "$count" "$C_RESET"
        (( i++ ))
    done
    printf '  %s 0.%s Back / Cancel\n\n' "$C_GRAY" "$C_RESET"

    local choice
    printf 'Choose playlist [0-%d]: ' "${#files[@]}"
    read -r choice || return 1

    if [[ -z "$choice" || "$choice" == "0" ]]; then
        return 1
    fi

    if [[ ! "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#files[@]} )); then
        ui_msg_err "Invalid selection."
        ui_pause_prompt
        return 1
    fi

    SELECTED_PLAYLIST="${files[$(( choice - 1 ))]}"
    return 0
}

ui_pick_and_add_to_playlist() {
    local song_entry="$1"
    local song_title="${2:-}"
    printf '\n'
    if ! ui_select_playlist "Add Song to Which Playlist?"; then
        return 1
    fi
    if add_song_to_playlist_file "$SELECTED_PLAYLIST" "$song_entry" "$song_title"; then
        ui_msg_ok "Added to $(basename -- "$SELECTED_PLAYLIST")"
        return 0
    else
        ui_msg_err "$LAST_ERROR_MSG"
        return 1
    fi
}

# ------------------------------------------------------------------------------
# Menu Option 1: Search & Play Song
# ------------------------------------------------------------------------------
ui_search_and_play() {
    ui_header
    printf '%s1. Search & Play Song%s\n\n' "$C_BOLD" "$C_RESET"

    local query
    printf 'Enter song name or YouTube URL (blank to cancel): '
    read -r query || return
    query=$(trim_ws "$query")
    [[ -z "$query" ]] && return

    if is_youtube_playlist_url "$query"; then
        ui_msg_info "Detected YouTube playlist URL."
        ui_play_youtube_playlist "$query"
        return
    fi

    if is_url "$query"; then
        ui_msg_info "Playing URL..."
        if play_single_target "$query" "$query"; then
            set_flash ok "Now playing: $query"
        else
            ui_msg_err "$LAST_ERROR_MSG"
            ui_pause_prompt
        fi
        return
    fi

    printf '\n%sSearching YouTube for "%s"...%s\n' "$C_CYAN" "$query" "$C_RESET"
    local results_raw
    if ! results_raw=$(search_youtube "$query" "$SEARCH_RESULTS_COUNT"); then
        ui_msg_err "$(get_last_error)"
        ui_pause_prompt
        return
    fi

    local -a ids=() durs=() chans=() titles=()
    local vid dur chan title
    while IFS=$'\t' read -r vid dur chan title; do
        [[ -z "$vid" ]] && continue
        ids+=("$vid")
        durs+=("${dur:-?:??}")
        chans+=("${chan:-YouTube}")
        titles+=("${title:-$vid}")
    done <<< "$results_raw"

    if (( ${#ids[@]} == 0 )); then
        ui_msg_err "No playable results returned."
        ui_pause_prompt
        return
    fi

    printf '\n%sSearch Results:%s\n' "$C_BOLD" "$C_RESET"
    local i w title_max
    w=$(ui_term_width)
    title_max=$(( w - 34 ))
    (( title_max < 25 )) && title_max=25

    for (( i=0; i<${#ids[@]}; i++ )); do
        printf '  %s%2d.%s %-*s %s[%s]%s %s(%s)%s\n' \
            "$C_CYAN" "$((i + 1))" "$C_RESET" \
            "$title_max" "$(ui_truncate "${titles[i]}" "$title_max")" \
            "$C_YELLOW" "${durs[i]}" "$C_RESET" \
            "$C_GRAY" "$(ui_truncate "${chans[i]}" 18)" "$C_RESET"
    done
    printf '\n  %s[1-%d]%s Play   %s[a1-a%d]%s Play & Add to Playlist   %s[0]%s Cancel\n\n' \
        "$C_CYAN" "${#ids[@]}" "$C_RESET" \
        "$C_GREEN" "${#ids[@]}" "$C_RESET" \
        "$C_GRAY" "$C_RESET"

    local pick add_after=false idx_num
    printf 'Select [1-%d] (Enter = 1): ' "${#ids[@]}"
    read -r pick || return
    pick=$(trim_ws "$pick")
    [[ -z "$pick" ]] && pick="1"
    [[ "$pick" == "0" || "$pick" == "q" || "$pick" == "c" ]] && return

    if [[ "$pick" =~ ^[Aa]([0-9]+)$ ]]; then
        add_after=true
        idx_num="${BASH_REMATCH[1]}"
    elif [[ "$pick" =~ ^[0-9]+$ ]]; then
        idx_num="$pick"
    else
        ui_msg_err "Invalid selection."
        ui_pause_prompt
        return
    fi

    if (( idx_num < 1 || idx_num > ${#ids[@]} )); then
        ui_msg_err "Selection out of range."
        ui_pause_prompt
        return
    fi

    local sel=$(( idx_num - 1 ))
    local watch_url="https://www.youtube.com/watch?v=${ids[sel]}"
    local chosen_title="${titles[sel]}"

    printf '\n%sStarting playback: %s%s\n' "$C_CYAN" "$chosen_title" "$C_RESET"
    if play_single_target "$watch_url" "$chosen_title"; then
        set_flash ok "Playing: $chosen_title"
        if [[ "$add_after" == "true" ]]; then
            ui_pick_and_add_to_playlist "$watch_url" "$chosen_title"
            ui_pause_prompt
        fi
    else
        ui_msg_err "$LAST_ERROR_MSG"
        ui_pause_prompt
    fi
}

# ------------------------------------------------------------------------------
# Menu Option 2: Play YouTube Playlist URL
# ------------------------------------------------------------------------------
ui_play_youtube_playlist() {
    local prefilled_url="${1:-}"
    ui_header
    printf '%s2. Play YouTube Playlist URL%s\n\n' "$C_BOLD" "$C_RESET"

    local url="$prefilled_url"
    if [[ -z "$url" ]]; then
        printf 'Enter YouTube playlist URL (blank to cancel): '
        read -r url || return
        url=$(trim_ws "$url")
        [[ -z "$url" ]] && return
    fi

    printf '\n%sExtracting YouTube playlist tracks...%s\n' "$C_CYAN" "$C_RESET"
    local raw_tracks
    if ! raw_tracks=$(extract_youtube_playlist "$url"); then
        ui_msg_err "$(get_last_error)"
        ui_pause_prompt
        return
    fi

    local -a queue_lines=()
    local vid dur title count=0
    while IFS=$'\t' read -r vid dur title; do
        [[ -z "$vid" ]] && continue
        queue_lines+=("https://www.youtube.com/watch?v=${vid}"$'\t'"${title:-$vid}")
        (( count++ ))
    done <<< "$raw_tracks"

    if (( count == 0 )); then
        ui_msg_err "No playable videos found in playlist."
        ui_pause_prompt
        return
    fi

    ui_msg_ok "Found $count tracks."
    printf '\n  %s1.%s Play in order\n' "$C_CYAN" "$C_RESET"
    printf '  %s2.%s Shuffle & play\n' "$C_CYAN" "$C_RESET"
    printf '  %s0.%s Cancel\n\n' "$C_GRAY" "$C_RESET"

    local mode_choice shuffle_flag="false"
    printf 'Choice [1-2] (Enter = 1): '
    read -r mode_choice || return
    mode_choice=$(trim_ws "$mode_choice")
    [[ -z "$mode_choice" ]] && mode_choice="1"

    case "$mode_choice" in
        1) shuffle_flag="false" ;;
        2) shuffle_flag="true" ;;
        0) return ;;
        *) ui_msg_err "Invalid choice."; ui_pause_prompt; return ;;
    esac

    local queue_blob
    queue_blob=$(printf '%s\n' "${queue_lines[@]}")
    if play_queue_from_stream "YouTube Playlist ($count tracks)" "$shuffle_flag" 0 <<< "$queue_blob"; then
        set_flash ok "Loaded YouTube playlist ($count tracks)"
    else
        ui_msg_err "$(get_last_error)"
        ui_pause_prompt
    fi
}

# ------------------------------------------------------------------------------
# Play a local playlist file helper
# ------------------------------------------------------------------------------
play_local_playlist_file() {
    local file_path="$1"
    local shuffle="${2:-false}"
    local start_index="${3:-0}"
    local base
    base=$(basename -- "$file_path")

    local entries
    if ! entries=$(parse_playlist_entries "$file_path"); then
        ui_msg_err "$(get_last_error)"
        return 1
    fi
    if [[ -z "$entries" ]]; then
        ui_msg_warn "Playlist \"$base\" is empty."
        return 1
    fi

    if play_queue_from_stream "$base" "$shuffle" "$start_index" <<< "$entries"; then
        return 0
    fi
    ui_msg_err "$(get_last_error)"
    return 1
}

# ------------------------------------------------------------------------------
# Menu Option 3: My Local Playlists
# ------------------------------------------------------------------------------
ui_my_playlists() {
    while true; do
        ui_header
        printf '%s3. My Local Playlists%s  %s(%s)%s\n\n' \
            "$C_BOLD" "$C_RESET" "$C_GRAY" "$PLAYLIST_DIR" "$C_RESET"

        if ! ui_select_playlist "Available Playlists"; then
            return
        fi

        local pl_path="$SELECTED_PLAYLIST"
        ui_playlist_actions_menu "$pl_path"
    done
}

ui_playlist_actions_menu() {
    local pl_path="$1"
    while [[ -f "$pl_path" ]]; do
        local base count
        base=$(basename -- "$pl_path")
        count=$(count_playlist_songs "$pl_path")

        ui_header
        printf '%sPlaylist:%s %s%s%s %s(%d songs)%s\n\n' \
            "$C_BOLD" "$C_RESET" "$C_CYAN" "$base" "$C_RESET" "$C_GRAY" "$count" "$C_RESET"

        printf '  %s1.%s Play Playlist (Sequential)\n' "$C_CYAN" "$C_RESET"
        printf '  %s2.%s Shuffle & Play Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s3.%s View Songs\n' "$C_CYAN" "$C_RESET"
        printf '  %s4.%s Add Song\n' "$C_CYAN" "$C_RESET"
        printf '  %s5.%s Remove Song\n' "$C_CYAN" "$C_RESET"
        printf '  %s6.%s Rename Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s7.%s Edit Playlist File (%s)\n' "$C_CYAN" "$C_RESET" "$EDITOR_CMD"
        printf '  %s8.%s Delete Playlist\n' "$C_RED" "$C_RESET"
        printf '  %s0.%s Back\n\n' "$C_GRAY" "$C_RESET"

        local act
        printf 'Select action [0-8]: '
        read -r act || return
        case "$act" in
            1)
                if play_local_playlist_file "$pl_path" "false" 0; then
                    set_flash ok "Playing playlist: $base"
                    return
                fi
                ui_pause_prompt
                ;;
            2)
                if play_local_playlist_file "$pl_path" "true" 0; then
                    set_flash ok "Shuffling & playing: $base"
                    return
                fi
                ui_pause_prompt
                ;;
            3)
                ui_view_specific_playlist "$pl_path"
                ;;
            4)
                ui_add_song_to_specific_playlist "$pl_path"
                ;;
            5)
                ui_remove_song_from_specific_playlist "$pl_path"
                ;;
            6)
                local new_name new_path rc=0
                printf 'New playlist name: '
                read -r new_name || continue
                new_path=$(rename_playlist_file "$pl_path" "$new_name" "false") || rc=$?
                if (( rc == 2 )); then
                    if ui_confirm "$(get_last_error) Overwrite it?"; then
                        new_path=$(rename_playlist_file "$pl_path" "$new_name" "true") && rc=0 || rc=1
                    else
                        continue
                    fi
                fi
                if (( rc == 0 )); then
                    pl_path="$new_path"
                    ui_msg_ok "Renamed to $(basename -- "$pl_path")"
                else
                    ui_msg_err "$(get_last_error)"
                fi
                ui_pause_prompt
                ;;
            7)
                if command -v "${EDITOR_CMD%% *}" >/dev/null 2>&1; then
                    "$EDITOR_CMD" -- "$pl_path"
                else
                    ui_msg_err "Editor \"$EDITOR_CMD\" not found. Set \$EDITOR or edit $pl_path manually."
                    ui_pause_prompt
                fi
                ;;
            8)
                if ui_confirm "Permanently delete \"$base\"?"; then
                    if delete_playlist_file "$pl_path"; then
                        set_flash ok "Deleted playlist: $base"
                        return
                    else
                        ui_msg_err "$LAST_ERROR_MSG"
                        ui_pause_prompt
                    fi
                fi
                ;;
            0|"")
                return
                ;;
            *)
                ui_msg_err "Invalid choice."
                sleep 0.6
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# Menu Option 4: Create New Playlist
# ------------------------------------------------------------------------------
ui_create_playlist() {
    ui_header
    printf '%s4. Create New Playlist%s\n\n' "$C_BOLD" "$C_RESET"

    local name
    printf 'Enter new playlist name (blank to cancel): '
    read -r name || return
    name=$(trim_ws "$name")
    [[ -z "$name" ]] && return

    local created_path rc=0
    created_path=$(create_playlist_file "$name" "false") || rc=$?
    if (( rc == 2 )); then
        if ui_confirm "$(get_last_error) Overwrite existing playlist?"; then
            created_path=$(create_playlist_file "$name" "true") && rc=0 || rc=1
        else
            ui_msg_info "Cancelled without overwriting existing playlist."
            ui_pause_prompt
            return
        fi
    fi

    if (( rc != 0 )); then
        ui_msg_err "$(get_last_error)"
        ui_pause_prompt
        return
    fi

    ui_msg_ok "Created playlist: $(basename -- "$created_path")"
    if ui_confirm "Add songs to this playlist now?"; then
        ui_add_song_to_specific_playlist "$created_path"
    fi
    set_flash ok "Playlist ready: $(basename -- "$created_path")"
}

# ------------------------------------------------------------------------------
# Menu Option 5: Add Song to Playlist
# ------------------------------------------------------------------------------
ui_add_song() {
    ui_header
    printf '%s5. Add Song to Playlist%s\n\n' "$C_BOLD" "$C_RESET"

    if ! ui_select_playlist "Choose Target Playlist"; then
        if ui_confirm "Create a new playlist instead?"; then
            ui_create_playlist
        fi
        return
    fi

    ui_add_song_to_specific_playlist "$SELECTED_PLAYLIST"
}

ui_add_song_to_specific_playlist() {
    local pl_path="$1"
    local base
    base=$(basename -- "$pl_path")

    while true; do
        ui_header
        printf '%sAdd Song to:%s %s%s%s\n\n' "$C_BOLD" "$C_RESET" "$C_CYAN" "$base" "$C_RESET"
        printf '  %s1.%s Search YouTube & pick a song\n' "$C_CYAN" "$C_RESET"
        printf '  %s2.%s Enter song name or YouTube URL directly\n' "$C_CYAN" "$C_RESET"
        printf '  %s0.%s Done / Back\n\n' "$C_GRAY" "$C_RESET"

        local mode
        printf 'Choice [0-2]: '
        read -r mode || return
        case "$mode" in
            1)
                local q
                printf 'Search YouTube: '
                read -r q || continue
                q=$(trim_ws "$q")
                [[ -z "$q" ]] && continue
                printf '%sSearching...%s\n' "$C_CYAN" "$C_RESET"
                local raw
                if ! raw=$(search_youtube "$q" "$SEARCH_RESULTS_COUNT"); then
                    ui_msg_err "$(get_last_error)"
                    ui_pause_prompt
                    continue
                fi
                local -a ids=() durs=() titles=()
                local vid dur chan title
                while IFS=$'\t' read -r vid dur chan title; do
                    [[ -z "$vid" ]] && continue
                    ids+=("$vid")
                    durs+=("${dur:-?:??}")
                    titles+=("${title:-$vid}")
                done <<< "$raw"

                printf '\n'
                local i
                for (( i=0; i<${#ids[@]}; i++ )); do
                    printf '  %s%2d.%s %s %s[%s]%s\n' \
                        "$C_CYAN" "$((i + 1))" "$C_RESET" "${titles[i]}" "$C_YELLOW" "${durs[i]}" "$C_RESET"
                done
                printf '  %s 0.%s Cancel\n\n' "$C_GRAY" "$C_RESET"
                local pick
                printf 'Add which song [0-%d]: ' "${#ids[@]}"
                read -r pick || continue
                [[ -z "$pick" || "$pick" == "0" ]] && continue
                if [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#ids[@]} )); then
                    local sidx=$(( pick - 1 ))
                    local url="https://www.youtube.com/watch?v=${ids[sidx]}"
                    if add_song_to_playlist_file "$pl_path" "$url" "${titles[sidx]}"; then
                        ui_msg_ok "Added: ${titles[sidx]}"
                    else
                        ui_msg_err "$LAST_ERROR_MSG"
                    fi
                else
                    ui_msg_err "Invalid choice."
                fi
                ui_pause_prompt
                ;;
            2)
                local entry
                printf 'Enter song name or YouTube URL: '
                read -r entry || continue
                entry=$(trim_ws "$entry")
                [[ -z "$entry" ]] && continue
                if add_song_to_playlist_file "$pl_path" "$entry"; then
                    ui_msg_ok "Added: $entry"
                else
                    ui_msg_err "$LAST_ERROR_MSG"
                fi
                ui_pause_prompt
                ;;
            0|"")
                return
                ;;
            *)
                ui_msg_err "Invalid choice."
                sleep 0.6
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# Menu Option 6: Remove Song from Playlist
# ------------------------------------------------------------------------------
ui_remove_song() {
    ui_header
    printf '%s6. Remove Song from Playlist%s\n\n' "$C_BOLD" "$C_RESET"

    if ! ui_select_playlist "Choose Playlist"; then
        return
    fi
    ui_remove_song_from_specific_playlist "$SELECTED_PLAYLIST"
}

ui_remove_song_from_specific_playlist() {
    local pl_path="$1"
    local base
    base=$(basename -- "$pl_path")

    while true; do
        ui_header
        printf '%sRemove Song from:%s %s%s%s\n\n' "$C_BOLD" "$C_RESET" "$C_CYAN" "$base" "$C_RESET"

        local entries
        entries=$(parse_playlist_entries "$pl_path") || { ui_msg_err "$(get_last_error)"; ui_pause_prompt; return; }
        if [[ -z "$entries" ]]; then
            ui_msg_warn "Playlist is empty."
            ui_pause_prompt
            return
        fi

        local -a labels=()
        local target title i=1
        while IFS=$'\t' read -r target title; do
            labels+=("$title")
            printf '  %s%2d.%s %s\n' "$C_CYAN" "$i" "$C_RESET" "$title"
            (( i++ ))
        done <<< "$entries"
        printf '  %s 0.%s Back\n\n' "$C_GRAY" "$C_RESET"

        local idx
        printf 'Enter song number to remove [0-%d]: ' "${#labels[@]}"
        read -r idx || return
        [[ -z "$idx" || "$idx" == "0" ]] && return

        if [[ ! "$idx" =~ ^[0-9]+$ ]] || (( idx < 1 || idx > ${#labels[@]} )); then
            ui_msg_err "Invalid song number."
            ui_pause_prompt
            continue
        fi

        local target_label="${labels[$(( idx - 1 ))]}"
        if ui_confirm "Remove \"$target_label\"?"; then
            if remove_song_from_playlist_file "$pl_path" "$idx" >/dev/null; then
                ui_msg_ok "Removed \"$target_label\""
            else
                ui_msg_err "$(get_last_error)"
            fi
            ui_pause_prompt
        fi
    done
}

# ------------------------------------------------------------------------------
# Menu Option 7: View Playlist Songs
# ------------------------------------------------------------------------------
ui_view_playlist() {
    ui_header
    printf '%s7. View Playlist Songs%s\n\n' "$C_BOLD" "$C_RESET"

    if ! ui_select_playlist "Select Playlist to View"; then
        return
    fi
    ui_view_specific_playlist "$SELECTED_PLAYLIST"
}

ui_view_specific_playlist() {
    local pl_path="$1"
    local base
    base=$(basename -- "$pl_path")

    ui_header
    printf '%sSongs in %s%s%s\n\n' "$C_BOLD" "$C_CYAN" "$base" "$C_RESET"

    local entries
    entries=$(parse_playlist_entries "$pl_path") || { ui_msg_err "$(get_last_error)"; ui_pause_prompt; return; }
    if [[ -z "$entries" ]]; then
        ui_msg_warn "This playlist has no songs yet."
        ui_pause_prompt
        return
    fi

    local target title i=1 total=0 tag
    while IFS=$'\t' read -r target title; do
        if is_url "$target"; then
            tag="${C_BLUE}[URL]${C_RESET}"
        else
            tag="${C_MAGENTA}[Search]${C_RESET}"
        fi
        printf '  %s%2d.%s %-8s %s\n' "$C_CYAN" "$i" "$C_RESET" "$tag" "$title"
        (( i++ ))
        (( total++ ))
    done <<< "$entries"

    printf '\n  Total: %s%d songs%s\n' "$C_GREEN" "$total" "$C_RESET"
    printf '  %s[1-%d]%s Play from song #   %s[p]%s Play all   %s[s]%s Shuffle & play   %s[Enter]%s Back\n\n' \
        "$C_CYAN" "$total" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_GRAY" "$C_RESET"

    local pick
    printf 'Choice: '
    read -r pick || return
    pick=$(trim_ws "$pick")
    [[ -z "$pick" || "$pick" == "0" ]] && return

    if [[ "$pick" == "p" || "$pick" == "P" ]]; then
        play_local_playlist_file "$pl_path" "false" 0 && set_flash ok "Playing: $base" || ui_pause_prompt
    elif [[ "$pick" == "s" || "$pick" == "S" ]]; then
        play_local_playlist_file "$pl_path" "true" 0 && set_flash ok "Shuffling & playing: $base" || ui_pause_prompt
    elif [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= total )); then
        play_local_playlist_file "$pl_path" "false" "$(( pick - 1 ))" && \
            set_flash ok "Playing $base from track #$pick" || ui_pause_prompt
    else
        ui_msg_err "Invalid choice."
        ui_pause_prompt
    fi
}

# ------------------------------------------------------------------------------
# Menu Option 8: Shuffle Playlist
# ------------------------------------------------------------------------------
ui_shuffle_playlist() {
    ui_header
    printf '%s8. Shuffle Playlist%s\n\n' "$C_BOLD" "$C_RESET"

    player_refresh_status
    if (( STATUS_TRACK_COUNT >= 2 )); then
        printf '  %s[c]%s Shuffle current active queue (%d tracks)\n\n' \
            "$C_MAGENTA" "$C_RESET" "$STATUS_TRACK_COUNT"
    fi

    local -a files=()
    local f
    while IFS= read -r f; do
        [[ -n "$f" ]] && files+=("$f")
    done < <(list_playlists)

    if (( ${#files[@]} == 0 && STATUS_TRACK_COUNT < 2 )); then
        ui_msg_warn "No local playlists found in ${PLAYLIST_DIR}."
        ui_pause_prompt
        return
    fi

    if (( ${#files[@]} > 0 )); then
        printf '%sLocal Playlists:%s\n' "$C_BOLD" "$C_RESET"
        local i=1 base count
        for f in "${files[@]}"; do
            base=$(basename -- "$f")
            count=$(count_playlist_songs "$f")
            printf '  %s%2d.%s %-30s %s(%d songs)%s\n' \
                "$C_CYAN" "$i" "$C_RESET" "$base" "$C_GRAY" "$count" "$C_RESET"
            (( i++ ))
        done
    fi
    printf '  %s 0.%s Back\n\n' "$C_GRAY" "$C_RESET"

    local pick
    printf 'Choose playlist to shuffle & play: '
    read -r pick || return
    pick=$(trim_ws "$pick")
    [[ -z "$pick" || "$pick" == "0" ]] && return

    if [[ "$pick" == "c" || "$pick" == "C" ]] && (( STATUS_TRACK_COUNT >= 2 )); then
        if player_shuffle_active_queue; then
            set_flash ok "Shuffled active playback queue."
        else
            ui_msg_err "$LAST_ERROR_MSG"
            ui_pause_prompt
        fi
        return
    fi

    if [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#files[@]} )); then
        local chosen="${files[$(( pick - 1 ))]}"
        if play_local_playlist_file "$chosen" "true" 0; then
            set_flash ok "Shuffling & playing: $(basename -- "$chosen")"
        else
            ui_pause_prompt
        fi
    else
        ui_msg_err "Invalid selection."
        ui_pause_prompt
    fi
}

# ------------------------------------------------------------------------------
# Menu Option 11: Volume Control
# ------------------------------------------------------------------------------
ui_volume_control() {
    while true; do
        player_refresh_status
        ui_header
        printf '%s11. Volume Control%s\n\n' "$C_BOLD" "$C_RESET"
        printf '  Current Volume: %s\n\n' "$(ui_volume_bar "$STATUS_VOLUME" "$STATUS_MUTE" 22)"
        printf '  %s[+]%s Increase (+%d%%)   %s[-]%s Decrease (-%d%%)   %s[m]%s Toggle Mute\n' \
            "$C_CYAN" "$C_RESET" "$VOLUME_STEP" "$C_CYAN" "$C_RESET" "$VOLUME_STEP" "$C_CYAN" "$C_RESET"
        printf '  %s[0-%d]%s Set exact level   %s[b/Enter]%s Back to menu\n\n' \
            "$C_CYAN" "$MAX_VOLUME" "$C_RESET" "$C_GRAY" "$C_RESET"

        local vcmd
        printf 'Volume command: '
        read -r vcmd || return
        vcmd=$(trim_ws "$vcmd")
        case "$vcmd" in
            ""|b|B|00|q)
                return
                ;;
            +|up)
                player_adjust_volume "$VOLUME_STEP" || { ui_msg_err "$LAST_ERROR_MSG"; sleep 0.8; }
                ;;
            -|down)
                player_adjust_volume "-$VOLUME_STEP" || { ui_msg_err "$LAST_ERROR_MSG"; sleep 0.8; }
                ;;
            m|M|mute)
                player_toggle_mute || { ui_msg_err "$LAST_ERROR_MSG"; sleep 0.8; }
                ;;
            *)
                if [[ "$vcmd" =~ ^[0-9]+$ ]]; then
                    player_set_volume "$vcmd" || { ui_msg_err "$LAST_ERROR_MSG"; sleep 0.8; }
                else
                    ui_msg_err "Enter +, -, m, or a number from 0 to $MAX_VOLUME."
                    sleep 0.8
                fi
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# Main Interactive Menu Loop
# ------------------------------------------------------------------------------
ui_main_menu() {
    while true; do
        ui_header
        ui_now_playing_box
        show_flash

        printf '%sMain Menu:%s\n' "$C_BOLD" "$C_RESET"
        printf '  %s 1.%s Search & Play Song\n' "$C_CYAN" "$C_RESET"
        printf '  %s 2.%s Play YouTube Playlist URL\n' "$C_CYAN" "$C_RESET"
        printf '  %s 3.%s My Local Playlists\n' "$C_CYAN" "$C_RESET"
        printf '  %s 4.%s Create New Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s 5.%s Add Song to Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s 6.%s Remove Song from Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s 7.%s View Playlist Songs\n' "$C_CYAN" "$C_RESET"
        printf '  %s 8.%s Shuffle Playlist\n' "$C_CYAN" "$C_RESET"
        printf '  %s 9.%s Play Next Song\n' "$C_CYAN" "$C_RESET"
        printf '  %s10.%s Play Previous Song\n' "$C_CYAN" "$C_RESET"
        printf '  %s11.%s Volume Control\n' "$C_CYAN" "$C_RESET"
        printf '  %s12.%s Stop & Exit\n\n' "$C_RED" "$C_RESET"

        printf '  %sQuick:%s %s[p]%s Pause/Resume  %s[s]%s Stop  %s[n]%s Next  %s[b]%s Prev  %s[+/-]%s Vol  %s[l]%s Live  %s[h]%s Handoff  %s[r]%s Refresh  %s[q]%s Detach\n\n' \
            "$C_GRAY" "$C_RESET" \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" \
            "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET" \
            "$C_MAGENTA" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_YELLOW" "$C_RESET"

        local choice
        printf '%sSelect option [1-12]: %s' "$C_BOLD" "$C_RESET"
        read -r choice || break
        choice=$(trim_ws "$choice")

        case "$choice" in
            1)  ui_search_and_play ;;
            2)  ui_play_youtube_playlist ;;
            3)  ui_my_playlists ;;
            4)  ui_create_playlist ;;
            5)  ui_add_song ;;
            6)  ui_remove_song ;;
            7)  ui_view_playlist ;;
            8)  ui_shuffle_playlist ;;
            9|n|N|next)
                if player_next; then
                    sleep 0.3
                    set_flash ok "Skipped to next track."
                else
                    set_flash warn "$LAST_ERROR_MSG"
                fi
                ;;
            10|b|B|prev)
                if player_prev; then
                    sleep 0.3
                    set_flash ok "Returned to previous track."
                else
                    set_flash warn "$LAST_ERROR_MSG"
                fi
                ;;
            11) ui_volume_control ;;
            d|D|detach|q|Q)
                if mpv_is_running; then
                    local idle
                    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
                    if [[ "$idle" == "false" ]]; then
                        CLEANUP_ON_EXIT=false
                        printf '\n%sDetached — music keeps playing in background. (Reopen: music live | Stop: music ctl stop)%s\n' "$C_CYAN" "$C_RESET"
                        return 0
                    fi
                fi
                CLEANUP_ON_EXIT=true
                player_stop >/dev/null 2>&1 || true
                printf '\n%sGoodbye! Thanks for listening with %s.%s\n' "$C_CYAN" "$APP_NAME" "$C_RESET"
                return 0
                ;;
            12|exit|quit)
                CLEANUP_ON_EXIT=true
                player_stop >/dev/null 2>&1 || true
                printf '\n%sGoodbye! Thanks for listening with %s.%s\n' "$C_CYAN" "$APP_NAME" "$C_RESET"
                return 0
                ;;
            p|P|pause|resume)
                if player_toggle_pause; then
                    set_flash ok "Toggled pause/resume."
                else
                    set_flash warn "$LAST_ERROR_MSG"
                fi
                ;;
            s|S|stop)
                player_stop >/dev/null 2>&1 || true
                set_flash info "Playback stopped."
                ;;
            +|"=")
                player_adjust_volume "$VOLUME_STEP" >/dev/null 2>&1 || true
                set_flash ok "Volume: ${CURRENT_VOLUME}%"
                ;;
            -|_)
                player_adjust_volume "-$VOLUME_STEP" >/dev/null 2>&1 || true
                set_flash ok "Volume: ${CURRENT_VOLUME}%"
                ;;
            l|L|live)
                ui_live_player "menu"
                ;;
            h|H|handoff)
                local peer="phone"
                if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
                    peer="laptop"
                fi
                local is_active=false
                if mpv_is_running; then
                    local idle
                    idle=$(mpv_get_prop "idle-active" 2>/dev/null || printf 'true')
                    [[ "$idle" == "false" ]] && is_active=true
                fi
                if [[ "$is_active" == "true" ]]; then
                    printf '%sHanding off playback to %s...%s\n' "$C_CYAN" "$peer" "$C_RESET"
                    if handoff_current_playback "$peer"; then
                        set_flash ok "Handed off playback to $peer."
                    else
                        set_flash err "$LAST_ERROR_MSG"
                    fi
                else
                    printf '%sPulling playback from %s...%s\n' "$C_CYAN" "$peer" "$C_RESET"
                    if pull_playback_from_peer "$peer"; then
                        # Re-attach menu to newly pulled local daemon
                        configure_runtime_paths "daemon"
                        CLEANUP_ON_EXIT=false
                        set_flash ok "Pulled playback from $peer."
                    else
                        set_flash err "Nothing playing locally or on $peer."
                    fi
                fi
                ;;
            ""|r|R|refresh)
                continue
                ;;
            *)
                set_flash err "Unknown option: \"$choice\". Enter 1-12 or a shortcut key."
                ;;
        esac
    done
}
