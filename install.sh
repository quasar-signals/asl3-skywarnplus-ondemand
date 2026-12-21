#!/bin/bash
set -e

if [ "$EUID" -ne 0 ]; then
    echo "Please run as root (sudo ./install.sh)"
    exit 1
fi

read -rp "Enter your AllStarLink 3 Node Number: " NODE
if ! [[ "$NODE" =~ ^[0-9]+$ ]]; then
    echo "Invalid node number. Exiting."
    exit 1
fi

echo "Cleaning up any stale temporary TTS files..."
rm -rf /tmp/asl-tts-* /tmp/skywarn_desc_*.ulaw

echo "Installing /usr/local/bin/node-status.sh..."
cat <<EOF > /usr/local/bin/node-status.sh
#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export USER="asterisk"
export LOGNAME="asterisk"
export HOME="/var/lib/asterisk"
cd /tmp || exit 1

NODE="$NODE"
VOICE="en_US-ryan-low.onnx"

RAW=\$(/usr/sbin/asterisk -rx "rpt nodes \$NODE" 2>/dev/null)
CONNECTED=\$(echo "\$RAW" | tr ',' '\n' | grep -oE '[0-9]{4,7}' | grep -v "^\${NODE}\$" | sort -u)

NODE_SPACED=\$(echo "\$NODE" | sed 's/./& /g')

if [ -z "\$CONNECTED" ]; then
    MSG="Node \${NODE_SPACED} has no active connections."
else
    LIST=\$(echo "\$CONNECTED" | sed 's/./& /g' | paste -sd "," - | sed 's/,/, and /g')
    MSG="Node \${NODE_SPACED} is connected to node \${LIST}."
fi

sleep 1
/usr/bin/asl-tts -n "\$NODE" -v "\$VOICE" -t "\$MSG" -p >/dev/null 2>&1
EOF

echo "Installing /usr/local/bin/skywarn-replay.sh..."
cat <<EOF > /usr/local/bin/skywarn-replay.sh
#!/bin/bash
NODE="$NODE"
TAIL_AUDIO="/var/lib/skywarnplus-ng/data/wx-tail"

if [ -s "\${TAIL_AUDIO}.wav" ]; then
    /usr/sbin/asterisk -rx "rpt localplay \$NODE \$TAIL_AUDIO"
else
    /usr/sbin/asterisk -rx "rpt localplay \$NODE /var/lib/skywarnplus-ng/SOUNDS/no_alerts" 2>/dev/null || true
fi
EOF

echo "Installing /usr/local/bin/skywarn-full.sh..."
cat <<EOF > /usr/local/bin/skywarn-full.sh
#!/bin/bash
cd /tmp || exit 1

NODE="$NODE"
INDEX="\${1:-1}"
BIN="/var/lib/skywarnplus-ng/venv/bin/skywarnplus-ng"
CFG="/etc/skywarnplus-ng/config.yaml"
STATE="/var/lib/skywarnplus-ng/data/state.json"
DESC_FILE="/var/lib/skywarnplus-ng/descriptions/describe.ulaw"

COUNT=\$(python3 -c '
import json
try:
    data = json.load(open("'"\$STATE"'"))
    alerts = data.get("active_alerts") or data.get("alerts") or []
    print(len(alerts) if isinstance(alerts, list) else len(alerts.keys()))
except Exception:
    print(0)
')

if [ "\$INDEX" -gt "\$COUNT" ] || [ "\$COUNT" -eq 0 ]; then
    /usr/sbin/asterisk -rx "rpt localplay \$NODE /var/lib/skywarnplus-ng/SOUNDS/no_alerts" 2>/dev/null || true
    exit 0
fi

"\$BIN" describe "\$INDEX" --config "\$CFG" >/dev/null 2>&1
if [ -s "\$DESC_FILE" ]; then
    cp "\$DESC_FILE" "/tmp/skywarn_desc_\${INDEX}.ulaw"
    /usr/sbin/asterisk -rx "rpt localplay \$NODE /tmp/skywarn_desc_\${INDEX}"
fi
EOF

chmod +x /usr/local/bin/node-status.sh /usr/local/bin/skywarn-replay.sh /usr/local/bin/skywarn-full.sh

echo "Configuring /etc/asterisk/custom/rpt.conf..."
mkdir -p /etc/asterisk/custom
touch /etc/asterisk/custom/rpt.conf

if grep -q "skywarn-replay.sh" /etc/asterisk/custom/rpt.conf; then
    echo "Custom DTMF functions already present in /etc/asterisk/custom/rpt.conf — skipping append."
else
    cat <<'EOF' >> /etc/asterisk/custom/rpt.conf

[functions](+)
79 = cmd,/usr/local/bin/node-status.sh
85 = cmd,/usr/local/bin/skywarn-replay.sh
860 = cop,24
861 = cmd,/usr/local/bin/skywarn-full.sh 1
862 = cmd,/usr/local/bin/skywarn-full.sh 2
EOF
fi

echo "Reloading Asterisk app_rpt..."
asterisk -rx "module reload app_rpt.so"

echo ""
echo "Installation complete for node $NODE!"
echo "  *79  - Node connection status (Ryan voice)"
echo "  *85  - Quick weather alert summary + counties"
echo "  *861 - Full NWS alert #1"
echo "  *862 - Full NWS alert #2"
echo "  *860 - Stop playback"
