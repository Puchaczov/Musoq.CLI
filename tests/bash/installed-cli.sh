#!/usr/bin/env bash
# Run as root inside a disposable x64 Linux container with trusted local archives.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
candidate=$(realpath "$1")
legacy=$(realpath "$2")
version=$(unzip -p "$candidate" musoq.pair.json | jq -er .version)
export MUSOQ_INSTALLER_SOURCE_ONLY=1 MUSOQ_REMOVER_SOURCE_ONLY=1
# shellcheck source=/dev/null
source "$repo/scripts/bash/install.sh"
[[ $EUID == 0 && $(uname -s) == Linux && $(get_arch) == x64 ]]
work=$(mktemp -d "/tmp/musoq install.XXXXXXXX")
INSTALL_DIR="$work/Musoq"
export MUSOQ_EXE="$INSTALL_DIR/Musoq"
mkdir "$work/bin"
# The sourced installer calls this override before the remover is sourced.
# shellcheck disable=SC2317
managed_symlink_paths() { printf '%s\n' "$work/bin/Musoq" "$work/bin/musoq"; }
check_dependencies() { return 0; }
curl() { cp -- "$archive" "${!#}"; }
fetch_release_by_version() { echo "$fixture"; }

payload() {
  archive=$1
  fixture=$(jq -n --arg name "$(get_platform_asset_name)" --arg version "$2" \
    --arg digest "sha256:$(calculate_sha256 "$archive")" --argjson size "$(stat -c %s "$archive")" \
    '{tag_name:$version,assets:[{name:$name,size:$size,digest:$digest,browser_download_url:"https://fixture.invalid"}]}')
  install_release "$fixture" "$2"
  if musoq_is_running; then fail "Previous server still running"; return 1; fi
  [[ -x "$work/bin/musoq" ]]
}

probe() { python3 "$repo/tests/installed-runtime.py" "$INSTALL_DIR" "$1" "$2"; }
payload "$legacy" 0.40.5
probe 0.40.5 running
payload "$candidate" "$version"
probe "$version" stopped
touch "$INSTALL_DIR/healthy"
main --version "$version"
[[ -f "$INSTALL_DIR/healthy" ]]
chmod 644 "$INSTALL_DIR/Musoq.Host"
main --version "$version"
[[ -x "$INSTALL_DIR/Musoq.Host" && ! -e "$INSTALL_DIR/healthy" ]]
probe "$version" running
payload "$legacy" 0.40.5
[[ ! -e "$INSTALL_DIR/Musoq.Host" ]]
probe 0.40.5 stopped
payload "$candidate" "$version"
probe "$version" running

# shellcheck source=/dev/null
source "$repo/scripts/bash/remove.sh"
INSTALL_DIR="$work/Musoq"
export MUSOQ_EXE="$INSTALL_DIR/Musoq"
export LEGACY_PROFILE_PATH="$work/legacy"
managed_symlink_paths() { printf '%s\n' "$work/bin/Musoq" "$work/bin/musoq"; }
remove_installation
[[ ! -e "$INSTALL_DIR" ]]
rmdir "$work/bin" "$work"
echo 'PASS installed Bash lifecycle'
