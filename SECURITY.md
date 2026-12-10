# Security & Privacy Guidelines

Follow these guidelines whenever using, customizing, or sharing this repository:

## 1. Never Commit Real IPs, Usernames, or Credentials
- **No Real IP Addresses**: Never hardcode LAN (`192.168.x.x`, `10.x.x.x`) or Tailscale/VPN (`100.x.x.x`) IPs in scripts, docs, or commits. Always keep real IPs inside your local `~/.ssh/config` (outside the repository) and use placeholders like `<PHONE_IP>` or `<LAPTOP_IP>` in any documentation or templates.
- **No Usernames or Passwords**: Never commit your Termux UID (e.g., `u0_aXXX`), Linux username, SSH passwords, or API tokens.
- **Use SSH Host Aliases**: All scripts default to SSH host aliases (`phone` and `laptop`, overridable via `MUSIC_PHONE_HOST` and `MUSIC_LAPTOP_HOST` environment variables) so no network addresses live in code.

## 2. SSH Key Authentication Only
- Generate dedicated Ed25519 keypairs (`ssh-keygen -t ed25519`) on each device and copy public keys (`~/.ssh/id_ed25519.pub`) to the peer's `~/.ssh/authorized_keys` (`chmod 600`).
- Keep `~/.ssh` permissions strict (`chmod 700 ~/.ssh`, `chmod 600 ~/.ssh/config ~/.ssh/id_ed25519 ~/.ssh/authorized_keys`).
- After verifying key-based login, consider disabling SSH password authentication (`PasswordAuthentication no` in `sshd_config`) if you only connect with keys.

## 3. Network & VPN Isolation
- Prefer running SSH over a private mesh VPN (such as **Tailscale** or **WireGuard**) or trusted local Wi-Fi rather than exposing SSH ports (`22` / `8022`) to the public internet.

## 4. Before Pushing Any Changes
Run a quick scan before `git commit` to ensure no private data slipped in:
```bash
grep -rnE '([0-9]{1,3}\.){3}[0-9]{1,3}|u0_a[0-9]+|BEGIN (OPENSSH|RSA) PRIVATE KEY' .
```
