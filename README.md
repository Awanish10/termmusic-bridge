# TermMusic & Ubuntu ↔ Termux Bridge

A lightweight, pure-Bash terminal YouTube Music player (**TermMusic**) paired with a **bidirectional Ubuntu ↔ Android (Termux) bridge** over SSH/Tailscale — featuring background daemon playback, YouTube Auto-Radio, Sleep Timer with volume fade-out, live **Audio Handoff**, playlist sync, file drop/grab, clipboard sync, and Android device control.

---

## Highlights

### 1. TermMusic Player (`music`)
- **Interactive Terminal UI** (`music`) + **Direct CLI** (`music "song name"`, `--playlist`, `--file`, `--shuffle`)
- **Background Daemon Mode** (`music --daemon ...`, `music ctl status|pause|next|prev|vol|sleep|save|stop`)
- **Attach & Minimize/Detach UI** (`music live` / `music` auto-attaches to running playback; press `q` or `d` to detach without stopping music, and `x` or `12` to stop)
- **Auto-Radio Mix** (`music --radio "song"`) — builds a 25-track YouTube Mix queue automatically
- **Sleep Timer** (`--sleep 30m`, `music ctl sleep off`) — smoothly fades volume out before stopping
- **Offline Download** (`--save "song"`, `music ctl save`) — saves tracks as `.opus` to `~/Music/Offline/`

### 2. Bidirectional Remote Control & Audio Handoff
- **Control Phone from Laptop**: `music --phone "Kesariya"`, `music --phone live`, `music --phone pause`, `music --phone vol 70`
- **Control Laptop from Phone**: `music --laptop "Kesariya"`, `music --laptop live`, `music --laptop pause`, `music --laptop stop`
- **Spotify-Connect-Style Audio Handoff**:
  ```zsh
  music handoff phone          # Push current song (daemon or UI session) -> Phone
  music handoff phone --ui     # Push & immediately open Phone Menu UI over SSH
  music pull                   # Pull peer's active song onto THIS device (Phone <-> Laptop)
  music pull --live            # Pull peer's song & open Live Player UI here
  music --phone live           # Open phone Live Player UI over SSH ('q' to minimize/detach)
  ```

### 3. Bridge Utilities (`~/bin/`)
| Command | On Ubuntu Laptop | On Android Termux |
|---|---|---|
| `music-sync` | Sync `~/Music/Playlists/` with `phone` | Sync `~/Music/Playlists/` with `laptop` |
| `drop <file>` | Send to phone `~/storage/downloads/` | Send to laptop `~/Downloads/` |
| `grab <file>` | Pull from phone downloads → `~/Downloads/` | Pull from laptop `~/Downloads/` → phone downloads |
| `pclip` | Push/pull clipboard (`GTK` ↔ `termux-clipboard`) | Push/pull clipboard (`termux-clipboard` ↔ `GTK`) |
| `phone-ctl` | `status`, `notify`, `ring`, `torch`, `say` | — |
| `ring-phone` | Max-volume alert chime + vibrate (Find My Phone) | — |
| `notify-phone` | Send Android notification | — |

### 4. Termux Home-Screen Widgets (`~/.shortcuts/`)
Ready-to-use scripts for **Termux:Widget**: `Pause-Laptop-Music`, `Handoff-To-Phone`, `Handoff-To-Laptop`, `Sync-Playlists`.

---

## Repository Layout

```text
termmusic-bridge/
├── README.md
├── SETUP.md                     # Complete step-by-step installation & SSH guide
├── SECURITY.md                  # Privacy & security guidelines (no real IPs/secrets)
├── install.sh                   # Automated installer for Ubuntu & Termux
├── music-player/                # Core TermMusic player
│   ├── music
│   ├── config.sh
│   └── lib/
│       ├── player.sh
│       ├── playlist.sh
│       └── ui.sh
├── bridge/
│   ├── ubuntu/                  # music-sync, drop, grab, pclip, phone-ctl
│   └── termux/
│       ├── bin/                 # music-sync, drop, grab, pclip
│       └── shortcuts/           # Termux:Widget scripts
└── templates/
    ├── ssh-config.example       # Safe ~/.ssh/config template with placeholders
    └── playlists/arijit_singh.txt
```

---

## Quick Start

1. Clone and install on **both** Ubuntu and Termux:
   ```bash
   git clone https://github.com/Awanish10/termmusic-bridge.git
   cd termmusic-bridge
   chmod +x install.sh
   ./install.sh
   ```
2. Follow [SETUP.md](SETUP.md) to configure passwordless SSH (`Host phone` and `Host laptop`) using your own private/Tailscale IPs.
3. Run `music --help` to see all commands.

---

## Security & Privacy Guidelines

- **Never commit real IPs, usernames, passwords, or SSH keys.** All scripts use SSH host aliases (`phone` and `laptop`) configured strictly in your local `~/.ssh/config`.
- Always use **placeholder values** (`<PHONE_IP>`, `<LAPTOP_IP>`, `<TERMUX_USER>`, `<LAPTOP_USER>`) when sharing configs or documentation.
- Read [SECURITY.md](SECURITY.md) before publishing forks or modifications.
