#!/usr/bin/env bash
# ==============================================================================
# install.sh — One-command installer for TermMusic & Ubuntu <-> Termux Bridge
# ==============================================================================
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
IS_TERMUX=false
if [[ -n "${TERMUX_VERSION:-}" || -d "/data/data/com.termux" ]]; then
    IS_TERMUX=true
fi

log_info() { printf '\033[36m[INFO]\033[0m %s\n' "$1"; }
log_ok()   { printf '\033[32m[OK]\033[0m   %s\n' "$1"; }
log_warn() { printf '\033[33m[WARN]\033[0m %s\n' "$1"; }

install_dependencies() {
    if [[ "$IS_TERMUX" == "true" ]]; then
        log_info "Detected Termux. Installing packages via pkg & pip..."
        pkg update -y
        pkg upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" || true
        pkg install -y mpv ffmpeg socat jq ncurses-utils rsync openssh termux-api
        pip install --upgrade yt-dlp
    else
        log_info "Detected Linux/Ubuntu. Installing packages..."
        if command -v apt-get >/dev/null 2>&1; then
            sudo apt-get update
            sudo apt-get install -y mpv ffmpeg socat jq rsync openssh-client
            if command -v pipx >/dev/null 2>&1; then
                pipx install yt-dlp || pipx upgrade yt-dlp || true
            elif command -v pip3 >/dev/null 2>&1; then
                pip3 install --user --upgrade yt-dlp
            else
                sudo apt-get install -y yt-dlp
            fi
        else
            log_warn "Non-apt distro detected. Ensure mpv, yt-dlp, socat, jq, and rsync are installed."
        fi
    fi
}

install_music_player() {
    log_info "Installing TermMusic to ~/music-player ..."
    mkdir -p -- "$HOME/music-player/lib" "$HOME/bin" "$HOME/Music/Playlists"
    cp -f -- "$REPO_DIR/music-player/music" "$HOME/music-player/music"
    cp -f -- "$REPO_DIR/music-player/config.sh" "$HOME/music-player/config.sh"
    cp -f -- "$REPO_DIR/music-player/lib/"*.sh "$HOME/music-player/lib/"
    chmod +x "$HOME/music-player/music" "$HOME/music-player/config.sh" "$HOME/music-player/lib/"*.sh
    ln -sf "$HOME/music-player/music" "$HOME/bin/music"

    if [[ -z "$(ls -A "$HOME/Music/Playlists" 2>/dev/null)" && -d "$REPO_DIR/templates/playlists" ]]; then
        cp -n -- "$REPO_DIR/templates/playlists/"*.txt "$HOME/Music/Playlists/" 2>/dev/null || true
    fi
}

install_bridge_tools() {
    mkdir -p -- "$HOME/bin"
    log_info "Installing shared bridge utilities (music-pair, music-sync, drop, grab)..."
    cp -f -- "$REPO_DIR/bridge/common/"* "$HOME/bin/"
    chmod +x "$HOME/bin/music-pair" "$HOME/bin/music-sync" "$HOME/bin/drop" "$HOME/bin/grab"

    if [[ "$IS_TERMUX" == "true" ]]; then
        log_info "Installing Termux clipboard & Termux:Widget shortcuts..."
        cp -f -- "$REPO_DIR/bridge/termux/bin/"* "$HOME/bin/"
        chmod +x "$HOME/bin/pclip"
        mkdir -p -- "$HOME/.shortcuts"
        cp -f -- "$REPO_DIR/bridge/termux/shortcuts/"* "$HOME/.shortcuts/"
        chmod +x "$HOME/.shortcuts/"*
    else
        log_info "Installing Ubuntu clipboard & phone-ctl utilities..."
        cp -f -- "$REPO_DIR/bridge/ubuntu/"* "$HOME/bin/"
        chmod +x "$HOME/bin/pclip" "$HOME/bin/phone-ctl"
        ln -sf "$HOME/bin/phone-ctl" "$HOME/bin/ring-phone"
        ln -sf "$HOME/bin/phone-ctl" "$HOME/bin/notify-phone"
    fi
}

configure_shell() {
    local rc_file="$HOME/.zshrc"
    [[ -f "$rc_file" ]] || rc_file="$HOME/.bashrc"
    touch -- "$rc_file"

    if ! grep -qE '(\$HOME|\$\{HOME\}|~)/bin' "$rc_file"; then
        printf '\n# TermMusic & Bridge Tools\nexport PATH="$HOME/bin:$PATH"\n' >> "$rc_file"
        log_ok "Added ~/bin to PATH in $rc_file"
    fi

    if [[ "$IS_TERMUX" == "true" && -f "$HOME/.zshrc" ]]; then
        if ! grep -q "Auto-start sshd" "$HOME/.zshrc"; then
            cat >> "$HOME/.zshrc" <<'EOF'

# Auto-start sshd when opening interactive local Termux session
if [[ -o interactive ]] && [[ -z "${SSH_CONNECTION:-}" ]] && command -v sshd >/dev/null 2>&1; then
    pgrep -x sshd >/dev/null 2>&1 || sshd
fi
EOF
            log_ok "Configured auto-sshd in ~/.zshrc"
        fi
    fi
}

SKIP_DEPS=false
RUN_PAIR=false
for arg in "$@"; do
    case "$arg" in
        --skip-deps) SKIP_DEPS=true ;;
        --pair)      RUN_PAIR=true ;;
        -h|--help)
            cat <<EOF
Usage: ./install.sh [--skip-deps] [--pair]

  --skip-deps   Skip apt/pkg package installation (copy scripts & configure PATH only)
  --pair        Launch the interactive "music-pair" SSH setup wizard after installing
EOF
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$arg" >&2
            exit 1
            ;;
    esac
done

[[ "$SKIP_DEPS" == "true" ]] || install_dependencies
install_music_player
install_bridge_tools
configure_shell

log_ok "Installation complete!"
if [[ "$RUN_PAIR" == "true" ]]; then
    exec "$HOME/bin/music-pair"
fi

printf '\n\033[1mNext steps:\033[0m\n'
printf '  1. Reload your shell:  source ~/.zshrc   (or ~/.bashrc)\n'
printf '  2. Test local player:  music "Arijit Singh Kesariya"\n'
printf '  3. Pair your devices:  music-pair        (sets up passwordless SSH safely)\n'
printf '  4. Full guide:         see SETUP.md\n'
