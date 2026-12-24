#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs client 12 without and with the font trait and compares its colours with Docs/ChartScales/values.tsv.
#   check-chart-scales.sh <work directory> [<Swift-Styles commit on GitHub>]
# With a commit, a copy of the client outside this checkout takes Swift-Styles from GitHub.
set -euo pipefail
styles=$(cd "$(dirname "$0")/.." && pwd)
work=$(mkdir -p "$1" && cd "$1" && pwd)
client="$styles/Clients/12-ChartScales"
unset SWIFT_STYLES_REVISION
if [ -n "${2:-}" ]; then
  export SWIFT_STYLES_REVISION="$2"
  rm -rf "$work/client" && mkdir "$work/client"
  cp -R "$client/Package.swift" "$client/Sources" "$work/client/"
  client="$work/client"
fi
# A Package.resolved of the other configuration would make SwiftPM fetch its packages too.
rm -f "$client/Package.resolved"
swift run --package-path "$client" --scratch-path "$work/build-portable" chart-scales > "$work/portable.tsv"
python3 "$styles/Scripts/check-graph.py" "$client" default "$work/build-portable"
rm -f "$client/Package.resolved"
swift run --package-path "$client" --scratch-path "$work/build-fonts" --traits FontResolution chart-scales > "$work/fonts.tsv"
for name in portable fonts; do diff -u "$styles/Docs/ChartScales/values.tsv" "$work/$name.tsv"; done
echo "chart scale colours equal the recorded ones"
