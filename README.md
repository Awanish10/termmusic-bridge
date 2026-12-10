# TermMusic & Ubuntu ↔ Termux Bridge

A lightweight, pure-Bash **Terminal YouTube Music Player** (`TermMusic`) combined with a **two-way Ubuntu ↔ Android (Termux) bridge** — listen in the background, generate instant YouTube Radio mixes, hand off live playback seamlessly between your laptop and phone, sync playlists, transfer files, share clipboards, and ring/control your phone from your terminal.

---

## What It Does

```text
  [ Ubuntu Laptop ]  <==== Tailscale / Wi-Fi (Passwordless SSH) ====>  [ Android Termux ]
     music / mpv                                                          music / mpv
         |                                                                    |
         +----  music push / music pull (Live Song + Queue + Timestamp) ------+
         +----  music --phone ...  /  music --laptop ... (Remote Control) ----+
         +----  music-sync  /  drop  /  grab  /  pclip  /  phone-ctl  --------+
```

### TermMusic Player (`music`)
- **Interactive TUI + Direct CLI**: Search & play YouTube songs, playlists, or local `.txt` playlists (`~/Music/Playlists/`).
- **Minimize / Detach Without Stopping**: Press **`q`** (or `d`) anytime to minimize the UI while music keeps playing in the background. Reopen anytime with **`music live`** or **`music`**. Press **`x`** (live view) or **`12`** (menu) to stop.
- **Auto-Radio (`--radio`)**: Builds a 25-track YouTube Mix queue from any song name or URL.
- **Sleep Timer (`--sleep 30m`)**: Smoothly fades out volume and stops playback automatically.
- **Offline Save (`--save`)**: Downloads tracks as `.opus` to `~/Music/Offline/`.

### Bidirectional Audio Handoff (`push` / `pull`)
- **Push to other device**: `music push` (or `music handoff phone` / `music handoff laptop`) sends your currently playing song, full queue, volume, and exact timestamp (`mm:ss`) to the other device.
- **Pull onto this device**: `music pull` (or `music pull --live`) grabs whatever is playing on the other device and resumes it right here.
- **Smart `[h]` key in Menu UI**: Automatically pushes if playing locally, or pulls from the peer if local player is idle!

### Bridge Utilities (`~/bin/`)
| Tool | What it does |
|---|---|
| `music-pair` | Interactive 1-minute wizard to pair Ubuntu & Termux over passwordless SSH |
| `music-sync` | Two-way newest-file sync for `~/Music/Playlists/` (`sync`, `push`, `pull`) |
| `drop <file>` | Send files/folders straight to the other device's Downloads |
| `grab <file>` | Pull files from the other device's Downloads into your Downloads |
| `pclip` | Two-way clipboard sync (`GTK` on Ubuntu ↔ `termux-clipboard` on Android) |
| `phone-ctl` / `ring-phone` / `notify-phone` | Check phone battery/Wi-Fi, send notifications, toggle flashlight, TTS, or ring your phone at max volume |

---

## 3-Step Quick Start

### 1. Install on **both** Ubuntu & Termux
```bash
git clone https://github.com/Awanish10/termmusic-bridge.git
cd termmusic-bridge
chmod +x install.sh
./install.sh
source ~/.zshrc   # or ~/.bashrc
```

### 2. Pair Devices (`music-pair`)
Make sure `sshd` is running on both devices (see [SETUP.md](SETUP.md)), then run on each device:
```bash
music-pair
```
It generates an Ed25519 key, copies it cleanly, writes your local `~/.ssh/config` (`Host phone` / `Host laptop`), and verifies passwordless SSH.

### 3. Start Listening!
```zsh
music                                  # Interactive Menu (auto-attaches if playing)
music "Kesariya Arijit Singh"          # Play & show Live UI ('q' detaches, 'x' stops)
music --radio "Lofi Hindi" --sleep 30m # 25-track Radio + 30-min fade-out sleep timer
music live                             # Reattach Live Player UI to running playback
music push --ui                        # Move song to peer & open UI there
music pull --live                      # Pull peer's song here & open Live UI
```

---

## Essential Commands Cheat-Sheet

| Goal | Run on Ubuntu Laptop | Run on Android Termux |
|---|---|---|
| Play on **this** device | `music "song"` / `music --radio "song"` | `music "song"` / `music --radio "song"` |
| Open / Reattach Live UI | `music live` (`q` = minimize, `x` = stop) | `music live` (`q` = minimize, `x` = stop) |
| Play on **other** device | `music --phone "song"` | `music --laptop "song"` |
| Open **other** device's Live UI | `music --phone live` | `music --laptop live` |
| **Push** current song → peer | `music push` (or `music handoff phone`) | `music push` (or `music handoff laptop`) |
| **Pull** peer's song → here | `music pull` (or `music pull --live`) | `music pull` (or `music pull --live`) |
| Playback controls (peer) | `music --phone pause \| next \| vol 70 \| stop` | `music --laptop pause \| next \| vol 60 \| stop` |
| Sync playlists | `music-sync` | `music-sync` |
| Send / Receive files | `drop file.pdf` / `grab photo.jpg` | `drop photo.jpg` / `grab file.pdf` |
| Clipboard sync | `pclip "text"` / `pclip` | `pclip "text"` / `pclip` |
| Find / Check phone | `phone-ctl status` / `ring-phone` / `notify-phone "Hi"` | — |

---

## Repository Structure

```text
termmusic-bridge/
├── README.md
├── SETUP.md                 # Beginner-friendly step-by-step setup & troubleshooting
├── SECURITY.md              # Privacy & security rules (never commit real IPs/keys)
├── install.sh               # Auto-installer for Ubuntu & Termux (--skip-deps, --pair)
├── music-player/            # Core TermMusic player (music, config.sh, lib/*.sh)
├── bridge/
│   ├── common/              # OS-aware tools: music-pair, music-sync, drop, grab
│   ├── ubuntu/              # Ubuntu-specific: pclip (GTK), phone-ctl
│   └── termux/              # Termux-specific: pclip (Termux:API) + ~/.shortcuts/ widgets
└── templates/
    ├── ssh-config.example   # Reference SSH config with placeholders only
    └── playlists/           # Sample playlist
```

---

## Security & Privacy

- **Zero hardcoded IPs, usernames, or passwords** anywhere in this repository.
- Your real device IPs and usernames live **only** in your local `~/.ssh/config`.
- Always use placeholders (`<PHONE_IP>`, `<LAPTOP_IP>`, `<USER>`) if sharing configs or screenshots. See [SECURITY.md](SECURITY.md).
