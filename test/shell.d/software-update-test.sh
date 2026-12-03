#!/bin/bash
set -euo pipefail
source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT
export HOME="$test_tmp" XDG_STATE_HOME="$test_tmp/state" XDG_CONFIG_HOME="$test_tmp/config" \
  XDG_CACHE_HOME="$test_tmp/cache" XDG_DATA_HOME="$test_tmp/data"

# What the Software Update window makes of the update check, pacman's log and
# the snapshot listings. omarchy-snapshot's side of the record is in
# snapshot-create-test.sh.
run_node_test <<'JS'
const model = requireFromRoot('shell/plugins/panels/software-update/Model.js')

const synced = model.parseCheck('0 0\nfoot 1.0-1 -> 1.1-1\nomarchy 4.0-1 -> 4.1-1\n--\nomarchy 4.0-1 -> 4.1-1\n')
assertEqual(synced.available, true, 'a check that exits 0 lights the update')
assertDeepEqual(synced.packages.map(entry => entry.name), ['foot', 'omarchy'], 'a package both lists name is listed once')
assertEqual(synced.omarchy.to, '4.1-1', 'the waiting Omarchy release is the one the check named')

const checkout = model.parseCheck('2 0\n\n--\nomarchy-dev-checkout 3 new commits on origin/dev\n')
assertEqual(checkout.packagesFailed, false, 'checkupdates exiting 2 means nothing to install, not a failure')
assertDeepEqual(checkout.packages.map(entry => [entry.name, entry.commits]), [['omarchy-dev-checkout', 3]], 'new checkout commits are pending although no package is')

const others = model.parseCheck('0 1\nfoot 1.0-1 -> 1.1-1\n--\nOmarchy is up to date\n')
assertEqual(others.omarchy, null, 'an up to date Omarchy names no release')
assertEqual(model.verdict({ available: others.available, packageCount: others.packages.length }), 'packages', 'other packages waiting are not reported as up to date')

const offline = model.parseCheck('1 1\n\n--\nOmarchy is up to date\n')
assertEqual(model.verdict({ available: offline.available, packageCount: 0, packagesFailed: offline.packagesFailed }), 'unknown', 'a check that could not sync does not claim to be up to date')
assertEqual(model.verdict({ available: false, packageCount: 0, packagesFailed: false }), 'current', 'a synced check with nothing waiting is up to date')

const at = stamp => Date.parse(stamp)
const log = [
  "[2026-11-01T10:00:00+0100] [PACMAN] Running 'pacman -Syu'",
  '[2026-11-01T10:00:01+0100] [PACMAN] starting full system upgrade',
  '[2026-11-01T10:00:05+0100] [ALPM] transaction started',
  '[2026-11-01T10:01:00+0100] [ALPM] transaction completed',
  "[2026-11-02T10:00:00+0100] [PACMAN] Running 'pacman -Syu'",
  '[2026-11-02T10:00:01+0100] [PACMAN] starting full system upgrade',
  '[2026-11-02T10:00:05+0100] [ALPM] transaction started',
  '[2026-11-02T10:00:09+0100] [ALPM] transaction failed',
  "[2026-11-03T10:00:00+0100] [PACMAN] Running 'pacman -Syu'",
  '[2026-11-03T10:00:01+0100] [PACMAN] starting full system upgrade',
  "[2026-11-03T10:00:02+0100] [ALPM] running '00-omarchy-update-guard.hook'...",
  "[2026-11-03T11:00:00+0100] [PACMAN] Running 'pacman -S foot'",
  '[2026-11-03T11:00:05+0100] [ALPM] transaction started',
  '[2026-11-03T11:00:09+0100] [ALPM] transaction completed',
]
assertEqual(model.lastUpgrade(log.join('\n')), at('2026-11-01T10:01:00+01:00'), 'a failed upgrade, a blocked one and a later plain install do not move the last update')
assertEqual(model.lastUpgrade(''), 0, 'a log with no upgrade has none')

const limine = model.parseSnapshots('limine\nnumber,date,description\n0,,current\n1,2026-11-30 09:00:00,3.9\n2,2026-12-03 13:05:14,"4.0, ""rc"""\n')
assertDeepEqual(limine.entries.map(entry => entry.number), [2, 1], 'snapshots list newest first, without the running system')
assertEqual(limine.entries[0].description, '4.0, "rc"', 'quoted descriptions keep their commas and quotes')
assertEqual(limine.entries[0].time, new Date(2026, 11, 3, 13, 5, 14).getTime(), 'snapper dates are local time')
assertEqual(model.parseSnapshots('limine\nnorecord\n').recorded, false, 'an unrecorded list is not an empty one')
assertEqual(model.parseSnapshots('none\n').bootable, false, 'without a boot loader there are no recovery steps to give')
assertEqual(model.parseSnapshots('').bootable, false, 'nor without snapper')
assertDeepEqual(model.parseSnapshots('systemd-boot\n9\tOmarchy 4.0 (3 Dec)\n9\tOmarchy 4.0 (3 Dec, fallback)\n').entries.map(entry => entry.description), ['Omarchy 4.0 (3 Dec)'], 'systemd-boot lists each snapshot once however many boot entries it has')
JS
