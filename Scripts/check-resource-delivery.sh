#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Loads real font families from a local server into an empty store, then reopens the store in a new
# process with the server stopped: check-resource-delivery.sh <work-dir>
set -euo pipefail
cd "$(dirname "$0")/.."
work="${1:?usage: check-resource-delivery.sh <work-dir>}"
client=Clients/11-ResourceDelivery
if [ -e "$work" ]; then echo "$work exists; name a new directory" >&2; exit 1; fi
mkdir -p "$work"
swift build --package-path "$client"
bin="$(swift build --package-path "$client" --show-bin-path)/resource-delivery"
python3 "$client/.build/checkouts/Swift-Fonts/Tools/build_delivery_index.py" export "$work/served" --family arvo --family gentium
python3 Scripts/resource-server.py "$work/served" "$work/port" "$work/requests.log" &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
"$bin" "http://127.0.0.1:$(cat "$work/port")" "$work/store"
if grep -v 'cookie=None' "$work/requests.log"; then echo "FAIL a request carried a cookie" >&2; exit 1; fi
kill "$server"; wait "$server" 2>/dev/null || true
echo "server stopped"
"$bin" --offline "$work/store"
