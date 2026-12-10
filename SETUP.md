# Setup Guide — TermMusic & Bidirectional Ubuntu ↔ Termux Bridge

This guide walks you through setting up **TermMusic** and the **Ubuntu ↔ Termux Bridge** on both your laptop and Android phone without hardcoding any real IP addresses, usernames, or passwords.

---

## Security & Privacy First (Important)

- **Do NOT put your real IP addresses** (LAN or Tailscale `100.x.x.x`), **usernames** (`u0_aXXX`), or **passwords** into any repository files, scripts, or Git commits.
- All bridge commands reference the SSH aliases `phone` and `laptop` defined only in your local `~/.ssh/config` (which stays outside Git).
- You can override host aliases anytime with environment variables:
  ```bash
  export MUSIC_PHONE_HOST="my-phone-alias"
  export MUSIC_LAPTOP_HOST="my-laptop-alias"
  ```
- See [SECURITY.md](SECURITY.md) for a pre-commit privacy checklist.

---

## Prerequisites

### 1. Networking (Recommended: Tailscale)
Install **Tailscale** on both Ubuntu and Android so both devices can reach each other reliably over a private encrypted mesh network (even outside home Wi-Fi), or use trusted local Wi-Fi.
- Find your Ubuntu IP: `tailscale ip -4` (or `ip -4 addr`) → `<LAPTOP_IP>`
- Find your Termux IP: `ip -4 addr` or Tailscale app on Android → `<PHONE_IP>`
- Find your Termux username: run `whoami` inside Termux → `<TERMUX_USER>` (e.g., `u0_aXXX`)
- Find your Ubuntu username: run `whoami` on Ubuntu → `<LAPTOP_USER>`

### 2. Android Apps (For Termux Side)
Install from **F-Droid** or **GitHub Releases** (avoid mismatched Play Store builds):
1. **Termux**
2. **Termux:API** *(required for `phone-ctl`, `ring-phone`, `notify-phone`, and Android clipboard in `pclip`)*
3. **Termux:Widget** *(optional, for home-screen one-tap shortcuts in `~/.shortcuts/`)*

Grant Termux storage permission once inside Termux:
```bash
termux-setup-storage
```

---

## Step 1: Install Code & Dependencies on Both Devices

Run on **Ubuntu**:
```bash
git clone https://github.com/Awanish10/termmusic-bridge.git
cd termmusic-bridge
chmod +x install.sh
./install.sh
source ~/.zshrc   # or ~/.bashrc
```

Run on **Termux (Android)**:
```bash
pkg install -y git
git clone https://github.com/Awanish10/termmusic-bridge.git
cd termmusic-bridge
chmod +x install.sh
./install.sh
source ~/.zshrc
```

> **Note for Termux `mpv` / `ffmpeg`**: `install.sh` runs `pkg upgrade -y` first so shared library versions (`libavcodec`, `libplacebo`) stay matched with `mpv`.

---

## Step 2: Enable SSH Server on Both Devices

### On Termux (port `8022`)
1. Set a temporary Termux password (only needed for the first key copy):
   ```bash
   passwd
   ```
2. Start the SSH daemon:
   ```bash
   termux-wake-lock && sshd
   ```
   *(Note: `install.sh` also adds an auto-`sshd` guard to Termux `~/.zshrc` so opening Termux starts `sshd` automatically.)*

### On Ubuntu (port `22`)
```bash
sudo apt update && sudo apt install -y openssh-server
sudo systemctl enable --now ssh
```

---

## Step 3: Configure Passwordless SSH (`phone` ↔ `laptop`)

### A. Ubuntu → Termux (`Host phone`)
On **Ubuntu**:
1. Generate an Ed25519 key if you don't already have one:
   ```bash
   ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
   ```
2. Copy your public key to Termux:
   ```bash
   ssh-copy-id -p 8022 <TERMUX_USER>@<PHONE_IP>
   ```
