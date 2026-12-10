# Complete Setup Guide — TermMusic & Ubuntu ↔ Termux Bridge

Follow this guide step by step to set up **TermMusic** and the **two-way Ubuntu ↔ Android (Termux) bridge** in ~5 minutes — with zero hardcoded IPs or credentials in code.

---

## Before You Start

### 1. Choose Your Network (Tailscale Recommended)
Both devices need to reach each other over IP:
- **Option A — Tailscale (Recommended)**: Works both on home Wi-Fi and mobile data/outside networks over an encrypted VPN.
  - Install Tailscale on Ubuntu (`curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up`) and from Google Play / F-Droid on Android.
  - Find Ubuntu IP: `tailscale ip -4` → `<LAPTOP_IP>`
  - Find Android IP: open the Tailscale Android app → `<PHONE_IP>`
- **Option B — Same Local Wi-Fi**: Use each device's local LAN IP (`192.168.x.x`).

### 2. Install Android Apps (F-Droid / GitHub Releases Recommended)
Install from **F-Droid** (avoid mixing Play Store and F-Droid builds):
1. **Termux**
2. **Termux:API** *(needed for `phone-ctl`, `ring-phone`, `notify-phone`, and Android clipboard in `pclip`)*
3. **Termux:Widget** *(optional — adds home-screen 1-tap buttons from `~/.shortcuts/`)*

Inside Termux, grant storage access once so `drop`/`grab` can use Android's `Download` folder:
```bash
termux-setup-storage
```

---

## Step 1: Install on Both Devices

### On Ubuntu Laptop
```bash
git clone https://github.com/Awanish10/termmusic-bridge.git
cd termmusic-bridge
chmod +x install.sh
./install.sh
source ~/.zshrc   # or: source ~/.bashrc
```

### On Android Termux
```bash
pkg update -y && pkg install -y git
git clone https://github.com/Awanish10/termmusic-bridge.git
cd termmusic-bridge
chmod +x install.sh
./install.sh
source ~/.zshrc   # or: source ~/.bashrc
```

> **Tip**: Already have `mpv`, `yt-dlp`, `socat`, `jq`, and `rsync` installed? Run `./install.sh --skip-deps` to just copy scripts and configure `PATH`.

---

## Step 2: Enable SSH Servers

### On Android Termux (port `8022`)
Set a temporary password (needed once for pairing) and start `sshd`:
```bash
whoami        # Note this username -> <TERMUX_USER>
passwd        # Set a temporary password
termux-wake-lock && sshd
```
*(After installation, Termux `~/.zshrc` also auto-starts `sshd` whenever you open Termux.)*

### On Ubuntu Laptop (port `22`)
```bash
whoami        # Note this username -> <LAPTOP_USER>
sudo apt update && sudo apt install -y openssh-server
sudo systemctl enable --now ssh
```

---

## Step 3: Pair Both Devices (`music-pair`)

### Guided Pairing (Easiest)
1. **On Ubuntu**, run:
   ```bash
   music-pair
   ```
   Enter `<PHONE_IP>`, `<TERMUX_USER>`, and port `8022` (default). Enter the temporary Termux password once when prompted.
2. **On Termux**, run:
   ```bash
   music-pair
   ```
   Enter `<LAPTOP_IP>`, `<LAPTOP_USER>`, and port `22` (default). Enter your Ubuntu password once when prompted.

That's it! `music-pair` generates Ed25519 keys, copies them, configures `~/.ssh/config` (`Host phone` / `Host laptop`), and verifies passwordless SSH.

<details>
<summary>Prefer manual SSH setup? Click to expand</summary>

1. Generate keys on each device: `ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519`
2. Copy keys:
   - Ubuntu → Termux: `ssh-copy-id -p 8022 <TERMUX_USER>@<PHONE_IP>`
   - Termux → Ubuntu: `ssh-copy-id -p 22 <LAPTOP_USER>@<LAPTOP_IP>`
3. Copy the matching block from `templates/ssh-config.example` into `~/.ssh/config` on each device, replacing placeholders (`<PHONE_IP>`, `<LAPTOP_IP>`, `<TERMUX_USER>`, `<LAPTOP_USER>`), then run `chmod 600 ~/.ssh/config`.
4. Test: `ssh -o BatchMode=yes phone "echo OK"` (Ubuntu) and `ssh -o BatchMode=yes laptop "echo OK"` (Termux).

