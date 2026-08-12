#!/bin/zsh
# Fetch zig deps that fail behind a proxy/firewall: download via curl
# (proxy), insert into zig's global cache via `zig fetch <file>`.
# Iterate until converged. Override the proxy with NTTY_PROXY.
set -u
VENDOR="$(cd "$(dirname "$0")" && pwd)"
cd "$VENDOR/ghostty"
PROXY="${NTTY_PROXY:-http://127.0.0.1:7897}"
TMP=$(mktemp -d)
for round in 1 2 3 4 5 6 7 8; do
  echo "=== round $round ==="
  out=$(env -u http_proxy -u https_proxy -u all_proxy zig build --fetch -Demit-xcframework -Dxcframework-target=native 2>&1)
  rc=$?
  urls=$(echo "$out" | grep -oE 'https://[^"]+|git\+https://[^"]+' | sort -u)
  if [ -z "$urls" ]; then
    if [ $rc -eq 0 ]; then echo "CONVERGED"; echo "$out" | tail -5; else
      echo "zig build --fetch failed with no fetchable URLs (not a download issue):"
      echo "$out" | tail -10; exit 1
    fi
    break
  fi
  echo "$urls"
  echo "$urls" | while read -r url; do
    case "$url" in
      git+https://*)
        # git+https://github.com/o/r#commit or ?ref=...#commit
        base=${url#git+}; commit=${base##*#}; repo=${base%%#*}; repo=${repo%%\?*}
        dl="${repo%.git}/archive/${commit}.tar.gz"
        ;;
      *) dl="$url" ;;
    esac
    f="$TMP/$(echo "$dl" | md5).tar.gz"
    echo "fetching $dl"
    curl -sfL -x "$PROXY" -o "$f" "$dl" || curl -sfL -o "$f" "$dl" || { echo "DOWNLOAD FAILED: $dl"; continue; }
    env -u http_proxy -u https_proxy -u all_proxy zig fetch "$f" >/dev/null && echo "  cached OK" || echo "  zig fetch FAILED"
  done
done