3. Add `Host phone` to Ubuntu `~/.ssh/config` (see `templates/ssh-config.example`):
   ```sshconfig
   Host phone
       HostName <PHONE_IP>
       Port 8022
       User <TERMUX_USER>
       IdentityFile ~/.ssh/id_ed25519
       IdentitiesOnly yes
       ControlMaster auto
       ControlPath ~/.ssh/cm-%r@%h:%p
       ControlPersist 60
       ServerAliveInterval 30
   ```
   Set permissions and test:
   ```bash
   chmod 600 ~/.ssh/config
   ssh -o BatchMode=yes phone "echo UBUNTU_TO_PHONE_OK"
   ```

### B. Termux → Ubuntu (`Host laptop`)
On **Termux**:
1. Generate an Ed25519 key:
   ```bash
   ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
   ```
2. Copy your public key to Ubuntu:
   ```bash
   ssh-copy-id -p 22 <LAPTOP_USER>@<LAPTOP_IP>
   ```
3. Add `Host laptop` to Termux `~/.ssh/config`:
   ```sshconfig
   Host laptop
       HostName <LAPTOP_IP>
       Port 22
       User <LAPTOP_USER>
       IdentityFile ~/.ssh/id_ed25519
       IdentitiesOnly yes
       ControlMaster auto
       ControlPath ~/.ssh/cm-%r@%h:%p
       ControlPersist 60
       ServerAliveInterval 30
   ```
   Set permissions and test:
   ```bash
   chmod 600 ~/.ssh/config
   ssh -o BatchMode=yes laptop "echo PHONE_TO_LAPTOP_OK"
   ```

---

## Step 4: Usage Cheatsheet

### Local Playback & Features
```zsh
music                                    # Interactive TUI (auto-attaches; 'q'/'d' to detach, '12' to stop)
music live                               # Attach Live Player UI ('q' to detach, 'x' to stop)
music "Arijit Singh Kesariya"            # Search & play
music --daemon "Kesariya"                # Background playback
music --radio "Kesariya"                 # 25-track YouTube Mix queue
music --daemon --radio "Lofi" --sleep 30m
music --save "Kesariya"                  # Save .opus to ~/Music/Offline/
music ctl status | pause | next | prev | vol 70 | sleep off | stop
```

### Remote Control & Audio Handoff
```zsh
# From Ubuntu -> Phone
music --phone "Kesariya"
music --phone live                       # Open phone Live Player UI ('q' to detach)
music --phone                            # Open phone Menu UI ('d' to detach)
music --phone status | pause | next | vol +10 | stop
music handoff phone                      # Push laptop song -> phone
music handoff phone --ui                 # Push + open Phone Menu UI over SSH
music pull                               # Pull phone's playing song onto laptop
music pull --live                        # Pull phone's song + open Laptop Live UI

# From Termux -> Laptop
music --laptop "Kesariya"
music --laptop live                      # Open laptop Live Player UI ('q' to detach)
music --laptop                           # Open laptop Menu UI ('d' to detach)
music --laptop status | pause | next | vol 60 | stop
music handoff laptop                     # Push phone song -> laptop
music pull                               # Pull laptop's playing song onto phone
music pull --live                        # Pull laptop's song + open Phone Live UI
```

### Sync, File Transfer, Clipboard & Phone Control
```zsh
music-sync                               # Two-way newest playlist sync
drop file.pdf                            # Send file to peer Downloads
grab file.pdf                            # Pull file from peer Downloads
pclip "hello"                            # Push text to peer clipboard
pclip                                    # Pull peer clipboard locally

# Ubuntu -> Phone via Termux:API
phone-ctl status                         # Battery, charging, Wi-Fi, Tailscale
notify-phone "Build" "Finished!"         # Send Android notification
ring-phone 5                             # Find My Phone (max volume chime + vibrate)
phone-ctl torch on                       # Flashlight on/off
```

---

## Troubleshooting

- **`mpv: cannot link executable / libavcodec.so.* not found` on Termux**: Run `pkg upgrade -y` so `ffmpeg` and `mpv` libraries match.
- **`Connection refused` on port `8022`**: Android killed background Termux `sshd`. Open Termux and run `termux-wake-lock && sshd`.
- **`termux-battery-status` / `pclip` hangs on Termux**: Ensure the **Termux:API** Android app is installed and exempted from Android battery optimization.
- **No sound when using `music --laptop` from Termux**: Ensure your Ubuntu desktop session is logged in (PipeWire/PulseAudio user socket at `/run/user/$(id -u)`).
