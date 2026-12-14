#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
mkdir -p ~/Applications
pkill -x Statbar 2>/dev/null || true
rm -rf ~/Applications/Statbar.app
cp -R build/Statbar.app ~/Applications/Statbar.app
open ~/Applications/Statbar.app