</details>

---

## Step 4: How to Use Everything

### Play & Control Music Locally
```zsh
music                                  # Interactive Menu (auto-attaches if playing)
music "Arijit Singh Kesariya"          # Search & play with Live UI
music --radio "Kesariya"               # Play 25-track YouTube Auto-Radio Mix
music --daemon --radio "Lofi" --sleep 30m
music --save "Kesariya"                # Download .opus into ~/Music/Offline/
music live                             # Open Live Player UI for background song
```

**Live Player Keys (`music live` / `music "song"`):**
- `Space` / `p` — Pause / Resume
- `n` / `b` — Next / Previous track
- `+` / `-` — Volume Up / Down
- `m` — Mute / Unmute
- `s` — Shuffle queue
- **`q`** (or `d`) — **Detach / Minimize** (keeps music playing in background!)
- **`x`** — **Stop & Quit**

**Main Menu Keys (`music`):**
- `1–11` — Search, YouTube playlists, Local playlists, Shuffle, Volume, etc.
- `l` — Open Live Player
- `h` — Smart Handoff (pushes to peer if playing locally, or pulls from peer if idle!)
- **`q`** / **`d`** — **Detach** (keeps music playing in background)
- **`12`** — **Stop & Exit**

### Push, Pull & Remote Control Between Devices
```zsh
# From Ubuntu Laptop:
music --phone "Kesariya"               # Start song on phone speaker
music --phone live                     # Open phone Live Player UI over SSH
music --phone pause | next | vol 70 | stop
music push                             # Push laptop's active song -> phone
music push --ui                        # Push & immediately open Phone Menu UI
music pull                             # Pull phone's active song -> laptop
music pull --live                      # Pull & open Laptop Live UI

# From Android Termux:
music --laptop "Kesariya"              # Start song on laptop speaker
music --laptop live                    # Open laptop Live Player UI over SSH
music --laptop pause | next | vol 60 | stop
music push                             # Push phone's active song -> laptop
music pull --live                      # Pull laptop's active song -> phone & show Live UI
```

### Sync, Files, Clipboard & Android Control
```zsh
music-sync                             # Two-way newest playlist sync
drop file.pdf                          # Send to peer's Downloads
grab photo.jpg                         # Pull from peer's Downloads
pclip "copy this on peer"              # Push text to peer clipboard
pclip                                  # Pull peer clipboard locally

# Ubuntu -> Android Phone (requires Termux:API app):
phone-ctl status                       # Battery %, charging, Wi-Fi, Tailscale IP
notify-phone "Done" "Build finished!"  # Send Android notification
ring-phone 5                           # Ring & vibrate phone at max media volume
phone-ctl torch on                     # Flashlight on/off
```

---

## Privacy & Security Rules

1. **Never commit real IPs, usernames, passwords, or private keys** to Git.
2. Keep real addresses only inside your local `~/.ssh/config` (`Host phone` / `Host laptop`).
3. If you use custom SSH alias names, set:
   ```bash
   export MUSIC_PHONE_HOST="my-phone"
   export MUSIC_LAPTOP_HOST="my-laptop"
   ```
4. See [SECURITY.md](SECURITY.md) for full guidelines and a pre-commit leak-check command.

---

## Troubleshooting

- **`mpv: cannot link executable / libavcodec.so.* not found` on Termux**: Run `pkg upgrade -y` so `ffmpeg` and `mpv` shared libraries match.
- **`Cannot reach "phone"` / `Connection refused` on port `8022`**: Android may have stopped background Termux `sshd`. Open Termux and run `termux-wake-lock && sshd`.
- **`termux-battery-status` or `pclip` hangs on Termux**: Make sure the **Termux:API** app from F-Droid is installed and battery optimization is set to Unrestricted for both Termux and Termux:API.
- **No sound when using `music --laptop` from Termux**: Ensure your Ubuntu desktop session is logged in (so PipeWire/PulseAudio user runtime exists at `/run/user/$(id -u)`).
