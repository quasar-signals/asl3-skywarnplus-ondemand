# On-Demand Weather Alerts & Ryan TTS Node Status for AllStarLink 3

A lightweight, update-safe set of Bash helper scripts and DTMF mappings for **AllStarLink 3 (ASL3)** and **SkywarnPlus-NG**.

| DTMF Code | Action |
| :--- | :--- |
| **`*79`** | **Node Status:** Ryan announces connected nodes (works even when `telemdefault = 0`) |
| **`*85`** | **Quick Weather Summary:** Plays pre-rendered `wx-tail.wav` alert titles + affected counties |
| **`*861`** | **Full Alert #1:** Generates and reads the full NWS description for Active Alert #1 |
| **`*862`** | **Full Alert #2:** Generates and reads the full NWS description for Active Alert #2 |
| **`*860`** | **Stop Playback:** Immediately flushes/stops active telemetry audio (`cop,24`) |

All DTMF mappings are appended to `[functions](+)` inside `/etc/asterisk/custom/rpt.conf` so AllStarLink 3 package updates never overwrite your configuration.

## Prerequisites
* **AllStarLink 3 (ASL3)** running on Debian with `asl3-tts` / Piper voices (`en_US-ryan-low.onnx`)
* **SkywarnPlus-NG** installed (`/var/lib/skywarnplus-ng/`)

## Quick Install

1. Download and run the interactive installer (it will prompt for your AllStar node number):
   ```bash
   git clone https://github.com/quasar-signals/asl3-skywarnplus-ondemand.git
   cd asl3-skywarnplus-ondemand
   sudo ./install.sh
   ```
2. *(Optional)* To include county names in the `*85` quick summary (`wx-tail.wav`), verify `/etc/skywarnplus-ng/config.yaml` has:
   ```yaml
   alerts:
     tail_message: true
     tail_message_counties: true
     with_county_names: true
   ```
   Then restart SkywarnPlus-NG:
   ```bash
   sudo systemctl restart skywarnplus-ng
   ```
## Uninstall
To cleanly remove the scripts and DTMF mappings:
```bash
cd asl3-skywarnplus-ondemand
sudo ./uninstall.sh
```


## Disclaimer
These scripts are provided as-is for educational and amateur radio experimentation. Always back up your `/etc/asterisk/` configuration before making changes—use at your own risk.

## Credits
* Built to pair with [SkywarnPlus-NG](https://github.com "hardenedpenguin/SkywarnPlus-NG GitHub") by `hardenedpenguin` and AllStarLink 3 (`asl3-tts`).
