#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

template="$ROOT/default/snapper/root"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

export HOME="$test_tmp/user" XDG_CONFIG_HOME="$test_tmp/user/config" XDG_DATA_HOME="$test_tmp/user/data"
export XDG_STATE_HOME="$test_tmp/user/state" XDG_CACHE_HOME="$test_tmp/user/cache" XDG_RUNTIME_DIR="$test_tmp/user/runtime"

fake_bin="$test_tmp/bin"
mkdir -p "$fake_bin"

cat >"$fake_bin/snapper" <<'STUB'
#!/bin/bash
printf 'snapper %s\n' "$*" >>"$TEST_LOG"
STUB
chmod +x "$fake_bin/snapper"

cat >"$fake_bin/systemctl" <<'STUB'
#!/bin/bash
printf 'systemctl %s\n' "$*" >>"$TEST_LOG"
STUB
chmod +x "$fake_bin/systemctl"

cat >"$fake_bin/omarchy-boot-backend" <<'STUB'
#!/bin/bash
echo "${BOOT_BACKEND:-limine}"
STUB
chmod +x "$fake_bin/omarchy-boot-backend"

configure() {
  TEST_LOG="$test_tmp/calls.log" \
  PATH="$fake_bin:$PATH" \
  OMARCHY_SNAPPER_CONFIGURE_TEST=1 \
  OMARCHY_PATH="$ROOT" \
  OMARCHY_SNAPPER_CONFIG_PATH="$test_tmp/etc/snapper/configs/root" \
  OMARCHY_SNAPPER_CONF_PATH="$test_tmp/etc/conf.d/snapper" \
    bash -euo pipefail "$ROOT/install/config/snapper.sh" >/dev/null
}

configure

cmp -s "$template" "$test_tmp/etc/snapper/configs/root" || fail "snapshot configure installs the Omarchy Snapper template"
grep -Fx 'SNAPPER_CONFIGS="root"' "$test_tmp/etc/conf.d/snapper" >/dev/null || fail "snapshot configure writes /etc/conf.d/snapper"
grep -Fx 'systemctl disable --now snapper-timeline.timer' "$test_tmp/calls.log" >/dev/null || fail "snapshot configure disables timeline snapshots"
grep -Fx 'systemctl enable --now snapper-cleanup.timer limine-snapper-sync.service' "$test_tmp/calls.log" >/dev/null || fail "snapshot configure enables cleanup and Limine snapshot sync"
pass "snapshot configure normalizes Snapper policy and services"

for backend in systemd-boot none; do
  : >"$test_tmp/calls.log"
  BOOT_BACKEND=$backend configure
  grep -Fxq 'systemctl enable --now snapper-cleanup.timer' "$test_tmp/calls.log" ||
    fail "with backend $backend, snapshot configure enables cleanup without Limine snapshot sync" "$(cat "$test_tmp/calls.log")"
  pass "with backend $backend, Limine snapshot sync stays off"
done

# An old home config, as someone who declined dropping home snapshots has,
# stays off Omarchy's list; the one omarchy-history-setup recorded stays on it.
printf 'TIMELINE_CREATE="yes"\n' >"$test_tmp/etc/snapper/configs/home"
: >"$test_tmp/calls.log"
configure
grep -Fx 'SNAPPER_CONFIGS="root"' "$test_tmp/etc/conf.d/snapper" >/dev/null ||
  fail "snapshot configure does not re-add a home config it did not set up" "$(cat "$test_tmp/etc/conf.d/snapper")"
grep -Fx 'systemctl disable --now snapper-timeline.timer' "$test_tmp/calls.log" >/dev/null ||
  fail "snapshot configure still disables timelines for an old home config"

echo home >"$test_tmp/etc/snapper/omarchy-history"
: >"$test_tmp/calls.log"
configure
grep -Fx 'SNAPPER_CONFIGS="root home"' "$test_tmp/etc/conf.d/snapper" >/dev/null ||
  fail "snapshot configure keeps the home history config" "$(cat "$test_tmp/etc/conf.d/snapper")"
! grep -F 'disable --now snapper-timeline.timer' "$test_tmp/calls.log" >/dev/null ||
  fail "snapshot configure leaves the timeline timer running for home history"
pass "snapshot configure keeps only the home config history set up"
