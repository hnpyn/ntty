#!/bin/zsh
# Bootstrap the vendored libghostty for ntty.
# Clones ghostty at the pinned commit, applies ntty patches, builds the
# static library. Only needs CommandLineTools + zig 0.16+ (brew install zig).
set -euo pipefail

VENDOR="$(cd "$(dirname "$0")" && pwd)"
PIN="4d605bf0d819df901a0332bbb320dc849fdd82e4"
REPO="https://github.com/ghostty-org/ghostty.git"

if [ ! -d "$VENDOR/ghostty" ]; then
  git clone "$REPO" "$VENDOR/ghostty"
fi

cd "$VENDOR/ghostty"
git fetch --depth 1 origin "$PIN" 2>/dev/null || git fetch origin
git checkout "$PIN"

for p in "$VENDOR"/patches/*.patch; do
  echo "applying $(basename "$p")"
  if git apply --check --reverse "$p" 2>/dev/null; then
    echo "  (already applied, skipping)"
  else
    git apply --check "$p" && git apply "$p"
  fi
done

# Fetch deps. Ghostty's own mirror rejects proxied CONNECT, so fetch runs
# without proxy env; GFW-blocked transitive deps fall back to fetch_deps.sh.
env -u http_proxy -u https_proxy -u all_proxy zig build --fetch \
  -Demit-xcframework -Dxcframework-target=native || "$VENDOR/fetch_deps.sh"

rm -f zig-out/lib/libghostty.a
env -u http_proxy -u https_proxy -u all_proxy zig build \
  -Demit-xcframework -Dxcframework-target=native \
  -Demit-macos-app=false -Doptimize=ReleaseFast \
  || test -f zig-out/lib/libghostty.a

test -f "$VENDOR/ghostty/zig-out/lib/libghostty.a" && echo "OK: libghostty.a ready"
