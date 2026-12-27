#!/usr/bin/env bash
# Build standalone Linux x86_64 and Windows x86_64 (GNU) release binaries.
# Extra arguments are passed to cargo, e.g. `./build-release.sh --offline`.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist
cargo build --release --locked "$@"
cargo build --release --locked --target x86_64-pc-windows-gnu "$@"
cp -f target/release/radio-medved-widget dist/radio-medved-widget-linux-x86_64
cp -f target/x86_64-pc-windows-gnu/release/radio-medved-widget.exe \
  dist/radio-medved-widget-windows-x86_64.exe
chmod 0755 dist/radio-medved-widget-linux-x86_64 dist/radio-medved-widget-windows-x86_64.exe
(
  cd dist
  sha256sum radio-medved-widget-linux-x86_64 radio-medved-widget-windows-x86_64.exe > SHA256SUMS
)
ls -lh dist
cat dist/SHA256SUMS
