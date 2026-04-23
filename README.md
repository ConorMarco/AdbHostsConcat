# AdbHostsConcat

Pushes domain blocklists to the `/etc/hosts` file on a connected Android device via ADB.

**Requires a rooted Android phone.**

## Usage

1. Add blocklist files to the `blocklists/` directory. Each line should be a domain, optionally prefixed with an IP address:
   ```
   xkcd.com
   0.0.0.0 ads.example.com
   127.0.0.1 tracker.example.com
   ```
2. Plug in your phone, enable USB debugging, and accept the "Allow USB debugging" prompt.
3. Run:
   ```bash
   ./apply_blocklists.sh
   ```

## Behaviour

- Domains without an IP are prefixed with `0.0.0.0`.
- Bare domains (e.g. `xkcd.com`) automatically get a `www.` variant added.
- Entries already present in `/etc/hosts` are skipped.
- All added entries are grouped under a `# Added by AdbHostsConcat` comment. Re-running the script adds new entries into that same section rather than creating a duplicate.
- Blank lines and comments (`#`) in blocklist files are ignored.

## Requirements

- `adb` installed and on your PATH
- A rooted Android phone with either `adb root` support or `su` available
