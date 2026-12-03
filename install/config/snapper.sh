SNAPPER_CONFIG_PATH="${OMARCHY_SNAPPER_CONFIG_PATH:-/etc/snapper/configs/root}"
SNAPPER_CONF_PATH="${OMARCHY_SNAPPER_CONF_PATH:-/etc/conf.d/snapper}"
template="${OMARCHY_SNAPPER_TEMPLATE:-${OMARCHY_PATH:-/usr/share/omarchy}/default/snapper/root}"

echo "Configuring Omarchy Snapper snapshot retention"

if [[ ! -f $SNAPPER_CONFIG_PATH ]]; then
  mkdir -p "$(dirname "$SNAPPER_CONFIG_PATH")"

  if [[ ${OMARCHY_SNAPPER_CONFIGURE_TEST:-0} == "1" ]]; then
    : >"$SNAPPER_CONFIG_PATH"
  else
    snapper --no-dbus -c root create-config / >/dev/null 2>&1 || snapper -c root create-config / >/dev/null
  fi
fi

install -m 0644 "$template" "$SNAPPER_CONFIG_PATH"

mkdir -p "$(dirname "$SNAPPER_CONF_PATH")"
# Keep the configs added since, such as omarchy-history-setup's home timeline.
configs=root
timeline=0
for config in "$(dirname "$SNAPPER_CONFIG_PATH")"/*; do
  name=${config##*/}
  [[ -f $config && $name != "root" && $name =~ ^[A-Za-z0-9_-]+$ ]] || continue
  configs+=" $name"
  if grep -qx 'TIMELINE_CREATE="yes"' "$config"; then
    timeline=1
  fi
done
printf 'SNAPPER_CONFIGS="%s"\n' "$configs" >"$SNAPPER_CONF_PATH"
chmod 0644 "$SNAPPER_CONF_PATH"

if (( ! timeline )); then
  systemctl disable --now snapper-timeline.timer >/dev/null 2>&1 || true
fi
# Limine lists snapshots through limine-snapper-sync. systemd-boot's snapshot
# entries come from omarchy-boot-sync instead.
units=(snapper-cleanup.timer)
if [[ $(omarchy-boot-backend) != systemd-boot ]]; then
  units+=(limine-snapper-sync.service)
fi
systemctl enable --now "${units[@]}" >/dev/null 2>&1 || true
