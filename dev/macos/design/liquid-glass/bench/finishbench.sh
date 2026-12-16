#!/bin/bash
# Offline pictures and checks of the liquid glass finish shader
# (default/hypr/shaders/acrylicfinish.frag), without a compositor.
#
#   finishbench.sh OUT_DIR [HYPRLAND_SOURCE] [RENDER_NODE]
#
# Builds finishbench and scenegen, expands the shader against Hyprland's
# includes, validates both variants with glslangValidator, compiles and links
# them on the render node's driver, draws the test pictures into OUT_DIR/png
# (with a contact sheet), checks the pass's invariants, measures the contrast
# text keeps on the glass and times the pass. Everything is logged to
# OUT_DIR/run.log; the results are summarized on stdout and a wrong check fails
# the run. FINISH_SHADER=path draws another copy of the shader instead of the
# repo's. Needs gcc, EGL, GBM, GLESv2, python3, gawk, glslangValidator and
# ImageMagick.
set -uo pipefail

if (( $# < 1 )); then
  echo "usage: $0 OUT_DIR [HYPRLAND_SOURCE] [RENDER_NODE]" >&2
  exit 1
fi

bench=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$bench/../../../../.." && pwd)
out=$1
hyprland=${2:-$repo/../native/dev/hyprland-0.57.2-everest}
node=${3:-}
shader=${FINISH_SHADER:-$repo/default/hypr/shaders/acrylicfinish.frag}

mkdir -p "$out/shaders" "$out/ppm" "$out/png"
log=$out/run.log
: >"$log"

fail() {
  echo "FAILED: $1 (see $log)" >&2
  exit 1
}

# ---------------------------------------------------------------- build
gcc -O2 -Wall -Wextra -o "$out/finishbench" "$bench/finishbench.c" -lEGL -lgbm -lGLESv2 -lm >>"$log" 2>&1 || fail "building finishbench"
gcc -O2 -Wall -Wextra -o "$out/scenegen" "$bench/scenegen.c" -lm >>"$log" 2>&1 || fail "building scenegen"

# Without a node given, the first one on Mesa: that is the compiler the
# compositor's shader has to get through on most machines.
if [[ -z $node ]]; then
  for candidate in /dev/dri/renderD*; do
    renderer=$("$out/finishbench" "$candidate" 2>/dev/null)
    if [[ $renderer == *Mesa* ]]; then
      node=$candidate
      break
    elif [[ -z $node && -n $renderer ]]; then
      node=$candidate
    fi
  done
fi
if [[ -z $node ]]; then
  fail "no usable render node"
fi
echo "render node: $node" >>"$log"

python3 "$bench/finish-expand.py" "$hyprland/src/render/shaders/glsl" "$shader" "$out/shaders" >>"$log" 2>&1 || fail "expanding the shader"
for variant in 0 1; do
  if glslangValidator -S frag "$out/shaders/finish-cm$variant.frag" >>"$log" 2>&1; then
    echo "glslangValidator: USE_CM $variant ok" >>"$log"
  else
    fail "glslangValidator, USE_CM $variant"
  fi
done

# ---------------------------------------------------------------- scenes
# A 1280x800 logical desktop at output scale 1 or 2: a wallpaper, a light
# document and a dark terminal with real text, a line grid and colour swatches,
# so refraction, frost, dispersion and saturation are all readable.
scene() { # name wallpaper crop scale
  local name=$1 wallpaper=$2 crop=$3 scale=$4
  local w=$((1280 * scale)) h=$((800 * scale)) y line
  local file=$out/$name-$scale.rgba
  if [[ -s $file ]]; then
    return
  fi
  local doc=() term=() grid=()
  local text=(
    "The icefall moves about a metre a day, so the route through it"
    "is rebuilt every season. Ladders are lashed end to end across"
    "the widest crevasses and fixed with ice screws and pickets."
    "Climbers cross before dawn, while the seracs are still frozen"
    "in place. By mid morning the sun reaches the upper glacier and"
    "the whole slope starts to creak. Nobody lingers under the west"
    "shoulder: blocks the size of houses have come down there."
    ""
    "Camp I sits on a flat shelf at 6,065 m, above the last ladder."
    "From here the Western Cwm opens out, a long white valley that"
    "collects heat like a bowl. Temperatures inside a tent can pass"
    "30 degrees while the air outside stays well below freezing."
    ""
    "0123456789  ABCDEFGHIJKLMNOPQRSTUVWXYZ  abcdefghijklmnopqrs"
    "The quick brown fox jumps over the lazy dog. Sphinx of black quartz."
    "Pack my box with five dozen liquor jugs. How vexingly quick daft zebras jump."
    "Height gained 742 m  -  distance 3.1 km  -  time on route 5 h 40 min"
    "Wind 35 km/h from the north west, gusting 60 on the ridge after noon."
    "Oxygen 2 l/min above the Yellow Band; spare bottles cached at the Spur."
    "Turnaround 11:00 sharp. Radio check on the hour, channel 4."
  )
  y=176
  for line in "${text[@]}"; do
    doc+=(-draw "scale $scale,$scale text 88,$y '$line'")
    y=$((y + 21))
  done
  local shell=(
    "\$ omarchy theme set everest-dark"
    "theme: everest-dark (dark)"
    "\$ hyprctl getoption decoration:blur:acrylic:liquid"
    "int: 1"
    "\$ git log --oneline -4"
    "f53c096 Keep the liquid glass measurements"
    "5af02d0 Add the Liquid Glass research and GPU bench"
    "9995a81 Add an opt-in liquid glass path to the shader"
    "ce10217 Pass glass research switches to the preview"
    "\$ ls shell/Ui | head -5"
    "CardShadow.qml  GlassRim.qml  KeyboardPanel.qml"
    "LayerMaterial.qml  LayerMaterialGroup.qml"
    "\$ uptime"
    " 08:41:07 up 53 min, 1 user, load average: 0.42, 0.61, 0.58"
    "\$ "
  )
  y=352
  for line in "${shell[@]}"; do
    term+=(-draw "scale $scale,$scale text 724,$y '$line'")
    y=$((y + 22))
  done
  local x
  for x in $(seq 712 24 1216); do
    grid+=(-draw "scale $scale,$scale line $x,72 $x,236")
  done
  for y in $(seq 72 41 236); do
    grid+=(-draw "scale $scale,$scale line 712,$y 1216,$y")
  done
  magick "$wallpaper" -crop "$crop" +repage -resize "${w}x${h}!" \
    -fill '#F4F6F7' -draw "scale $scale,$scale roundrectangle 60,96 610,650 12,12" \
    -fill '#15212C' -font Adwaita-Sans-Bold -pointsize 24 -draw "scale $scale,$scale text 88,142 'Field notes: the Khumbu icefall'" \
    -fill '#26323F' -font Adwaita-Sans -pointsize 13.5 "${doc[@]}" \
    -fill '#AC5753' -draw "scale $scale,$scale roundrectangle 88,612 148,636 5,5" \
    -fill '#8C7246' -draw "scale $scale,$scale roundrectangle 158,612 218,636 5,5" \
    -fill '#4F755C' -draw "scale $scale,$scale roundrectangle 228,612 288,636 5,5" \
    -fill '#315F7D' -draw "scale $scale,$scale roundrectangle 298,612 358,636 5,5" \
    -fill '#796889' -draw "scale $scale,$scale roundrectangle 368,612 428,636 5,5" \
    -fill '#101113' -draw "scale $scale,$scale roundrectangle 700,300 1230,720 12,12" \
    -fill '#ECEDEF' -font JetBrainsMono-NF-Regular -pointsize 13 "${term[@]}" \
    -fill '#5FD18B' -draw "scale $scale,$scale rectangle 724,690 760,704" \
    -fill '#6CB6FF' -draw "scale $scale,$scale rectangle 768,690 804,704" \
    -fill '#FF6B6B' -draw "scale $scale,$scale rectangle 812,690 848,704" \
    -fill '#F5C06B' -draw "scale $scale,$scale rectangle 856,690 892,704" \
    -fill none -stroke 'rgba(255,255,255,0.75)' -strokewidth 1 "${grid[@]}" \
    -stroke none -fill '#FF6B6B' -draw "scale $scale,$scale circle 760,154 760,172" \
    -fill '#F5C06B' -draw "scale $scale,$scale circle 840,154 840,172" \
    -fill '#5FD18B' -draw "scale $scale,$scale circle 920,154 920,172" \
    -fill '#6CB6FF' -draw "scale $scale,$scale circle 1000,154 1000,172" \
    -fill '#FFFFFF' -draw "scale $scale,$scale circle 1080,154 1080,172" \
    -alpha opaque -depth 8 "rgba:$file" >>"$log" 2>&1 || fail "drawing scene $name at scale $scale"
}

dark=$repo/themes/everest-dark/backgrounds/00-alpenglow.png
light=$repo/themes/everest/backgrounds/00-nocturne.png
for scale in 1 2; do
  scene dark "$dark" 2304x1440+128+0 $scale
  scene light "$light" 1120x700+40+60 $scale
  # A photo-like backdrop of strong round shapes in saturated colour, where a
  # lens shows its bend, enlargement, colour split and pooled light; and plain
  # white and black, the two backdrops hardest on what is written on the glass.
  if [[ ! -s $out/spheres-$scale.rgba ]]; then
    "$out/scenegen" spheres $((1280 * scale)) $((800 * scale)) $scale "$out/spheres-$scale.rgba" >>"$log" 2>&1 || fail "drawing scene spheres at scale $scale"
  fi
  for flat in white black; do
    if [[ ! -s $out/$flat-$scale.rgba ]]; then
      magick -size "$((1280 * scale))x$((800 * scale))" "xc:$flat" -alpha opaque -depth 8 "rgba:$out/$flat-$scale.rgba" >>"$log" 2>&1 || fail "drawing scene $flat at scale $scale"
    fi
  done
done

# ---------------------------------------------------------------- settings
# What default/hypr/macos-materials.lua ships, so the pictures and checks test
# it; keep the two in step. Regular glass is for panels that carry text: a
# fully frosted slab whose face moves toward the tint wherever the backdrop is
# far from it, smoked when it is dark. Clear glass is for the Dock and beads:
# the backdrop nearly sharp behind the full lens. Brightness, saturation, the
# backdrop levels, the shift limit and the light and lens knobs belong to the
# appearance or the whole compositor, not to the kind, as in its settings.
# Text is the appearance's foreground colour.
#
# The frosted level comes up from 1/2^levels resolution, and as in the
# compositor an output at scale 2 gets one level more (picture below).
levels=3
# The compositor bounds every sampling shift by the larger of the regular and
# the clear refraction (times 1.5): both kinds of glass see the same limit.
maxrefraction="maxrefraction=24"
shadow="shadow=0.24,28,8"
optics="caustic=0.6 magnify=0.14 depth=0.6"
plain="caustic=0 magnify=0 depth=0"
light_common="rim=0.6 glow=0.18 noise=0.01 $optics"
# The prism: coloured light rising inside the glass from its lower edge, in the
# recorder's colours. Faint on regular glass, which carries text; full on clear.
prism_colors="prism_colors=ff8f2b,ff9f7f,ff79aa,f07af2,b78dff,8b9dff,18a4f5"
prism_regular="prism=0.4 prism_reach=14 $prism_colors"
prism_clear="prism=0.85 prism_reach=90 $prism_colors"
dark_look="brightness=1.1 saturation=1.15 vibrancy=0.7 vibrancy_darkness=0.3 $maxrefraction"
light_look="brightness=1.25 saturation=1.4 vibrancy=0.55 vibrancy_darkness=0.1 $maxrefraction"
regular_dark="refraction=24 bulb=28 clarity=0 aberration=0.02 dim=1 tint=0c0d1259 $dark_look $light_common $prism_regular"
clear_dark="refraction=24 bulb=28 clarity=0.9 aberration=0.025 dim=0.15 tint=0c0d1214 $dark_look $light_common $prism_clear"
regular_light="refraction=24 bulb=28 clarity=0 aberration=0.02 dim=0.5 tint=f6f5f226 $light_look $light_common $prism_regular"
clear_light="refraction=24 bulb=28 clarity=0.9 aberration=0.025 dim=0.15 tint=f4f6fa1a $light_look $light_common $prism_clear"
text_dark='#ECEDEF'
text_light='#26323F'

panel="shape=452,150,330,420,28"
dock="shape=330,612,620,76,38"
tiles="shape=712,90,120,120,30 shape=846,90,120,120,30 shape=980,90,120,120,30 shape=1114,90,120,120,30"
cluster="shape=730,320,104,104,26 shape=848,320,104,104,26 shape=966,320,104,104,26 shape=1084,320,104,104,26 shape=730,438,104,104,26 shape=848,438,104,104,26 shape=966,438,222,104,26 shape=730,556,458,64,22 shape=730,634,222,56,28 shape=966,634,222,56,28"
# A wide pill with a round button on it, as a recorder's bar. The button is a
# group of its own drawn over the pill: inside one group a shape that lies
# within another adds nothing to the union.
recorder="shape=360,300,560,165,82.5"
button="shape=775,325,115,115,57.5"

# annotate: ImageMagick drawing put over the next picture before it is cropped,
# for what the shell would write on the glass.
annotate=()

# picture NAME SCENE SCALE [CROP] -- finishbench arguments
# CROP is a logical WxH+X+Y region to keep (scaled with the picture). As in the
# compositor, an output at scale 2 gets one backdrop level more.
picture() {
  local name=$1 bg=$2 scale=$3 crop=""
  shift 3
  if [[ $1 != "--" ]]; then
    crop=$1
    shift
  fi
  shift
  local w=$((1280 * scale)) h=$((800 * scale)) levels=$levels region=()
  if (( scale >= 2 && levels < 5 )); then
    levels=$((levels + 1))
  fi
  echo "== $name" >>"$log"
  # shellcheck disable=SC2068
  "$out/finishbench" "$node" "$out/shaders" "$out/$bg-$scale.rgba" $w $h "$out/ppm/$name.ppm" scale=$scale levels=$levels $@ >>"$log" 2>&1 || fail "rendering $name"
  if [[ -n $crop ]]; then
    local cw ch cx cy
    IFS='x+' read -r cw ch cx cy <<<"$crop"
    region=(-crop "$((cw * scale))x$((ch * scale))+$((cx * scale))+$((cy * scale))" +repage)
  fi
  magick "$out/ppm/$name.ppm" "${annotate[@]}" "${region[@]}" "$out/png/$name.png" >>"$log" 2>&1 || fail "converting $name"
  annotate=()
}

# crop NAME FROM SCALE CROP: a region of a picture already drawn
crop() {
  local cw ch cx cy
  IFS='x+' read -r cw ch cx cy <<<"$4"
  magick "$out/ppm/$2.ppm" -crop "$((cw * $3))x$((ch * $3))+$((cx * $3))+$((cy * $3))" +repage "$out/png/$1.png" >>"$log" 2>&1 || fail "cropping $1"
}

# sheet NAME TILE LABEL PICTURE [LABEL PICTURE ...]: several pictures joined
# into one labelled picture, which replaces them
sheet() {
  local name=$1 tile=$2 args=() files=()
  shift 2
  while (( $# )); do
    args+=(-label "$1" "$out/png/$2.png")
    files+=("$out/png/$2.png")
    shift 2
  done
  magick montage -background '#17181C' -fill '#E6E7EA' -font Adwaita-Sans -pointsize 14 "${args[@]}" -tile "$tile" -geometry +6+6 -depth 8 "$out/png/$name.png" >>"$log" 2>&1 || fail "joining $name"
  rm -f "${files[@]}"
}

# verify NAME WANT SCENE SCALE -- finishbench arguments: a picture whose check
# or float-target line has to match the pattern WANT
results=()
wrong=0
verify() {
  local name=$1 want=$2 from result
  shift 2
  from=$(wc -l <"$log")
  picture "$name" "$@"
  rm -f "$out/png/$name.png"
  result=$(tail -n "+$((from + 1))" "$log" | grep -E "^(check|float target)" | tail -n 1)
  if [[ $result == $want ]]; then
    results+=("ok     $name: $result")
  else
    results+=("WRONG  $name: $result")
    wrong=1
  fi
}

# contrast NAME TEXT WHAT...: the WCAG contrast TEXT (#rrggbb) keeps over each
# region picture NAME probed, in the order of its probe= arguments; WHAT names
# the regions. Both the region's mean and its least favourable pixel count.
contrasts=()
contrast() {
  local name=$1 text=$2 line
  shift 2
  while IFS= read -r line; do
    contrasts+=("$line")
  done < <(awk -v name="$name" -v text="$text" -v what="$*" '
    function linear(v) { v /= 255; return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
    function ratio(a, b) { return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05) }
    BEGIN {
      split(what, names, " ")
      ink = 0.2126 * linear(strtonum("0x" substr(text, 2, 2))) + 0.7152 * linear(strtonum("0x" substr(text, 4, 2))) + 0.0722 * linear(strtonum("0x" substr(text, 6, 2)))
    }
    /^== / { on = ($2 == name) }
    on && /^probe / {
      mean = $10; worst = ink > mean ? $14 : $12
      printf "%-24s %-12s glass %.3f, text %s %4.1f:1; least favourable pixel %.3f, %4.1f:1%s\n", name, names[++n], mean, text, ratio(ink, mean), worst, ratio(ink, worst), ratio(ink, worst) < 4.5 ? "  (below 4.5:1)" : ""
    }' "$log")
}

# ---------------------------------------------------------------- pictures

# The words a control centre's modules carry, at SCALE in colour INK.
cluster_text() { # ink scale
  local s="scale $2,$2"
  annotate=(-fill "$1" -font Adwaita-Sans-Bold -pointsize 13
    -draw "$s text 744,392 'Wi-Fi'" -draw "$s text 862,392 'Bluetooth'" -draw "$s text 980,392 'AirDrop'" -draw "$s text 1098,392 'Focus'"
    -draw "$s text 744,510 'Mirror'" -draw "$s text 862,510 'Keyboard'" -draw "$s text 984,478 'Now Playing'"
    -draw "$s text 750,582 'Display'" -draw "$s text 754,667 'Night Light'" -draw "$s text 990,667 'Battery'"
    -font Adwaita-Sans -pointsize 12
    -draw "$s text 744,410 'Khumbu'" -draw "$s text 862,410 'On'" -draw "$s text 980,410 'Contacts'" -draw "$s text 1098,410 'Off'"
    -draw "$s text 744,528 'Off'" -draw "$s text 862,528 'English'" -draw "$s text 984,498 'Nocturne in E flat, Alpenglow'"
    -draw "$s text 750,602 'Brightness 72%'" -draw "$s text 1132,667 '82%'")
}
cluster_probes="probe=740,372,84,44 probe=858,372,84,44 probe=976,372,84,44 probe=1094,372,84,44 probe=976,460,202,46 probe=742,566,434,44 probe=746,650,190,26 probe=982,650,190,26"
cluster_names="wifi bluetooth airdrop focus playing display nightlight battery"

# Over the photo: the clear recorder bar with its button, a control centre of
# regular modules with their text, and both kinds on the desktop, in both
# appearances at output scale 1 and 2.
for scale in 1 2; do
  for look in dark light; do
    regular=regular_$look clear=clear_$look ink=text_$look
    picture "recorder-$look-${scale}x" spheres $scale 720x330+280+220 -- ${!clear} $recorder mode=1 $shadow next $button
    cluster_text "${!ink}" $scale
    picture "modules-$look-${scale}x" spheres $scale 540x460+690+280 -- ${!regular} $cluster merge=20 mode=1 $shadow $cluster_probes
    contrast "modules-$look-${scale}x" "${!ink}" $cluster_names
    picture "desk-$look-${scale}x" $look $scale -- ${!regular} $panel mode=1 $shadow next ${!clear} $dock
    crop "desk-$look-${scale}x-panel" "desk-$look-${scale}x" $scale 420x300+410+120
    crop "desk-$look-${scale}x-capsule" "desk-$look-${scale}x" $scale 700x160+290+570
  done
done
# The recorder's button end close up: the squeezed band, the streaks behind it,
# the fringe, the pooled light and the bead on the bar.
picture recorder-dark-2x-close spheres 2 400x240+560+260 -- $clear_dark $recorder mode=1 $shadow next $button
picture recorder-light-2x-close spheres 2 400x240+560+260 -- $clear_light $recorder mode=1 $shadow next $button

# Small shapes, each a group of its own: a 64 px tile, a 64 px bead, a 36 px
# capsule, a 29 px tooltip pill, a 40 px and a 24 px bead.
small() { # name scene scale settings
  picture "$1" "$2" "$3" 640x120+300+60 -- $4 shape=320,80,64,64,18 mode=1 $shadow next shape=410,80,64,64,32 next shape=500,94,120,36,18 next shape=650,98,100,29,14.5 next shape=780,92,40,40,20 next shape=850,100,24,24,12
}
small_bar() { # name scene scale settings: the same shapes over the photo's shapes
  picture "$1" "$2" "$3" 640x120+300+330 -- $4 shape=320,350,64,64,18 mode=1 $shadow next shape=410,350,64,64,32 next shape=500,364,120,36,18 next shape=650,368,100,29,14.5 next shape=780,362,40,40,20 next shape=850,370,24,24,12
}
for scale in 1 2; do
  small "small-sky-clear-dark-${scale}" spheres $scale "$clear_dark"
  small_bar "small-photo-clear-dark-${scale}" spheres $scale "$clear_dark"
  small_bar "small-photo-regular-dark-${scale}" spheres $scale "$regular_dark"
  small_bar "small-photo-clear-light-${scale}" spheres $scale "$clear_light"
  small_bar "small-photo-regular-light-${scale}" spheres $scale "$regular_light"
  small "small-desk-clear-dark-${scale}" dark $scale "$clear_dark"
  small "small-desk-regular-light-${scale}" light $scale "$regular_light"
  sheet "small-${scale}x" 1x7 "clear, dark, over plain sky" "small-sky-clear-dark-${scale}" "clear, dark, over the photo" "small-photo-clear-dark-${scale}" "regular, dark" "small-photo-regular-dark-${scale}" \
    "clear, light" "small-photo-clear-light-${scale}" "regular, light" "small-photo-regular-light-${scale}" "clear, dark, over the desktop's grid" "small-desk-clear-dark-${scale}" "regular, light, over the desktop's grid" "small-desk-regular-light-${scale}"
done

# White and black behind each glass, with a line of text in the appearance's
# foreground colour. The first region probed is the face, 40 px inside the
# outline; the second everything further than 12 px from it, pooled light
# included.
flat_text() { # ink
  annotate=(-fill "$1" -font Adwaita-Sans-Bold -pointsize 15 -draw "text 484,236 'Now Playing'"
    -font Adwaita-Sans -pointsize 13.5 -draw "text 484,262 'Nocturne in E flat, Alpenglow'" -draw "text 484,284 'The quick brown fox jumps over the lazy dog.'" -draw "text 484,306 '0123456789  3.1 km  5 h 40 min'")
}
for look in dark light; do
  ink=text_$look
  for kind in regular clear; do
    settings=${kind}_$look
    for flat in white black; do
      flat_text "${!ink}"
      picture "flat-$look-$kind-$flat" $flat 1 400x300+420+130 -- ${!settings} shape=452,150,330,240,28 mode=1 $shadow probe=492,190,250,160 probe=464,162,306,216
      contrast "flat-$look-$kind-$flat" "${!ink}" face inside
    done
  done
  sheet "flats-$look" 4x1 "regular over white" "flat-$look-regular-white" "regular over black" "flat-$look-regular-black" "clear over white" "flat-$look-clear-white" "clear over black" "flat-$look-clear-black"
done

# The lens knobs on their own: all off (liquidOptics zero), then each alone,
# then all three.
picture optics-off spheres 1 720x330+280+220 -- $clear_dark $plain $recorder mode=1 $shadow next $button
picture optics-caustic spheres 1 720x330+280+220 -- $clear_dark $plain caustic=0.6 $recorder mode=1 $shadow next $button
picture optics-magnify spheres 1 720x330+280+220 -- $clear_dark $plain magnify=0.14 $recorder mode=1 $shadow next $button
picture optics-depth spheres 1 720x330+280+220 -- $clear_dark $plain depth=0.6 $recorder mode=1 $shadow next $button
picture optics-all spheres 1 720x330+280+220 -- $clear_dark $recorder mode=1 $shadow next $button
picture optics-most spheres 1 720x330+280+220 -- $clear_dark caustic=1 magnify=0.25 depth=1 $recorder mode=1 $shadow next $button
sheet optics 2x3 "caustic 0, magnify 0, depth 0" optics-off "caustic 0.6 alone" optics-caustic "magnify 0.14 alone" optics-magnify "depth 0.6 alone" optics-depth "caustic 0.6, magnify 0.14, depth 0.6" optics-all "caustic 1, magnify 0.25, depth 1" optics-most

# Two beads parting: one group, the second shape moving off to the right.
step=0
for x in 500 580 606 630 700; do
  picture "part-$step" spheres 1 560x230+340+270 -- $clear_dark shape=400,330,200,110,55 shape=$x,330,200,110,55 merge=40 mode=1 $shadow
  picture "part-2x-$step" spheres 2 560x230+340+270 -- $clear_dark shape=400,330,200,110,55 shape=$x,330,200,110,55 merge=40 mode=1 $shadow
  step=$((step + 1))
done
sheet sequence-part 1x5 "overlapping by 100 px" part-0 "overlapping by 20 px" part-1 "6 px apart (merge 40)" part-2 "30 px apart" part-3 "100 px apart" part-4
sheet sequence-part-2x 1x5 "overlapping by 100 px" part-2x-0 "overlapping by 20 px" part-2x-1 "6 px apart (merge 40)" part-2x-2 "30 px apart" part-2x-3 "100 px apart" part-2x-4

# A bead growing into a wide pill about its centre.
step=0
for size in 64,64 178,78 292,92 406,106 520,120; do
  IFS=, read -r gw gh <<<"$size"
  grown="shape=$(awk -v w="$gw" -v h="$gh" 'BEGIN { printf "%g,%g,%d,%d,%g", 640 - w / 2, 385 - h / 2, w, h, h / 2 }')"
  picture "grow-$step" spheres 1 600x170+340+300 -- $clear_dark $grown mode=1 $shadow
  picture "grow-2x-$step" spheres 2 600x170+340+300 -- $clear_dark $grown mode=1 $shadow
  step=$((step + 1))
done
sheet sequence-grow 1x5 "64 x 64" grow-0 "178 x 78" grow-1 "292 x 92" grow-2 "406 x 106" grow-3 "520 x 120" grow-4
sheet sequence-grow-2x 1x5 "64 x 64" grow-2x-0 "178 x 78" grow-2x-1 "292 x 92" grow-2x-2 "406 x 106" grow-2x-3 "520 x 120" grow-2x-4

# Morphing: four tiles 14 px apart and a control-centre cluster 14 px apart, at
# merge 0, 1.5, 2.5 and 6 times the gap.
for merge in 0 21 35 84; do
  picture "row-$merge" dark 1 560x200+692+50 -- $regular_dark $tiles merge=$merge mode=1 $shadow
  picture "row-clear-$merge" light 2 560x200+692+50 -- $clear_light $tiles merge=$merge mode=1 $shadow
  picture "cluster-$merge" dark 1 540x460+690+280 -- $regular_dark $cluster merge=$merge mode=1 $shadow
done
sheet morph-row 2x2 "merge 0" row-0 "merge 21 (1.5 x gap)" row-21 "merge 35 (2.5 x gap)" row-35 "merge 84 (6 x gap)" row-84
sheet morph-row-clear-light-2x 2x2 "merge 0" row-clear-0 "merge 21 (1.5 x gap)" row-clear-21 "merge 35 (2.5 x gap)" row-clear-35 "merge 84 (6 x gap)" row-clear-84
sheet morph-cluster 2x2 "merge 0" cluster-0 "merge 21 (1.5 x gap)" cluster-21 "merge 35 (2.5 x gap)" cluster-35 "merge 84 (6 x gap)" cluster-84

# Materialize: the whole material ramps from the untouched scene.
for e in 0 0.1 0.3 0.6 1; do
  picture "regular-$e" dark 1 250x300+470+130 -- $regular_dark shape=495,160,200,240,26 materialize=$e mode=1 $shadow
  picture "clear-$e" spheres 1 250x300+470+130 -- $clear_dark shape=495,160,200,240,26 materialize=$e mode=1 $shadow
done
sheet materialize-regular 5x1 "e = 0" regular-0 "e = 0.1" regular-0.1 "e = 0.3" regular-0.3 "e = 0.6" regular-0.6 "e = 1" regular-1
sheet materialize-clear 5x1 "e = 0" clear-0 "e = 0.1" clear-0.1 "e = 0.3" clear-0.3 "e = 0.6" clear-0.6 "e = 1" clear-1

# Three overlapping cards, each with its own strength (back, middle, front).
stack() { # name back middle front merge
  picture "$1" dark 1 460x200+740+70 -- $regular_dark "shape=780,100,380,88,24,2,$2" "shape=792,112,356,88,24,2,$3" "shape=804,124,332,88,24,2,$4" merge=$5 mode=1 $shadow
}
stack stack-a 1 0.6 0.3 12
stack stack-b 0.3 1 1 12
stack stack-c 1 1 1 12
stack stack-d 1 0.6 0.3 0
sheet stack 2x2 "strengths 1, 0.6, 0.3 (merge 12)" stack-a "strengths 0.3, 1, 1 (merge 12)" stack-b "strengths 1, 1, 1 (merge 12)" stack-c "strengths 1, 0.6, 0.3 (merge 0)" stack-d

# The shadow and hairline of bounded mode.
picture shadow-on dark 1 420x330+130+190 -- $regular_dark shape=190,240,300,200,28 mode=1 $shadow
picture shadow-off dark 1 420x330+130+190 -- $regular_dark shape=190,240,300,200,28 mode=1 shadow=0,28,8
picture shadow-light light 1 420x330+130+190 -- $regular_light shape=190,240,300,200,28 mode=1 $shadow
picture shadow-wallpaper light 1 420x330+620+30 -- $clear_light shape=680,80,300,200,28 mode=1 $shadow
sheet shadow 2x2 "dark regular, shadow 0.24" shadow-on "dark regular, shadow 0" shadow-off "light regular, shadow 0.24" shadow-light "light clear, shadow 0.24" shadow-wallpaper

# Stencilled mode: the pass as the compositor's stencil would show it, and the
# whole buffer it draws (the glass body outside the shape, no shadow, no hairline).
picture mode0-stencilled dark 1 -- $regular_dark $panel mode=0 composite=1 next $clear_dark $dock
picture mode0-buffer dark 1 -- $regular_dark $panel mode=0

# Pointer light.
picture pointer-off dark 1 700x160+290+570 -- $clear_dark $dock mode=1 $shadow
picture pointer-on dark 1 700x160+290+570 -- $clear_dark $dock mode=1 $shadow pointer=470,640,1
picture pointer-rim dark 1 700x160+290+570 -- $clear_dark $dock mode=1 $shadow pointer=800,612,1
sheet pointer 1x3 "pointer light off" pointer-off "pointer at 470,640, intensity 1" pointer-on "pointer on the top rim at 800,612, intensity 1" pointer-rim

# Thickness, and corners tighter than the bezel.
picture thickness dark 1 560x230+690+40 -- $clear_dark shape=712,60,150,180,30 thickness=0.5 mode=1 $shadow next shape=880,60,150,180,30 thickness=1 next shape=1048,60,170,180,30 thickness=2
picture corners dark 1 560x230+690+40 -- $clear_dark shape=712,60,150,180,6 shape=880,60,150,180,0 shape=1048,60,170,180,40,5 mode=1 $shadow
picture thickness-photo spheres 1 560x230+340+270 -- $clear_dark shape=362,290,150,180,30 thickness=0.5 mode=1 $shadow next shape=530,290,150,180,30 thickness=1 next shape=698,290,170,180,30 thickness=2
picture corners-photo spheres 1 560x230+340+270 -- $clear_dark shape=362,290,150,180,6 shape=530,290,150,180,0 shape=698,290,170,180,40,5 mode=1 $shadow
sheet lens 2x2 "thickness 0.5, 1, 2" thickness "radius 6, radius 0, radius 40 with rounding power 5" corners "thickness 0.5, 1, 2" thickness-photo "radius 6, radius 0, radius 40 with rounding power 5" corners-photo

# ---------------------------------------------------------------- checks
# Bounded mode without a shadow: every pixel outside the shapes is the scene.
verify outside-cluster "check outside: 0 of *" dark 1 -- $regular_dark $cluster merge=84 mode=1 shadow=0,28,8 check=outside
verify outside-tiles-2x "check outside: 0 of *" light 2 -- $clear_light $tiles merge=35 mode=1 shadow=0,28,8 check=outside
verify outside-panel "check outside: 0 of *" dark 1 -- $regular_dark $panel mode=1 shadow=0,28,8 pointer=452,150,1 check=outside
verify outside-recorder "check outside: 0 of *" spheres 1 -- $clear_dark caustic=1 magnify=0.25 depth=1 $recorder mode=1 shadow=0,28,8 check=outside
# With a shadow: nothing beyond the bounds of LIQUID-GLASS-SPEC 2.3.
verify outside-shadow "check outside: 0 of *" dark 1 -- $regular_dark $cluster merge=84 mode=1 $shadow check=outside
verify outside-shadow-2x "check outside: 0 of *" light 2 -- $regular_light $panel mode=1 $shadow check=outside
# The check itself: tested right up to the boxes, a shadow has to show.
verify outside-control "check outside: [1-9]*" dark 1 -- $regular_dark $panel mode=1 $shadow margin=0 check=outside
# e = 0: every pixel is the scene.
verify identity-materialize "check identity: 0 of *" dark 1 -- $regular_dark $cluster merge=35 mode=1 $shadow materialize=0 check=identity
verify identity-strength-2x "check identity: 0 of *" light 2 -- $clear_light $tiles merge=35 mode=1 $shadow strength=0 check=identity
verify identity-shapes "check identity: 0 of *" dark 1 -- $regular_dark shape=712,90,120,120,30,2,0 shape=846,90,120,120,30,2,0 merge=35 mode=1 $shadow check=identity
verify identity-mode0 "check identity: 0 of *" dark 1 -- $regular_dark $cluster merge=35 mode=0 materialize=0 check=identity
verify identity-optics "check identity: 0 of *" spheres 1 -- $clear_dark caustic=1 magnify=0.25 depth=1 $recorder mode=1 $shadow materialize=0 pointer=640,380,1 check=identity
verify identity-prism "check identity: 0 of *" spheres 1 -- $clear_dark prism=1 prism_reach=512 prism_angle=135 $recorder mode=1 $shadow materialize=0 check=identity
verify identity-control "check identity: [1-9]*" dark 1 -- $regular_dark $panel mode=1 $shadow materialize=0.02 check=identity
# No NaN or infinity on a float target. Odd gaps put a neck's midline on pixel
# centres; then the extremes of every range.
nan="float target: 0 NaN or infinite components,*"
verify nan-necks "$nan" dark 1 -- float=1 $regular_dark shape=700,90,120,120,30 shape=833,90,120,120,30 shape=966,90,121,120,0 shape=1100,90,120,120,60,16 shape=700,223,120,120,30,16 shape=833,223,120,120,30,1 shape=966,223,3,3,1 shape=966,223,3,3,1 merge=40 mode=1 $shadow
verify nan-duplicates "$nan" dark 1 -- float=1 $clear_dark shape=700,90,120,120,30 shape=833,90,120,120,30 shape=700,90,120,120,30 shape=760,150,10,10,5 merge=13 mode=1 $shadow pointer=760,150,1
verify nan-merge-256 "$nan" light 1 -- float=1 $clear_light shape=700,90,120,120,30 shape=833,90,120,120,30 merge=256 mode=0 thickness=2
verify nan-full-screen "$nan" light 1 -- float=1 $regular_light shape=0,0,1280,800,0 mode=1 $shadow thickness=0.25
verify nan-16-shapes-2x "$nan" dark 2 -- float=1 $clear_dark $cluster shape=20,20,1240,760,40 shape=100,100,51,50,10 shape=165,100,50,50,25,16 shape=229,100,50,50,0,1 shape=300,100,1,1,0 shape=300,100,1,300,8 merge=20 mode=1 $shadow pointer=640,400,1
verify nan-optics-most "$nan" spheres 2 -- float=1 $clear_dark caustic=1 magnify=0.25 depth=1 aberration=0.25 refraction=48 maxrefraction=48 bulb=256 thickness=2 $recorder shape=100,100,1,1,0 shape=140,100,2,40,1 shape=200,100,9,9,4.5 shape=0,0,1280,800,0 merge=30 mode=1 $shadow pointer=640,380,1
verify nan-optics-thin "$nan" black 1 -- float=1 $regular_light caustic=1 magnify=0.25 depth=1 bulb=4 refraction=0 thickness=0.25 $cluster shape=300,300,0,0,0 merge=0 mode=0
verify nan-optics-points "$nan" white 1 -- float=1 $clear_light caustic=1 magnify=0.25 depth=1 shape=300,300,0,0,0 shape=310,300,0,0,0 shape=320,301,1,1,0.5 merge=256 mode=1 $shadow
# The prism at its extremes: full strength, the longest reach, an angle in each
# fold and colours down to fully transparent, over degenerate shapes.
verify nan-prism "$nan" black 2 -- float=1 $clear_dark prism=1 prism_reach=512 prism_angle=300 prism_colors=ff0000,00ff0000,0000ff,ffffff80,000000,ffffff,00ffff,ff00ff,ffff00,808080 $recorder shape=100,100,1,1,0 shape=140,100,2,40,1 shape=0,0,1280,800,0 merge=30 mode=1 $shadow
verify nan-prism-one "$nan" white 1 -- float=1 $regular_light prism=1 prism_reach=1 prism_angle=200 prism_colors=ffffff shape=300,300,0,0,0 shape=320,301,1,1,0.5 $cluster merge=256 mode=1 $shadow

# GPU time of the finish over a whole 2560x1600 buffer (the compositor draws
# only the group's bounds): one regular panel, a ten-shape regular cluster and
# sixteen clear shapes under a full-screen one; then the same with the lens
# knobs off, which is what the pooled light's extra fetch and the rest cost.
sixteen="shape=20,20,1240,760,40 $cluster shape=100,100,50,50,10 shape=200,100,50,50,10 shape=300,100,50,50,10 shape=400,100,50,50,10 shape=500,100,50,50,10"
picture time-panel dark 2 -- $regular_dark $panel mode=1 $shadow time=120
picture time-cluster dark 2 -- $regular_dark $cluster merge=20 mode=1 $shadow time=120
picture time-16-shapes dark 2 -- $clear_dark $sixteen merge=20 mode=1 $shadow time=120
picture time-panel-plain dark 2 -- $regular_dark $plain $panel mode=1 $shadow time=120
picture time-cluster-plain dark 2 -- $regular_dark $plain $cluster merge=20 mode=1 $shadow time=120
picture time-16-shapes-plain dark 2 -- $clear_dark $plain $sixteen merge=20 mode=1 $shadow time=120
picture time-panel-clear dark 2 -- $clear_dark $panel mode=1 $shadow time=120
rm -f "$out"/png/time-*.png

# Mesa's Intel compiler builds a fragment program 8, 16 and 32 pixels wide and
# gives up on the wider ones when too many values are alive at once; the finish
# then runs at nearly twice the time. Say so when it happens.
narrow=$(INTEL_DEBUG=perf MESA_SHADER_CACHE_DISABLE=true "$out/finishbench" "$node" "$out/shaders" "$out/dark-1.rgba" 1280 800 /dev/null $panel 2>&1 | grep -c "SIMD16 shader failed to compile")
echo "intel: $narrow programs without a 16-wide build" >>"$log"

# ---------------------------------------------------------------- report
labels=()
for file in "$out"/png/*.png; do
  if [[ $(basename "$file") != "contact-sheet.png" ]]; then
    labels+=(-label "$(basename "$file" .png)" "$file")
  fi
done
magick montage -background '#17181C' -fill '#E6E7EA' -font Adwaita-Sans -pointsize 15 "${labels[@]}" -tile 5x -geometry 520x380+10+10 -depth 8 "$out/png/contact-sheet.png" >>"$log" 2>&1 || fail "making the contact sheet"

grep -m 1 "^renderer:" "$log"
grep "^glslangValidator:" "$log"
grep -m 1 "^finish shader:" "$log" || wrong=1
if grep -q "^WARNING:" "$log"; then
  grep "^WARNING:" "$log" | sort -u
  wrong=1
fi
printf '%s\n' "${results[@]}"
if (( narrow > 0 )); then
  echo "NOTE: Mesa's Intel compiler built $narrow program(s) 8 pixels wide only; expect about twice the finish time on Intel"
fi
printf '%s\n' "${contrasts[@]}" | tee "$out/contrast.txt"
awk '/^== / { name = $2 } /median/ { print name ": " $0 }' "$log" | tee "$out/timing.txt"
echo "pictures: $out/png (contact sheet: $out/png/contact-sheet.png)"
if (( wrong )); then
  fail "a check came out wrong"
fi
