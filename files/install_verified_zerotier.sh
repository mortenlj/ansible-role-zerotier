#!/bin/bash
set -euo pipefail

: "${ZEROTIER_GPG_URL:?}"
: "${ZEROTIER_GPG_FINGERPRINT:?}"
installer_url="${ZEROTIER_INSTALLER_URL:-https://install.zerotier.com/}"

pinned_fingerprint=$(printf '%s' "$ZEROTIER_GPG_FINGERPRINT" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
chmod 700 "$work_dir"

run_gpg() {
    gpg --batch --no-tty --no-autostart --homedir "$work_dir" "$@"
}

curl -fsSL -o "$work_dir/key.gpg" "$ZEROTIER_GPG_URL"
curl -fsSL -o "$work_dir/installer.download" "$installer_url"

run_gpg --import "$work_dir/key.gpg"

primary_fingerprints=$(run_gpg --with-colons --fingerprint --list-keys | awk -F: '
    $1 == "pub" { expect_primary = 1; next }
    $1 == "sub" { expect_primary = 0 }
    $1 == "fpr" && expect_primary { print toupper($10); expect_primary = 0 }
')

if [ "$primary_fingerprints" != "$pinned_fingerprint" ]; then
    echo "Downloaded key does not consist of exactly the pinned primary key $pinned_fingerprint" >&2
    exit 1
fi

run_gpg --status-file "$work_dir/status" --output "$work_dir/installer.sh" --decrypt "$work_dir/installer.download"

if ! awk -v pinned="$pinned_fingerprint" '
    $1 == "[GNUPG:]" && $2 == "VALIDSIG" && toupper($12) == pinned { found = 1 }
    END { exit !found }
' "$work_dir/status"; then
    echo "Installer is not signed by the pinned key $pinned_fingerprint" >&2
    exit 1
fi

bash "$work_dir/installer.sh"
