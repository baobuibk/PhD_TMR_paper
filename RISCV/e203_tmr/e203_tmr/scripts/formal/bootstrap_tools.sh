#!/usr/bin/env bash
# Local Debian 12 toolchain; no sudo and no system package installation.
set -euo pipefail
project_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tool_root="$project_root/build/formal/tools"
mkdir -p "$tool_root/debs" "$tool_root/root"
cd "$tool_root/debs"
apt-get download yosys=0.23-6 iverilog=11.0-1.1+b1 z3=4.8.12-3.1 berkeley-abc=1.01+20221019git70cb339+dfsg-4
for package in ./*.deb; do dpkg-deb -x "$package" "$tool_root/root"; done
sha256sum ./*.deb > "$tool_root/packages.sha256"
"$tool_root/root/usr/bin/yosys" -V
"$tool_root/root/usr/bin/z3" --version
printf 'Local tool root: %s\n' "$tool_root/root"
