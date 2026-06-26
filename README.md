# wazuh-endpoint-notify

Give each [Wazuh](https://wazuh.com) agent a **local "protection history"** — like the console a local EDR/antivirus shows you — plus optional desktop notifications, driven entirely by your existing Wazuh deployment.

Wazuh is centralized: the agent forwards events, the **manager** decides what's an alert, and everything lives on the manager's dashboard. That's great for a SOC but means the endpoint itself can't tell you "here's what happened on *this* machine." `wazuh-endpoint-notify` closes that gap: the manager pushes qualifying alerts back down to the originating endpoint (via Active Response), where they're logged locally, optionally popped as a desktop notification, and viewable any time with a `secstatus` command.

```
$ secstatus
Wazuh endpoint status — laptop

  Agent        connected   (last check-in: 2026-06-26T10:31:02+0100)
  FIM          on
  Rootcheck    on
  SCA          on
  Inventory    on
  Quarantine   1 file(s) — /var/ossec/quarantine

Alerts: 7 total   critical 1  high 2  medium 4

2026-06-26T10:30:11 [L12] rule 87105 (virustotal): VirusTotal: Alert - /home/me/Downloads/x - 65 engines | /home/me/Downloads/x
2026-06-26T09:14:55 [L7]  rule 550 (syscheck): Integrity checksum changed | /etc/hosts
...
```

## How it works

```
event on endpoint ──> wazuh-agent ──> manager (rules decide alert + level)
                                          │
                  level >= trigger floor  │  Active Response (location=local)
                                          ▼
                                   endpoint runs local-alert.sh
                                          ├─ append to local alert log
                                          └─ desktop notification (if level high enough)
                                                 viewable via `secstatus`
```

Latency is ~1–2s (effectively real-time). If the endpoint is offline, events queue on the agent and surface when it reconnects.

## Requirements

- A Wazuh agent (4.x) enrolled to a manager you control.
- `jq` on the endpoint (the Active Response script parses the alert JSON).
- `libnotify` / `notify-send` for desktop popups (optional — the log works without it).

## Install (Linux)

On the **endpoint**:

```bash
git clone https://github.com/alitheg/wazuh-endpoint-notify
cd wazuh-endpoint-notify/linux
sudo ./install.sh
```

On the **Wazuh manager**, add the blocks from [`manager/active-response.xml`](manager/active-response.xml) to `/var/ossec/etc/ossec.conf` (inside `<ossec_config>`) and restart:

```bash
sudo systemctl restart wazuh-manager
```

Then restart the agent and check it:

```bash
sudo systemctl restart wazuh-agent
secstatus
```

## Configuration

`/etc/wazuh-endpoint-notify.conf` on each endpoint:

| Setting | Default | Meaning |
|---|---|---|
| `LOG_LEVEL` | `7` | Record alerts at this Wazuh rule level or above |
| `NOTIFY_LEVEL` | `10` | Desktop-popup threshold (keep above `LOG_LEVEL` to avoid noise) |
| `ALERT_LOG` | `/var/log/wazuh-notify/alerts.log` | The local protection history |
| `MAX_LOG_BYTES` | `5242880` | Size-based rotation (`0` disables) |
| `DESKTOP_NOTIFY` | `yes` | Toggle desktop notifications |
| `SECSTATUS_RECENT` | `15` | Default rows shown by `secstatus` |

The manager-side `<level>` is a coarse floor (it decides what gets pushed to the endpoint at all); `LOG_LEVEL`/`NOTIFY_LEVEL` then tune behaviour per machine.

## `secstatus`

```
secstatus            # status + recent alerts
secstatus -n 50      # last 50 alerts
secstatus -a         # full log
secstatus --no-color
```

## Platforms

- **Linux** — supported (this directory).
- **Windows** — planned (`windows/`): PowerShell Active Response script, native toast notifications, `secstatus.ps1`.

## Security notes

- The Active Response script runs as root on the endpoint and only ever **reads** the alert and **appends** to a log / sends a notification — it takes no remediating action.
- Desktop notifications are dispatched to active graphical sessions via that user's D-Bus; no alert content leaves the machine.

## License

MIT — see [LICENSE](LICENSE).
