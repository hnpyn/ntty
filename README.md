# ntty

n's teletype. 当其无，有器之用。

macOS 上的极简终端：Swift/AppKit 壳 + [libghostty](https://github.com/ghostty-org/ghostty)。  
单进程单窗口，无标签、无分屏、无内建 SSH——需要新窗口就再开一个 ntty。

## 要求

- macOS 13+
- Xcode Command Line Tools（Swift、`sips`、`iconutil`、`codesign`）
- [Zig](https://ziglang.org/) 0.16+（`brew install zig`）

## 安装

```bash
git clone https://github.com/hnpyn/ntty.git
cd ntty

# 拉取并编译 vendored libghostty（首次较久）
./vendor/setup.sh

# release bundle → ~/Applications/ntty.app
make install
```

打开：

```bash
open ~/Applications/ntty.app
```

仅本地试跑、不写入 Applications：

```bash
make run
```

> `vendor/ghostty/` 不进 git。换机器或清掉 vendor 后，重新跑 `./vendor/setup.sh`。  
> 若依赖拉取失败（例如网络限制），可再试 `./vendor/fetch_deps.sh`（按需改其中的代理与路径）。

## 配置

可选，Ghostty 语法：

```
~/.config/ntty/config
```

常用项与 Ghostty 相同，例如 `background-opacity`、`background-blur`、`window-decoration`、`font-family`、keybind 等。说明见 [Ghostty 配置文档](https://ghostty.org/docs/config)。

## Make 目标

| 目标 | 作用 |
|------|------|
| `make vendor` | 仅重建 `libghostty.a` |
| `make release` | `swift build -c release` |
| `make bundle` | 生成 `dist/ntty.app` |
| `make install` | 安装到 `~/Applications/ntty.app` |
| `make run` | 打包并打开 `dist/ntty.app` |
| `make clean` | 清理 `.build` / `dist` |

## 设计取舍

- **有**：PTY、Metal 渲染、字体、IME、keybind、剪贴板确认（粘贴防护 / OSC 52）、透明与模糊窗口等，能力来自 libghostty
- **无**：标签、分屏、会话恢复、内建复用器——刻意不做；`new_window` / `new_tab` 会再拉起一个 ntty 进程

## 许可

MIT。终端核心来自 Ghostty（见其仓库许可）。
