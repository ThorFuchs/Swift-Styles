#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs client 10 in its three configurations, each with its own build directory, and compares the role
# matrices with the recorded ones in Docs/DiagramProfile.
#   check-diagram-profile.sh <work directory> [<Swift-Styles commit on GitHub>]
# With a commit, a copy of the client outside this checkout takes Swift-Styles from GitHub.
set -euo pipefail
styles=$(cd "$(dirname "$0")/.." && pwd)
work=$(mkdir -p "$1" && cd "$1" && pwd)
client="$styles/Clients/10-DiagramProfile"
unset SWIFT_STYLES_REVISION
if [ -n "${2:-}" ]; then
  export SWIFT_STYLES_REVISION="$2"
  rm -rf "$work/client" && mkdir "$work/client"
  cp -R "$client/Package.swift" "$client/Sources" "$work/client/"
  client="$work/client"
fi
# A Package.resolved of another configuration would make SwiftPM fetch that configuration's packages too.
fresh() { echo "== $1"; rm -f "$client/Package.resolved"; }
fresh portable
swift run --package-path "$client" --scratch-path "$work/build-portable" diagram-profile
python3 "$styles/Scripts/check-graph.py" "$client" default "$work/build-portable"
fresh FontResolution
swift run --package-path "$client" --scratch-path "$work/build-fonts" --traits FontResolution diagram-profile "$work/roles"
python3 "$styles/Scripts/check-graph.py" "$client" fontresolution "$work/build-fonts"
fresh "Sans pack"
swift run --package-path "$client" --scratch-path "$work/build-sans" --traits SansPack diagram-profile "$work/roles-sans"
for name in roles-before roles-after; do
  diff -u "$styles/Docs/DiagramProfile/$name.tsv" "$work/roles/$name.tsv"
  diff -u "$styles/Docs/DiagramProfile/$name.tsv" "$work/roles-sans/$name.tsv"
done
echo "role matrices equal the recorded ones"
