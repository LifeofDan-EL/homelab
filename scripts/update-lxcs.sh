#!/usr/bin/env bash

# Monthly OS package updates for every running LXC on this Proxmox host.
# Runs from root's crontab on the host: 0 3 1 * * /root/update-lxcs.sh
#
# - Finds the LXCs itself, so new containers are picked up without editing this file.
# - Skips stopped containers and any without apt.
# - Keeps existing config files when a package ships a new one.
# - OS packages only: app updates (Zigbee2MQTT, Vaultwarden binary, Twenty, ERPNext)
#   are done by hand after reading their release notes.
#
# Leave containers out with SKIP_IDS, e.g. SKIP_IDS="111 113" /root/update-lxcs.sh

set -u

LOG_FILE="/var/log/lxc-updates.log"
SKIP_IDS="${SKIP_IDS:-}"
APT_UPGRADE='apt-get update -qq && apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade'

log() { echo "$*" | tee -a "$LOG_FILE"; }

log "========================================"
log "LXC update started: $(date '+%Y-%m-%d %H:%M:%S')"
log "========================================"

updated=0
failed=0
skipped=0

for id in $(pct list | awk 'NR > 1 {print $1}'); do
    name=$(pct config "$id" | awk '/^hostname:/ {print $2}')

    if [[ " $SKIP_IDS " == *" $id "* ]]; then
        log "- CT $id ($name): skipped (SKIP_IDS)"
        skipped=$((skipped + 1))
        continue
    fi
    if [[ "$(pct status "$id")" != "status: running" ]]; then
        log "- CT $id ($name): skipped (not running)"
        skipped=$((skipped + 1))
        continue
    fi
    if ! pct exec "$id" -- sh -c 'command -v apt-get' >/dev/null 2>&1; then
        log "- CT $id ($name): skipped (no apt)"
        skipped=$((skipped + 1))
        continue
    fi

    log ""
    log "Updating CT $id ($name)..."
    if pct exec "$id" -- env DEBIAN_FRONTEND=noninteractive sh -c "$APT_UPGRADE" >> "$LOG_FILE" 2>&1; then
        log "  ✓ CT $id ($name) updated"
        updated=$((updated + 1))
    else
        log "  ✗ CT $id ($name) update failed, see $LOG_FILE"
        failed=$((failed + 1))
    fi

    failed_units=$(pct exec "$id" -- systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | xargs)
    [[ -n "$failed_units" ]] && log "  ! failed units: $failed_units"
done

log ""
log "========================================"
log "Summary: $updated updated, $failed failed, $skipped skipped"
log "Finished: $(date '+%Y-%m-%d %H:%M:%S')"
log "========================================"

[[ $failed -eq 0 ]]
