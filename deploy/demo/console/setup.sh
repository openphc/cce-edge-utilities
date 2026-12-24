#!/usr/bin/env bash
# One-time setup of the console on the demo server, as its user (sudo for systemd):
#
#   - the control folder the console shares with the demo-control service,
#   - the console's password, if there is none yet: ~/demo/console-password (mode 600), and its hash
#     for Caddy, ~/demo/console-auth.caddy,
#   - the demo-control service, which runs the console's jobs (control.sh) as this user.
#
#   deploy/demo/console/setup.sh
#   deploy/demo/console/setup.sh --new-password
set -eu
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
DEMO_HOME=$(cd -- "$HERE/../../../.." && pwd)
CONTROL=$DEMO_HOME/control
AUTH=$DEMO_HOME/console-auth.caddy
PASSWORD=$DEMO_HOME/console-password
USER_NAME=$(id -un)

mkdir -p "$CONTROL"
chmod 700 "$CONTROL"

if [ ! -f "$AUTH" ] || [ "${1:-}" = "--new-password" ]; then
  umask 077
  head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 16 > "$PASSWORD"
  hash=$({ cat "$PASSWORD"; echo; } | docker run --rm -i caddy:2.10-alpine caddy hash-password)
  echo "demo $hash" > "$AUTH"
  echo "new password in $PASSWORD (user: demo)"
fi

sudo tee /etc/systemd/system/demo-control.service >/dev/null <<UNIT
[Unit]
Description=Runs the CCE Edge demo console's jobs (reset, privacy check)

[Service]
Type=oneshot
User=$USER_NAME
Environment=CONTROL_DIR=$CONTROL
ExecStart=$HERE/control.sh
UNIT

sudo tee /etc/systemd/system/demo-control.path >/dev/null <<UNIT
[Unit]
Description=Watches for the CCE Edge demo console's job requests

[Path]
PathExists=$CONTROL/request
Unit=demo-control.service

[Install]
WantedBy=multi-user.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable --now demo-control.path
echo "demo-control: $(systemctl is-active demo-control.path)"
