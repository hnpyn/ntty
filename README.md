# ntty

n's teletype.[^1]

A minimal macOS terminal: a thin Swift/AppKit shell over
[libghostty](https://github.com/ghostty-org/ghostty).
One process, one window. No tabs, no splits, no built-in SSH — need another
terminal? Launch another ntty.

## Requirements

- macOS 13+
- Xcode Command Line Tools (Swift, `sips`, `iconutil`, `codesign`)
- [Zig](https://ziglang.org/) 0.16+ (`brew install zig`)

## Install

```bash
git clone https://github.com/hnpyn/ntty.git
cd ntty

# Fetch and build the vendored libghostty (slow the first time)
./vendor/setup.sh

# Release bundle → ~/Applications/ntty.app
make install
```

Launch:

```bash
open ~/Applications/ntty.app
```

Local-only run, without installing into Applications:

```bash
make run
```

> `vendor/ghostty/` is not committed. On a fresh machine (or after wiping
> vendor), re-run `./vendor/setup.sh`.
> If dependency fetching fails (e.g. network restrictions), retry with
> `./vendor/fetch_deps.sh`. It downloads deps through the proxy in
> `NTTY_PROXY` (default `http://127.0.0.1:7897`) into zig's cache.

## Configuration

Optional, Ghostty syntax:

```
~/.config/ntty/config
```

Settings are the same as Ghostty's, e.g. `background-opacity`,
`background-blur`, `window-decoration`, `font-family`, keybinds. See the
[Ghostty configuration docs](https://ghostty.org/docs/config).

## Make targets

| Target | Purpose |
|--------|---------|
| `make vendor` | Rebuild `libghostty.a` only |
| `make release` | `swift build -c release` |
| `make bundle` | Produce `dist/ntty.app` |
| `make install` | Install to `~/Applications/ntty.app` |
| `make run` | Bundle and open `dist/ntty.app` |
| `make clean` | Clean `.build` / `dist` |

## Design choices

- **Has**: PTY, Metal rendering, fonts, IME, keybinds, clipboard confirmation
  (paste protection / OSC 52), transparent and blurred windows — capabilities
  come from libghostty.
- **Doesn't have**: tabs, splits, session restore, built-in multiplexer —
  deliberately absent; `new_window` / `new_tab` spawn another ntty process.

## License

MIT. Terminal core from Ghostty (see its repository license).

[^1]: 当其无，有器之用。— "It is precisely where there is nothing that the
      usefulness of the vessel lies." (Laozi, *Tao Te Ching*, ch. 11)
