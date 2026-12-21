#!/bin/bash
set -e

if [ "$EUID" -ne 0 ]; then
    echo "Please run as root (sudo ./uninstall.sh)"
    exit 1
fi

echo "Removing helper scripts from /usr/local/bin/..."
rm -f /usr/local/bin/node-status.sh
rm -f /usr/local/bin/skywarn-replay.sh
rm -f /usr/local/bin/skywarn-full.sh
rm -f /usr/local/bin/local-weather.sh

echo "Cleaning up temporary audio files..."
rm -rf /tmp/asl-tts-* /tmp/skywarn_desc_*.ulaw

CUSTOM_RPT="/etc/asterisk/custom/rpt.conf"
if [ -f "$CUSTOM_RPT" ]; then
    echo "Removing DTMF mappings from $CUSTOM_RPT..."
    sed -i '/^79 = cmd,\/usr\/local\/bin\/node-status\.sh$/d' "$CUSTOM_RPT"
    sed -i '/^85 = cmd,\/usr\/local\/bin\/skywarn-replay\.sh$/d' "$CUSTOM_RPT"
    sed -i '/^860 = cop,24$/d' "$CUSTOM_RPT"
    sed -i '/^861 = cmd,\/usr\/local\/bin\/skywarn-full\.sh 1$/d' "$CUSTOM_RPT"
    sed -i '/^862 = cmd,\/usr\/local\/bin\/skywarn-full\.sh 2$/d' "$CUSTOM_RPT"
    sed -i '/^87 = cmd,\/usr\/local\/bin\/local-weather\.sh$/d' "$CUSTOM_RPT"
fi

echo "Reloading Asterisk app_rpt..."
asterisk -rx "module reload app_rpt.so"

echo ""
echo "Uninstall complete! All custom scripts and DTMF commands have been removed."
