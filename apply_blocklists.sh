#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BLOCKLISTS_DIR="$SCRIPT_DIR/blocklists"
TMP_HOSTS=$(mktemp)
TMP_ENTRIES=$(mktemp)
DEVICE_TMP="/data/local/tmp/hosts_concat_tmp"
COMMENT="# Added by AdbHostsConcat"

cleanup() { rm -f "$TMP_HOSTS" "$TMP_ENTRIES"; }
trap cleanup EXIT

if ! command -v adb &>/dev/null; then
    echo "Error: adb not found in PATH" >&2
    exit 1
fi

if ! adb devices | grep -qE "[[:alnum:]]+[[:space:]]+device$"; then
    echo "Error: No Android device connected via ADB" >&2
    exit 1
fi

echo "Pulling /etc/hosts from device..."
adb pull /etc/hosts "$TMP_HOSTS"

new_entries=()
skipped=0

for file in "$BLOCKLISTS_DIR"/*; do
    [[ -f "$file" ]] || continue
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Strip inline comments and trim whitespace
        line="${line%%#*}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" ]] && continue

        # Determine domain and entry to add
        if [[ "$line" =~ ^([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)[[:space:]]+([^[:space:]]+) ]]; then
            domain="${BASH_REMATCH[2]}"
            entry="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
        else
            domain="${line%% *}"
            entry="0.0.0.0 $domain"
        fi

        # Check if domain already appears as a field in any non-comment line
        if awk -v d="$domain" '
            BEGIN { found=0 }
            !/^[[:space:]]*#/ { for (i=1; i<=NF; i++) if ($i == d) { found=1; exit } }
            END { exit !found }
        ' "$TMP_HOSTS"; then
            skipped=$((skipped + 1))
            continue
        fi

        new_entries+=("$entry")

        # For bare domains (no subdomain), also add www. variant
        if [[ "$domain" =~ ^[^.]+\.[^.]+$ ]]; then
            www_domain="www.$domain"
            www_entry="0.0.0.0 $www_domain"
            if ! awk -v d="$www_domain" '
                BEGIN { found=0 }
                !/^[[:space:]]*#/ { for (i=1; i<=NF; i++) if ($i == d) { found=1; exit } }
                END { exit !found }
            ' "$TMP_HOSTS"; then
                new_entries+=("$www_entry")
            fi
        fi
    done < "$file"
done

echo "Skipped $skipped already-present entries."

if [[ ${#new_entries[@]} -eq 0 ]]; then
    echo "No new entries to add."
    exit 0
fi

printf '%s\n' "${new_entries[@]}" > "$TMP_ENTRIES"

if grep -qF "$COMMENT" "$TMP_HOSTS"; then
    # Insert new entries immediately after the existing comment line
    awk -v comment="$COMMENT" -v ef="$TMP_ENTRIES" '
        $0 == comment { print; while ((getline line < ef) > 0) print line; next }
        { print }
    ' "$TMP_HOSTS" > "${TMP_HOSTS}.new"
    mv "${TMP_HOSTS}.new" "$TMP_HOSTS"
else
    { printf '\n%s\n' "$COMMENT"; cat "$TMP_ENTRIES"; } >> "$TMP_HOSTS"
fi

echo "Adding ${#new_entries[@]} new entries to /etc/hosts..."

# Push to a temp location (no root needed for /data/local/tmp)
adb push "$TMP_HOSTS" "$DEVICE_TMP"

# Try adb root first; fall back to su if the build disallows it
adb_root_msg=$(adb root 2>&1 || true)
if echo "$adb_root_msg" | grep -qiE "cannot|production|error|failed"; then
    adb shell "su -c \"cp '$DEVICE_TMP' /etc/hosts && chmod 644 /etc/hosts && rm -f '$DEVICE_TMP'\""
else
    # adbd restarted as root — wait for it to come back
    sleep 2
    adb wait-for-device
    adb shell "cp '$DEVICE_TMP' /etc/hosts && chmod 644 /etc/hosts && rm -f '$DEVICE_TMP'"
fi

echo "Done. ${#new_entries[@]} entries added."
