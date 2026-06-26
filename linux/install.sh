#!/bin/bash
# wazuh-endpoint-notify :: Linux installer
#
# Deploys the Active Response script + secstatus CLI + config onto a Wazuh agent,
# then prints the manager-side configuration you still need to add.
#
# Run as root on the endpoint:  sudo ./install.sh

set -euo pipefail

OSSEC=/var/ossec
AR_BIN="$OSSEC/active-response/bin"
HERE=$(cd "$(dirname "$0")" && pwd)

[ "$(id -u)" -eq 0 ] || { echo "Run as root." >&2; exit 1; }
[ -d "$OSSEC" ] || { echo "Wazuh agent not found at $OSSEC." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || echo "WARNING: jq not found — install it (the AR script needs it)." >&2
command -v notify-send >/dev/null 2>&1 || echo "NOTE: notify-send (libnotify) not found — desktop popups will be skipped." >&2

# Config (don't clobber an existing one)
if [ ! -f /etc/wazuh-endpoint-notify.conf ]; then
  install -m 0644 "$HERE/etc/wazuh-endpoint-notify.conf" /etc/wazuh-endpoint-notify.conf
  echo "Installed /etc/wazuh-endpoint-notify.conf"
else
  echo "Kept existing /etc/wazuh-endpoint-notify.conf"
fi

# Active Response script
install -o root -g wazuh -m 0750 "$HERE/bin/local-alert.sh" "$AR_BIN/local-alert.sh"
echo "Installed $AR_BIN/local-alert.sh"

# secstatus CLI
install -m 0755 "$HERE/bin/secstatus" /usr/local/bin/secstatus
echo "Installed /usr/local/bin/secstatus"

# Log dir
mkdir -p /var/log/wazuh-notify && chmod 750 /var/log/wazuh-notify
echo "Created /var/log/wazuh-notify"

cat <<'EOF'

----------------------------------------------------------------------
Endpoint side done. Now add this to the WAZUH MANAGER's ossec.conf
(inside <ossec_config>) and restart the manager:

  <command>
    <name>local-alert</name>
    <executable>local-alert.sh</executable>
    <timeout_allowed>no</timeout_allowed>
  </command>

  <active-response>
    <command>local-alert</command>
    <location>local</location>
    <level>7</level>
  </active-response>

(<level> is the manager's trigger floor; per-endpoint LOG_LEVEL/NOTIFY_LEVEL
are tuned in /etc/wazuh-endpoint-notify.conf.)

Then restart the agent:  systemctl restart wazuh-agent
Test:  run `secstatus`, or trigger an alert and watch /var/log/wazuh-notify/alerts.log
----------------------------------------------------------------------
EOF
