#!/bin/bash
# One scripted glass load run in the nested preview: a full-screen terminal
# scrolling behind the Dock, then Control Center and a menu opened over it.
# Needs a Hyprland package built with the prototype patch in PACKAGES.
# Usage: nested-load-run.sh liquid|acrylic   (NOTIF_NOBLUR=1 drops the empty
# notifications layer's blur first, so only the glass cards are timed)
set -uo pipefail
mode=$1
cd "$(dirname "$0")/../../../../.."
R=${RUN:-../native-liquid-glass/nested-load}
PACKAGES=${PACKAGES:-../native-liquid-glass/packages}
OUT=${OUT:-/tmp/everest-glass-timing}
mkdir -p $OUT
log=$OUT/$mode${NOTIF_NOBLUR:+-nonotif}.log
rm -f $log
np() { dev/macos/nested-preview --run $R "$@"; }
liquid=0; [[ $mode == "liquid" ]] && liquid=1
EVEREST_GLASS_TIMING=1 EVEREST_GLASS_TIMING_FILE=$log EVEREST_GLASS_LIQUID=$liquid nice -n 19 dev/macos/nested-preview --run $R start --hidden --mode 2560x1440@60 --scale 1.6 --packages "$PACKAGES" >/dev/null
sleep 8
if [[ ${NOTIF_NOBLUR:-0} == "1" ]]; then
  np run hyprctl eval 'hl.layer_rule({ name = "everest-notification-material", match = { namespace = "^omarchy-notifications$" }, blur = false, no_anim = true })' >>$log 2>&1
fi
echo "phase idle" >>$log; sleep 6
np run hyprctl dispatch 'hl.dsp.exec_cmd("foot --app-id glass-load -o colors.alpha=1.0 -e sh -c \"yes Liquid glass over scrolling text. 0123456789 abcdefghijklmnopqrstuvwxyz\"", { float = true, size = "1560 860", move = "20 30" })' >/dev/null
sleep 3
echo "phase dock" >>$log; sleep 8
np run omarchy-shell everest.control-center open >/dev/null; sleep 2
echo "phase dock+cc" >>$log; sleep 8
np run omarchy-shell shell toggle omarchy.menu '{"menu":"root"}' >/dev/null; sleep 2
echo "phase dock+cc+menu" >>$log; sleep 8
np shot $OUT/$mode-load.png
np run omarchy-shell shell hide omarchy.menu >/dev/null
np run omarchy-shell everest.control-center close >/dev/null
np stop >/dev/null 2>&1
cat $log
