#!/bin/bash
# wazuh-endpoint-notify :: local-alert.sh
#
# Wazuh Active Response script. The manager pushes qualifying alerts back to the
# originating endpoint via <active-response location="local">; this script records
# them to a local log and (optionally) raises a desktop notification — giving the
# machine a local "protection history" like an EDR/AV console.
#
# Input: the alert as a single JSON object on stdin (Wazuh AR protocol).
# Requires: jq. Desktop popups additionally require libnotify (notify-send).
#
# Installed to: /var/ossec/active-response/bin/local-alert.sh  (root:wazuh, 0750)

set -u

CONF="${WEN_CONF:-/etc/wazuh-endpoint-notify.conf}"

# Defaults — overridden by the config file if present.
LOG_LEVEL=7
NOTIFY_LEVEL=10
ALERT_LOG=/var/log/wazuh-notify/alerts.log
MAX_LOG_BYTES=5242880
DESKTOP_NOTIFY=yes

# shellcheck source=/dev/null
[ -r "$CONF" ] && . "$CONF"

# AR delivers one JSON object per line on stdin.
read -r INPUT || exit 0
command -v jq >/dev/null 2>&1 || exit 0

j() { printf '%s' "$INPUT" | jq -r "$1 // empty" 2>/dev/null; }

# Only act on the trigger ("add"); ignore timeout rollbacks ("delete").
[ "$(j '.command')" = "add" ] || exit 0

LEVEL=$(j '.parameters.alert.rule.level')
[ -n "$LEVEL" ] || exit 0
case "$LEVEL" in *[!0-9]*) exit 0 ;; esac      # numeric guard
[ "$LEVEL" -ge "$LOG_LEVEL" ] || exit 0

DESC=$(j '.parameters.alert.rule.description')
RULEID=$(j '.parameters.alert.rule.id')
GROUPS=$(printf '%s' "$INPUT" | jq -r '(.parameters.alert.rule.groups // []) | join(",")' 2>/dev/null)
TS=$(j '.parameters.alert.timestamp'); [ -n "$TS" ] || TS=$(date -Iseconds)

# Best-effort context line: FIM path, VirusTotal/malware file, audit file, else a log snippet.
CTX=$(j '.parameters.alert.syscheck.path')
[ -n "$CTX" ] || CTX=$(j '.parameters.alert.data.virustotal.source.file')
[ -n "$CTX" ] || CTX=$(j '.parameters.alert.data.audit.file.name')
[ -n "$CTX" ] || CTX=$(printf '%s' "$INPUT" | jq -r '.parameters.alert.full_log // empty' 2>/dev/null | head -c 200 | tr '\n' ' ')

# --- Append to the local protection log (with simple size-based rotation) ---
LOG_DIR=$(dirname "$ALERT_LOG")
mkdir -p "$LOG_DIR" 2>/dev/null && chmod 750 "$LOG_DIR" 2>/dev/null
if [ "${MAX_LOG_BYTES:-0}" -gt 0 ] && [ -f "$ALERT_LOG" ]; then
  SIZE=$(stat -c '%s' "$ALERT_LOG" 2>/dev/null || echo 0)
  [ "$SIZE" -ge "$MAX_LOG_BYTES" ] && mv -f "$ALERT_LOG" "$ALERT_LOG.1" 2>/dev/null
fi
printf '%s [L%s] rule %s (%s): %s | %s\n' \
  "$TS" "$LEVEL" "$RULEID" "$GROUPS" "$DESC" "$CTX" >> "$ALERT_LOG"

# --- Desktop notification (high-severity only, every active graphical session) ---
[ "${DESKTOP_NOTIFY:-no}" = "yes" ] || exit 0
[ "$LEVEL" -ge "$NOTIFY_LEVEL" ] || exit 0
command -v notify-send >/dev/null 2>&1 || exit 0

if   [ "$LEVEL" -ge 12 ]; then URG=critical; ICON=security-low
elif [ "$LEVEL" -ge 10 ]; then URG=normal;   ICON=security-medium
else                          URG=low;      ICON=security-high; fi

BODY="$DESC"; [ -n "$CTX" ] && BODY="$BODY
$CTX"

for bus in /run/user/*/bus; do
  [ -S "$bus" ] || continue
  uid=$(basename "$(dirname "$bus")")
  user=$(id -nu "$uid" 2>/dev/null) || continue
  sudo -u "$user" DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
    notify-send -a "Wazuh" -u "$URG" -i "$ICON" "Security alert (level $LEVEL)" "$BODY" 2>/dev/null || true
done

exit 0
