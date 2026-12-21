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

read -rp "Enter your Call Sign for *87 voice ID (e.g., W0ABC): " RAW_CALL
CALLSIGN=$(echo "${RAW_CALL^^}" | sed 's/[^A-Z0-9]//g' | sed 's/./& /g' | xargs)
if [ -z "$CALLSIGN" ]; then
    echo "Invalid call sign. Exiting."
    exit 1
fi

read -rp "Enter your Town/Area Name for *87 weather (e.g., Spring Valley): " LOCATION_NAME
LOCATION_NAME="${LOCATION_NAME:-your area}"

read -rp "Enter your Latitude (e.g., 43.6869): " LAT
read -rp "Enter your Longitude (e.g., -92.3885): " LON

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

echo "Installing /usr/local/bin/local-weather.sh..."
cat <<EOF > /usr/local/bin/local-weather.sh
#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export USER="asterisk"
export LOGNAME="asterisk"
export HOME="/var/lib/asterisk"
cd /tmp || exit 1

NODE="$NODE"
CALLSIGN="$CALLSIGN"
VOICE="en_US-ryan-low.onnx"

MSG=\$(python3 - <<'PY'
import http.client
import json

HEADERS = {
    "User-Agent": "(AllStarLink3-Weather, amateur-radio)",
    "Accept": "application/geo+json"
}

def get_json(path):
    conn = http.client.HTTPSConnection("api.weather.gov", timeout=8)
    conn.request("GET", path, headers=HEADERS)
    res = conn.getresponse()
    data = json.loads(res.read().decode("utf-8"))
    conn.close()
    return data

try:
    pts = get_json("/points/${LAT},${LON}")["properties"]
    stations_path = "/" + pts["observationStations"].split("api.weather.gov/", 1)[1]
    stations = get_json(stations_path)["features"]

    obs = None
    station_name = "${LOCATION_NAME} area"
    for st in stations[:3]:
        sid = st["properties"]["stationIdentifier"]
        candidate = get_json(f"/stations/{sid}/observations/latest")["properties"]
        if candidate.get("temperature", {}).get("value") is not None:
            obs = candidate
            station_name = st["properties"].get("name") or sid
            break

    parts = [f"Current conditions near ${LOCATION_NAME}, from {station_name}."]
    if obs:
        temp_c = obs.get("temperature", {}).get("value")
        desc = obs.get("textDescription") or ""
        wind_kmh = obs.get("windSpeed", {}).get("value")
        chill_c = obs.get("windChill", {}).get("value")

        if desc:
            parts.append(f"{desc}.")
        if temp_c is not None:
            temp_f = round((temp_c * 9 / 5) + 32)
            parts.append(f"Temperature {temp_f} degrees.")
        if chill_c is not None:
            chill_f = round((chill_c * 9 / 5) + 32)
            if temp_c is None or abs(chill_f - round((temp_c * 9 / 5) + 32)) >= 3:
                parts.append(f"Wind chill {chill_f} degrees.")
        if wind_kmh is not None and wind_kmh > 0:
            wind_mph = round(wind_kmh * 0.621371)
            parts.append(f"Wind {wind_mph} miles per hour.")

    fc_path = "/" + pts["forecast"].split("api.weather.gov/", 1)[1]
    fc = get_json(fc_path)["properties"]["periods"][:2]
    for p in fc:
        parts.append(f"{p['name']}: {p['shortForecast']}, with a temperature near {p['temperature']} degrees.")

    print(" ".join(parts))
except Exception:
    print("Unable to retrieve National Weather Service data at this time.")
PY
)

FULL_MSG="\${CALLSIGN}. \${MSG}"
sleep 1
/usr/bin/asl-tts -n "\$NODE" -v "\$VOICE" -t "\$FULL_MSG" -p >/dev/null 2>&1
EOF

chmod +x /usr/local/bin/node-status.sh /usr/local/bin/skywarn-replay.sh /usr/local/bin/skywarn-full.sh /usr/local/bin/local-weather.sh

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
87 = cmd,/usr/local/bin/local-weather.sh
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
echo "  *87  - Local NWS weather & forecast"
