#!/bin/bash
set -euo pipefail

role_dir=$(cd "$(dirname "$0")/.." && pwd)
install_script="$role_dir/files/install_verified_zerotier.sh"

test_root=$(mktemp -d "${TMPDIR:-/tmp}/t.XXX")
signing_home="$test_root"
mkdir "$test_root/fixtures" "$test_root/ambient"
chmod 700 "$test_root/ambient"

cleanup() {
    gpgconf --homedir "$signing_home" --kill gpg-agent || true
    rm -rf "$test_root"
}
trap cleanup EXIT

signing_gpg() {
    gpg --batch --no-tty --homedir "$signing_home" --passphrase '' "$@"
}

fingerprint_of() {
    signing_gpg --with-colons --fingerprint --list-keys "$1" | awk -F: '$1 == "fpr" { print $10; exit }'
}

generate_key() {
    local name=$1
    local primary_usage=$2
    signing_gpg --quick-generate-key "$name <$name@example.com>" default "$primary_usage" never
    local fingerprint
    fingerprint=$(fingerprint_of "$name@example.com")
    if [ "$primary_usage" = cert ]; then
        signing_gpg --quick-add-key "$fingerprint" default sign never
    fi
    signing_gpg --export "$fingerprint" >"$test_root/fixtures/$name.gpg"
    echo "$fingerprint" >"$test_root/fixtures/$name.fingerprint"
}

sign_installer() {
    local name=$1
    local output=$2
    printf '#!/bin/sh\ntouch "$MARKER_DIR/authenticated-ran"\n' >"$test_root/fixtures/payload.sh"
    {
        printf '#!/bin/sh\ntouch "$MARKER_DIR/wrapper-ran"\nexit 0\n'
        signing_gpg --local-user "$(cat "$test_root/fixtures/$name.fingerprint")" --clearsign --output - "$test_root/fixtures/payload.sh"
    } >"$output"
}

fixtures="$test_root/fixtures"
generate_key direct default
generate_key subkey cert
generate_key other default
cat "$fixtures/direct.gpg" "$fixtures/other.gpg" >"$fixtures/direct-and-other.gpg"
cat "$fixtures/subkey.gpg" "$fixtures/other.gpg" >"$fixtures/subkey-and-other.gpg"
sign_installer direct "$fixtures/signed-by-direct.sh"
sign_installer subkey "$fixtures/signed-by-subkey.sh"
sign_installer other "$fixtures/signed-by-other.sh"
sed 's/authenticated-ran/tampered-ran/' "$fixtures/signed-by-direct.sh" >"$fixtures/tampered.sh"
printf '#!/bin/sh\ntouch "$MARKER_DIR/authenticated-ran"\n' >"$fixtures/unsigned.sh"

ambient_home="$test_root/ambient"
gpg --batch --no-tty --no-autostart --homedir "$ambient_home" --import "$fixtures/other.gpg"
ambient_listing_before=$(gpg --no-autostart --homedir "$ambient_home" --with-colons --list-keys)

failures=0

installer_work_directories() {
    ls -d "${TMPDIR:-/tmp}"/tmp.* 2>/dev/null | sort || true
}

run_install() {
    local key_file=$1
    local installer_file=$2
    local fingerprint=$3
    rm -rf "$test_root/markers"
    mkdir "$test_root/markers"
    MARKER_DIR="$test_root/markers" \
        GNUPGHOME="$ambient_home" \
        ZEROTIER_GPG_URL="file://$key_file" \
        ZEROTIER_GPG_FINGERPRINT="$fingerprint" \
        ZEROTIER_INSTALLER_URL="file://$installer_file" \
        bash "$install_script" >"$test_root/output.log" 2>&1
}

expect_success() {
    local description=$1
    shift
    local work_directories_before
    work_directories_before=$(installer_work_directories)
    if run_install "$@" && [ -e "$test_root/markers/authenticated-ran" ] && [ ! -e "$test_root/markers/wrapper-ran" ] && [ "$work_directories_before" = "$(installer_work_directories)" ]; then
        echo "PASS: $description"
    else
        echo "FAIL: $description"
        cat "$test_root/output.log"
        failures=$((failures + 1))
    fi
}

expect_failure() {
    local description=$1
    shift
    local work_directories_before
    work_directories_before=$(installer_work_directories)
    if ! run_install "$@" && [ -z "$(ls -A "$test_root/markers")" ] && [ "$work_directories_before" = "$(installer_work_directories)" ]; then
        echo "PASS: $description"
    else
        echo "FAIL: $description"
        cat "$test_root/output.log"
        failures=$((failures + 1))
    fi
}

direct_fingerprint=$(cat "$fixtures/direct.fingerprint")
subkey_fingerprint=$(cat "$fixtures/subkey.fingerprint")
other_fingerprint=$(cat "$fixtures/other.fingerprint")

expect_success "installer signed directly by pinned primary key" "$fixtures/direct.gpg" "$fixtures/signed-by-direct.sh" "$direct_fingerprint"
expect_success "installer signed by signing subkey of pinned primary key" "$fixtures/subkey.gpg" "$fixtures/signed-by-subkey.sh" "$subkey_fingerprint"
expect_failure "key does not match pinned fingerprint" "$fixtures/other.gpg" "$fixtures/signed-by-direct.sh" "$direct_fingerprint"
expect_failure "additional primary key supplied" "$fixtures/direct-and-other.gpg" "$fixtures/signed-by-direct.sh" "$direct_fingerprint"
expect_failure "installer signed by other key present in ambient keyring" "$fixtures/direct.gpg" "$fixtures/signed-by-other.sh" "$direct_fingerprint"
expect_failure "installer signed by other key supplied alongside pinned key" "$fixtures/subkey-and-other.gpg" "$fixtures/signed-by-other.sh" "$subkey_fingerprint"
expect_failure "unsigned installer" "$fixtures/direct.gpg" "$fixtures/unsigned.sh" "$direct_fingerprint"
expect_failure "tampered installer" "$fixtures/direct.gpg" "$fixtures/tampered.sh" "$direct_fingerprint"
expect_failure "key download failure" "$test_root/missing.gpg" "$fixtures/signed-by-direct.sh" "$direct_fingerprint"
expect_failure "installer download failure" "$fixtures/direct.gpg" "$test_root/missing.sh" "$direct_fingerprint"

ambient_listing_after=$(gpg --no-autostart --homedir "$ambient_home" --with-colons --list-keys)
if [ "$ambient_listing_before" = "$ambient_listing_after" ]; then
    echo "PASS: ambient keyring unchanged"
else
    echo "FAIL: ambient keyring changed"
    failures=$((failures + 1))
fi

exit "$failures"
