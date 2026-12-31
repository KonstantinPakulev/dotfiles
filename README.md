# dotfiles

Personal machine bootstrap and config management. One command sets up a new
machine: developer tools, GitHub authentication (gh CLI + SSH), OpenCode,
tmux/nvim/zellij configs — all idempotent, safe to re-run any time.

Dotfiles owns **host presence and machine maintenance**: host tools, host
OpenCode config, and host skills (including future machine health-check agents
and skills). The host is OpenCode-only; Claude Code host installation and
config are retired.

## Ownership

| Owner | Responsibility |
|---|---|
| `dotfiles` | Host presence: host shell/tools, host OpenCode config/skills, machine-maintenance agents/skills. |
| `coordinator` | Shared agent runtime layer (`/opt/agent`), sanitized public common OpenCode config and orchestration skills, role profiles, pinned CLI versions. |
| component repos | Project `AGENTS.md`, `.agents/skills/`, project MCP config and repo tooling. |
| broker / fleet #4 | Per-task credentials, provider/model config and routing, GitHub App tokens, task specs. |

Anything in `dotfiles-private` (providers, proxy/machine values, SSH config,
auth stores, legacy Claude memory/settings, OpenClaw wiring) is **host-only and
never exported**. There is no build-time dotfiles export for containers and no
dotfiles runtime install inside agent containers. Provider/model definitions
and credentials are deferred to fleet #4; the shared agent layer stays
public-only for now.

