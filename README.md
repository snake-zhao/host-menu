# Host Menu (Pure Zsh)

A pure-shell SSH host selector for macOS Terminal / Ghostty.

一个适用于 macOS Terminal / Ghostty 的纯 Shell SSH 主机选择菜单。

## Features / 功能特性

- Auto-launch on interactive shell startup
- Arrow key selection + Enter connect + `q/ESC` skip
- `/` search with prompt and filter state display
- `e` to open and edit `hosts.tsv` directly
- Table header in menu: `USER / IP / PORT / REMARK`
- Auth flow: key-first -> password-assisted public-key install (`expect`) -> password fallback
- Does not modify your shell alias options (`alias ll=...` remains usable)

- 交互式 shell 启动时自动弹出菜单
- 支持方向键选择、回车连接、`q/ESC` 跳过
- 支持 `/` 搜索，显示过滤状态
- 支持按 `e` 直接编辑 `hosts.tsv`
- 菜单显示列标题：`USER / IP / PORT / REMARK`
- 认证流程：优先 key，失败后通过密码自动安装本机公钥（`expect`），再回退密码登录
- 不会修改你的 alias 选项（如 `alias ll=...` 仍可正常使用）

## Files / 文件说明

- `host-menu.zsh`: main script / 主脚本
- `hosts.example.tsv`: host inventory template (password masked) / 主机清单模板（密码脱敏）

## TSV Format / TSV 格式

Use tab-separated fields / 使用制表符分隔字段：

`alias<TAB>user<TAB>host<TAB>port<TAB>password<TAB>comment`

Example / 示例：

```tsv
# alias	user	host	port	password	comment
node1	root	10.0.0.11	22	MyPass123	lab node 1
node2	admin	10.0.0.12	22		staging vm
```

## Install / 安装步骤

```bash
mkdir -p ~/.config/host-menu
cp host-menu.zsh ~/.config/host-menu/host-menu.zsh
cp hosts.example.tsv ~/.config/host-menu/hosts.tsv
chmod 700 ~/.config/host-menu/host-menu.zsh
chmod 600 ~/.config/host-menu/hosts.tsv
```

Add this block to `~/.zshrc` / 将以下内容加入 `~/.zshrc`：

```zsh
# Auto-launch SSH host menu on each interactive shell
if [[ -o interactive && -z "${HOST_MENU_SUPPRESS:-}" ]]; then
  export HOST_MENU_SUPPRESS=1
  if [[ -r "$HOME/.config/host-menu/host-menu.zsh" ]]; then
    source "$HOME/.config/host-menu/host-menu.zsh"
  fi
  unset HOST_MENU_SUPPRESS
fi
```

## Keybindings / 快捷键

- `↑/↓`: move selection / 上下移动
- `Enter`: connect / 连接
- `/`: search keyword (empty input clears filter) / 搜索（空输入清空过滤）
- `e`: edit hosts file / 编辑 hosts 文件
- `q` or `ESC`: skip menu / 跳过菜单

## Security Notes / 安全说明

- `password` is plain text in TSV. Keep file mode `600`.
- Prefer migrating hosts to key-based auth after first successful login; the script can install `~/.ssh/id_ed25519.pub` automatically when a password is present in `hosts.tsv`.
- Requires `zsh`, `ssh`, `ssh-copy-id`, and `expect` on macOS.

- `password` 以明文保存在 TSV，请确保文件权限为 `600`。
- 建议首次连通后尽快迁移为 key 免密登录；当 `hosts.tsv` 中存在密码时，脚本可自动安装 `~/.ssh/id_ed25519.pub`。
- 依赖 macOS 自带或可用的 `zsh`、`ssh`、`ssh-copy-id`、`expect`。
