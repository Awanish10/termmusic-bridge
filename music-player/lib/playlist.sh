#!/usr/bin/env bash
# ==============================================================================
# lib/playlist.sh — Local .txt playlist management in ~/Music/Playlists/
# ==============================================================================

if ! declare -F set_last_error >/dev/null 2>&1; then
    set_last_error()   { LAST_ERROR_MSG="$1"; }
    clear_last_error() { LAST_ERROR_MSG=""; }
    get_last_error()   { printf '%s' "${LAST_ERROR_MSG:-}"; }
fi

trim_ws() {
    local s="$1"
    s="${s%$'\r'}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

sanitize_playlist_name() {
    local raw
    raw=$(trim_ws "$1")
    clear_last_error

    if [[ -z "$raw" ]]; then
        set_last_error "Playlist name cannot be empty."
        return 1
    fi

    if [[ "$raw" == *"/"* || "$raw" == *"\\"* || "$raw" == *".."* || "$raw" == "." || "$raw" == ".." ]]; then
        set_last_error "Invalid playlist name. Avoid slashes or '..'."
        return 1
    fi

    if [[ "$raw" != *.txt ]]; then
        raw="${raw}.txt"
    fi

    printf '%s' "$raw"
    return 0
}

# Resolves a filename or path for --file / --shuffle CLI options and UI
resolve_playlist_path() {
    local input="$1"
    clear_last_error

    if [[ -z "$input" ]]; then
        set_last_error "No playlist file specified."
        return 1
    fi

    # Expand leading ~/
    if [[ "$input" == "~/"* ]]; then
        input="${HOME}/${input#\~/}"
    fi

    if [[ "$input" == *"/"* ]]; then
        if [[ -f "$input" && -r "$input" ]]; then
            printf '%s' "$input"
            return 0
        fi
        set_last_error "Playlist file not found: $input"
        return 1
    fi

    if [[ -f "$input" && -r "$input" ]]; then
        printf '%s' "$input"
        return 0
    fi

    if [[ -f "${PLAYLIST_DIR}/${input}" && -r "${PLAYLIST_DIR}/${input}" ]]; then
        printf '%s' "${PLAYLIST_DIR}/${input}"
        return 0
    fi

    if [[ "$input" != *.txt && -f "${PLAYLIST_DIR}/${input}.txt" && -r "${PLAYLIST_DIR}/${input}.txt" ]]; then
        printf '%s' "${PLAYLIST_DIR}/${input}.txt"
        return 0
    fi

    set_last_error "Playlist \"$input\" not found in current directory or ${PLAYLIST_DIR}."
    return 1
}

list_playlists() {
    mkdir -p -- "$PLAYLIST_DIR" 2>/dev/null || return 1
    find "$PLAYLIST_DIR" -maxdepth 1 -type f -name '*.txt' 2>/dev/null | LC_ALL=C sort
}

count_playlist_songs() {
    local file="$1"
    local count=0
    local line trimmed
    [[ -f "$file" ]] || { printf '0'; return; }

    while IFS= read -r line || [[ -n "$line" ]]; do
        trimmed=$(trim_ws "$line")
        [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
        (( count++ ))
    done < "$file"

    printf '%d' "$count"
}

# Outputs lines of: target<TAB>display_title
parse_playlist_entries() {
    local file="$1"
    clear_last_error

    if [[ ! -f "$file" || ! -r "$file" ]]; then
        set_last_error "Cannot read playlist file: $file"
        return 1
    fi

    local line trimmed target title
    while IFS= read -r line || [[ -n "$line" ]]; do
        trimmed=$(trim_ws "$line")
        [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue

        if [[ "$trimmed" =~ ^https?:// ]]; then
            if [[ "$trimmed" == *" # "* ]]; then
                target="${trimmed%% # *}"
                target=$(trim_ws "$target")
                title="${trimmed#* # }"
                title=$(trim_ws "$title")
                [[ -z "$title" ]] && title="$target"
            else
                target="$trimmed"
                title="$trimmed"
            fi
        else
            target="$trimmed"
            title="$trimmed"
        fi

        printf '%s\t%s\n' "$target" "$title"
    done < "$file"
    return 0
}

create_playlist_file() {
    local raw_name="$1"
    local overwrite="${2:-false}"
    local filename
    filename=$(sanitize_playlist_name "$raw_name") || return 1

    mkdir -p -- "$PLAYLIST_DIR" 2>/dev/null || {
        set_last_error "Could not create playlist directory: $PLAYLIST_DIR"
        return 1
    }

    local target_path="${PLAYLIST_DIR}/${filename}"
    if [[ -e "$target_path" && "$overwrite" != "true" ]]; then
        set_last_error "Playlist \"$filename\" already exists."
        return 2
    fi

    {
        printf '# TermMusic Playlist: %s\n' "${filename%.txt}"
        printf '# Add one song name or YouTube URL per line.\n'
    } > "$target_path" || {
        set_last_error "Failed to create playlist file: $target_path"
        return 1
    }

    printf '%s' "$target_path"
    return 0
}

rename_playlist_file() {
    local src_path="$1"
    local new_raw_name="$2"
    local overwrite="${3:-false}"
    clear_last_error

    if [[ ! -f "$src_path" ]]; then
        set_last_error "Source playlist does not exist."
        return 1
    fi

    local new_filename
    new_filename=$(sanitize_playlist_name "$new_raw_name") || return 1
    local dst_path="${PLAYLIST_DIR}/${new_filename}"

    if [[ "$src_path" == "$dst_path" ]]; then
        set_last_error "New name is identical to the current name."
        return 1
    fi

    if [[ -e "$dst_path" && "$overwrite" != "true" ]]; then
        set_last_error "A playlist named \"$new_filename\" already exists."
        return 2
    fi

    if ! mv -- "$src_path" "$dst_path"; then
        set_last_error "Failed to rename playlist."
        return 1
    fi

    printf '%s' "$dst_path"
    return 0
}

delete_playlist_file() {
    local file_path="$1"
    clear_last_error

    if [[ ! -f "$file_path" ]]; then
        set_last_error "Playlist file not found."
        return 1
    fi

    # Safety guard: only delete files inside PLAYLIST_DIR
    local real_dir real_file
    real_dir=$(readlink -f -- "$PLAYLIST_DIR")
    real_file=$(readlink -f -- "$file_path")
    if [[ "$real_file" != "$real_dir/"* ]]; then
        set_last_error "Refusing to delete file outside $PLAYLIST_DIR."
        return 1
    fi

    rm -f -- "$file_path" || {
        set_last_error "Failed to delete playlist."
        return 1
    }
    return 0
}

add_song_to_playlist_file() {
    local file_path="$1"
    local song_entry="$2"
    local optional_title="${3:-}"
    clear_last_error

    if [[ ! -f "$file_path" || ! -w "$file_path" ]]; then
        set_last_error "Playlist file is not writable: $file_path"
        return 1
    fi

    local clean_entry
    clean_entry=$(trim_ws "$song_entry")
    if [[ -z "$clean_entry" ]]; then
        set_last_error "Song entry cannot be empty."
        return 1
    fi

    # Ensure existing file ends with a newline before appending
    if [[ -s "$file_path" ]]; then
        local last_char
        last_char=$(tail -c 1 -- "$file_path" 2>/dev/null || printf '\n')
        if [[ "$last_char" != "" && "$last_char" != $'\n' ]]; then
            printf '\n' >> "$file_path"
        fi
    fi

    if is_url "$clean_entry" && [[ -n "$optional_title" ]]; then
        local clean_title
        clean_title=$(trim_ws "$optional_title")
        clean_title="${clean_title//$'\n'/ }"
        printf '%s # %s\n' "$clean_entry" "$clean_title" >> "$file_path"
    else
        printf '%s\n' "$clean_entry" >> "$file_path"
    fi
}

# Removes 1-based song index (matching parse_playlist_entries numbering), preserving comments
remove_song_from_playlist_file() {
    local file_path="$1"
    local target_index="$2"
    clear_last_error

    if [[ ! -f "$file_path" || ! -w "$file_path" ]]; then
        set_last_error "Playlist file is not writable."
        return 1
    fi

    if [[ ! "$target_index" =~ ^[0-9]+$ ]] || (( target_index < 1 )); then
        set_last_error "Invalid song number: $target_index"
        return 1
    fi

    local tmp_file
    tmp_file=$(mktemp "${RUNTIME_DIR}/pl_edit.XXXXXX") || {
        set_last_error "Could not create temporary file."
        return 1
    }

    local song_idx=0
    local removed=false
    local removed_label=""
    local line trimmed

    while IFS= read -r line || [[ -n "$line" ]]; do
        trimmed=$(trim_ws "$line")
        if [[ -z "$trimmed" || "$trimmed" == \#* ]]; then
            printf '%s\n' "$line" >> "$tmp_file"
            continue
        fi
        (( song_idx++ ))
        if (( song_idx == target_index )); then
            removed=true
            removed_label="$trimmed"
            continue
        fi
        printf '%s\n' "$line" >> "$tmp_file"
    done < "$file_path"

    if [[ "$removed" != "true" ]]; then
        rm -f -- "$tmp_file"
        set_last_error "Song #$target_index not found (playlist has $song_idx songs)."
        return 1
    fi

    mv -- "$tmp_file" "$file_path" || {
        rm -f -- "$tmp_file"
        set_last_error "Failed to update playlist file."
        return 1
    }

    printf '%s' "$removed_label"
    return 0
}