See the fleet decision:
[Shared agent runtime layer](https://github.com/KonstantinPakulev/fleet/blob/main/notes/decisions/agent-runtime-layer.md).

## Managed files

| Repo file                          | Deployed to                            |
|------------------------------------|----------------------------------------|
| `bashrc`                           | `~/.bashrc` (symlink)                  |
| `bash_profile`                     | `~/.bash_profile` (symlink)            |
| `tmux.conf`                        | `~/.tmux.conf` (symlink)               |
| `config/nvim/`                     | `~/.config/nvim` (symlink)             |
| `config/zellij/`                   | `~/.config/zellij` (symlink)           |
| `config/yazi/`                     | `~/.config/yazi` (symlink; plugin contents ignored) |
| `skills/`                          | `~/.agents/skills` (symlink)           |
| `docker/config.json`               | `~/.docker/config.json` (symlink)      |
| `docker/docker-credential-ghcr`    | `~/.local/bin/docker-credential-ghcr` (symlink) |
| `config/opencode/opencode.jsonc`   | `~/.config/opencode/opencode.jsonc` (generated, see below) |
| (private) `openclaw/providers.patch.json5` | `~/.openclaw/openclaw.json` (deep-merged, see below) |

Everything under `config/<app>/` mirrors the XDG layout: it deploys to
`~/.config/<app>/`.

`skills/` is not app config: it is linked to the canonical `~/.agents/skills`
path, which OpenCode reads directly. Container layouts also keep a
`~/.claude/skills` compatibility adapter, but the host needs only the canonical
link.

## Prerequisites

- **git** — everything else the installer can set up itself (sudo-less
  machines degrade gracefully, see FAQ).
- macOS only: Xcode CLT (`xcode-select --install`) and
  [Homebrew](https://brew.sh).

## Quickstart

```bash
git clone git@github.com:KonstantinPakulev/dotfiles ~/src/infrastructure/dotfiles
cd ~/src/infrastructure/dotfiles
./install.sh              # interactive
./install.sh --yes        # non-interactive (containers, CI)
./install.sh --proxy=http://localhost:8888   # route downloads through a proxy
```

What it does, in order:

1. **Tools** — installs gh, tmux (≥ 3.3 checked; pinned to 3.5a on macOS,
   see FAQ), nvim, jq, yazi (+ `ya`), sshfs,
   lazydocker (skipped when Docker is absent), zellij,
   JetBrainsMono Nerd Font,
   opencode via brew (macOS) or apt/official tarballs (Linux). macOS SSHFS
   requires a prior macFUSE + SSHFS installation; the installer only warns
   when it is missing. See `install/tools.sh`.
2. **GitHub auth** — if unauthenticated, prints a single-shot
   `gh auth login` command to run, then re-run the installer.
3. **SSH** — generates an ed25519 key if missing, pins GitHub's published
   host keys (no trust-on-first-use), adds the `github.com` block to
   `~/.ssh/config`, registers the key via gh on first use.
4. **Private layer** — clones/pulls
   [`dotfiles-private`](https://github.com/KonstantinPakulev/dotfiles-private)
   next to this repo (or `~/dotfiles-private`); skipped with a warning when
   unavailable. Override the location with `DOTFILES_PRIVATE_DIR`.
5. **Links** — symlinks the table above into `$HOME`, clones tpm, and wires
   the private ssh fragments. Existing files are
   never silently overwritten: you get `[b]ackup/[d]iff/[k]eep/[A]ll/[q]uit`
   per file. Backups land next to the original as `<name>.backup.<timestamp>`.
6. **Yazi packages** — installs the pinned `sshfs.yazi` plugin from
   `config/yazi/package.toml` via `install/yazi-packages.sh`.
7. **OpenCode config** — see below.
8. **OpenClaw provider config** — applies the private repo's
   `openclaw/providers.patch.json5` with `openclaw config patch --file`.
   Skips cleanly when OpenClaw or the patch is absent.

## The private layer

`config/opencode/opencode.jsonc` in this repo holds only generic settings
(permissions, compaction, LSP) because this repo is public. Provider configs
(model backends) and machine-specific settings (allowed external directories)
live in the **private companion repo**
[`KonstantinPakulev/dotfiles-private`](https://github.com/KonstantinPakulev/dotfiles-private):

```
dotfiles-private/
├── opencode/
│   └── opencode.jsonc    # private counterpart: providers, permissions
├── claude/               # legacy host-only archive (memory/settings); not deployed
├── openclaw/
│   └── providers.patch.json5  # provider wiring, patched into openclaw.json
└── ssh/
    └── config.d/
        └── fleet.conf    # lab hosts: IPs, usernames, jump hosts
```

All private-layer material is host-only and never exported to containers.

When the installer finds the repo (it clones/pulls it next to this repo, or to
`~/dotfiles-private` when this repo lives at `~/dotfiles`), the public and
private OpenCode configs are deep-merged with jq into the generated real file
`~/.config/opencode/opencode.jsonc` — marked "generated", do not edit. Without
the private repo, the public config is symlinked as-is.

OpenClaw is handled differently: `install/openclaw-config.sh` applies
`openclaw/providers.patch.json5` with `openclaw config patch --file`, a
deep-merge that never replaces the whole local config and never sets the
default model. Credentials stay in OpenClaw/OpenCode auth stores or local
0600 secret files, never in either repo.

SSH fragments work differently — no merging, pure registration: the
installer symlinks `ssh/config.d/*.conf` into `~/.ssh/config.d/` and
guarantees a single `Include ~/.ssh/config.d/*` line at the top of
`~/.ssh/config`. Your hand-tuned main config is never rewritten; network
topology and usernames stay out of the public repo.

The generated output lives outside any repository, so merged content can
never be accidentally committed.

## Updating

```bash
git -C ~/src/infrastructure/dotfiles pull
./install.sh                    # idempotent; re-syncs the private layer itself
# or granular:
./install/opencode-config.sh    # regenerate merged opencode config
./install/openclaw-config.sh    # apply private OpenClaw provider patch
./install/link.sh               # pick up newly added mappings
./install/yazi-packages.sh      # install packages pinned in config/yazi/package.toml
./install/tools.sh              # only when you want tool upgrades
```

## Yazi SSHFS

Run `yazi`, then press `M s` (uppercase `M`, then `s`) to open the SSHFS
menu. Choose `m` to mount a host and jump into it, `u` to unmount, or `t` to
open an SSH terminal. The installer generates `~/.local/share/yazi/sshfs.list`
from the private SSH fragments because the plugin only enumerates literal
`Host` entries from the main `~/.ssh/config`. OpenSSH still resolves `Include`
and `Match` rules when connecting. Mounts default to `~/mnt/<host>`; use
Yazi's normal copy and paste operations between local and remote tabs.

SSHFS must be installed separately. On macOS, use the official
[macFUSE](https://macfuse.github.io/) and
[SSHFS](https://github.com/macfuse/macfuse/wiki/File-Systems-%E2%80%90-SSHFS)
releases; apt-based Linux installations are handled by `install/tools.sh`.

## Machine-specific settings

Shared configs ship a universal interactive baseline (history, completion,
colored prompt, core aliases); per-machine tweaks go into gitignored locals:

- `~/.bashrc.local` — sourced at the end of `~/.bashrc`
- `~/.bash_profile.local` — sourced at the end of `~/.bash_profile`
  (nvm, pyenv, machine PATH entries belong here)

The installer also writes `~/.config/dotfiles/locations.sh`, a generated
machine-local fragment sourced by `~/.bashrc`:

```sh
export DOTFILES_DIR=/path/to/dotfiles
export DOTFILES_PRIVATE_DIR=/path/to/dotfiles-private
```

Tools that need the checkouts (the installer, Summertime's `env` discovery)
read these variables first and fall back to `~/dotfiles` and
`~/dotfiles-private`. Re-run `./install/locations.sh` after moving a checkout.

## FAQ

**Why `--insecure-storage` for gh?**
macOS Keychain ACLs allow token reads from Terminal.app but silently deny
them from iTerm2/tmux/opencode-spawned shells (exit 36, empty token).
`--insecure-storage` keeps the token in `~/.config/gh/hosts.yml` (0600)
instead. Note: never run `gh auth refresh` afterwards — it re-enrolls the
token into Keychain; re-login single-shot instead.

**Why does the installer pass `--no-modify-path` to opencode's installer?**
PATH is exported by our managed `~/.bashrc`. The official installer would
otherwise append its own export line into `~/.bashrc` — which is a symlink
into this repo.

**Icons render wrong (`_` or tofu boxes)?**
Two distinct failures with different fixes. An `_` on *everything*
inside tmux means tmux classified your client as non-UTF-8
(`client_utf8`) because the login shell has no locale — stock macOS
sshd sessions start without one. The managed `bashrc` exports
`en_US.UTF-8` when unset: start a fresh login shell and restart tmux.
Tofu boxes `□` on icon glyphs (nvim/yazi/status bar) are a font matter:
icon glyphs live in the Unicode Private Use Area, which only Nerd Fonts
implement — when no Nerd Font exists on the rendering device, fallback
chains find nothing to substitute and draw `.notdef` (ordinary text is
unaffected and always falls back fine). The installer provisions
JetBrainsMono Nerd Font on this machine so local sessions render; for
remote work, install a Nerd Font on whichever device runs your terminal
app — on Linux/macOS having it installed usually suffices even without
selecting it in the app's settings.

**tmux complains about `allow-passthrough`?**
That option needs tmux ≥ 3.3. Ubuntu 22.04 ships 3.2a: either enable
backports/a PPA or build from source (needs `libevent-dev ncurses-dev
bison pkg-config`). macOS Homebrew is always current.

**Why is tmux pinned to 3.5a on macOS?**
Newer releases emit pane diffs in a way that renders poorly over SSH to
Termius on iPad: random jitter whenever a TUI repaints and gray flash
rectangles at nvim scroll boundaries (verified against 3.7c; 3.5a is
clean with identical config and client). The installer therefore builds
3.5a from the official tarball into `~/.local/opt/tmux-3.5a` and shadows
brew's binary via `~/.local/bin/tmux`, which the managed bashrc places
first on PATH. To experiment with a newer version anyway, remove that
shadow symlink.

**Machines without sudo?**
Every apt touchpoint probes privilege first: running as root, or sudo usable
without a password, or an interactive TTY (where sudo may prompt). With none
of those, the installer degrades instead of aborting: **gh** and **jq** fall
back to official release binaries in `~/.local/bin` (nvim/yazi/lazydocker
already install that way); **tmux**, **yazi** (unzip missing) and fonts
(fontconfig missing) are skipped with a warning — hints for building tmux
from source are above. Set `DOTFILES_NO_SUDO=1` to force the user-local path
even where sudo exists (rehearsals, restricted CI). Everything after the
tools stage (GitHub auth, SSH keys, linking, private layer) never needs root.

**Uninstall?**
There is no uninstall script — removal is intentionally manual so nothing
deletes files without you looking at them:

```bash
rm ~/.bashrc ~/.bash_profile ~/.tmux.conf ~/.config/nvim \
   ~/.config/zellij ~/.config/yazi ~/.config/opencode/opencode.jsonc \
   ~/.agents/skills  # symlinks / generated file
ls ~ ~/.config | grep backup             # review .backup.<timestamp> files,
                                         # restore any you want back
rm -rf ~/src/infrastructure/dotfiles-private  # private layer clone (or its sibling)
gh auth logout --hostname github.com     # drop the gh token
```

## Security notes

- Private-layer material (`dotfiles-private/**`: SSH config/keys, Claude
  memory/settings, provider definitions, OpenClaw wiring, auth stores) stays
  host-only and is never exported to the shared agent layer or containers.
- GitHub host keys are pinned from `api.github.com/meta` before first SSH
  contact; hardcoded fallback constants should match
  [GitHub's published fingerprints](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints).
- A defensive [.gitignore](.gitignore) blocks common secret filenames
  (keys, tokens, auth files) from ever being committed here by accident.
