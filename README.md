# nix-modules

Composable [home-manager](https://github.com/nix-community/home-manager)
modules for per-tool configuration — shell, editors, terminals, git tooling
and AI agent tooling — each usable on its own.

Built to be shared between a daily-driver machine configuration and
disposable cloud dev boxes, so both get the same shell, editor and terminal
setup without one depending on the other.

## Using it

```nix
{
  inputs.jskswamy.url = "github:jskswamy/nix-modules";

  # ... in a home-manager configuration:
  imports = with inputs.jskswamy.homeManagerModules; [
    tools.fish
    tools.nvim
    tools.tmux
  ];
}
```

Three ways in, and they mix freely:

| Import         | You get                                                                                     |
| -------------- | ------------------------------------------------------------------------------------------- |
| `tools.<name>` | that one tool                                                                               |
| `<group>`      | every tool in that group (`shell`, `terminal`, `editor`, `git-tools`, `agent-tools`, `ssh`) |
| `default`      | every tool                                                                                  |

Importing a module is what asks for it — there is no separate `enable = true`
to remember.

### Custom groups

A group here is nothing but a file that imports some tools. Yours works the
same way, and can cut across the groups below however you like:

```nix
# my-cloud-box.nix
{
  imports = with inputs.jskswamy.homeManagerModules.tools; [
    fish
    starship
    nvim
    tmux
  ];
}
```

Import that from as many hosts as you want.

### Tools that work together

Some tools add lines to others. hunk sets git's pager and adds two review
keys to lazygit; delta and difftastic add their diff settings to git (delta
also adds lazygit's diff renderer); starship ships a small file that tweaks
its prompt in fish. That wiring belongs to the tool that provides the
behaviour, so it is present exactly when that tool is enabled, and
importing one tool never brings another with it:

```nix
imports = [ tools.git ];              # git keeps its own default pager
```

Add hunk and git also pages through it:

```nix
imports = [ tools.git tools.hunk ];   # git now also pages through `hunk pager`
```

To take one back out of a group, say so:

```nix
imports = [ git-tools ];              # includes hunk
tools.hunk.enable = false;            # git keeps its default pager, and
                                      # lazygit loses the two `hunk show` keys
```

Every tool takes `tools.<name>.enable`, so this works for anything a group
brought in.

## Groups

Each group is only a bundle of tool modules — there is nothing in a group
that is not in one of its tools.

| Group         | Tools                                                                                                                                 |
| ------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `agent-tools` | `antigravity-cli`, `ast-grep`, `codex`, `duckdb`, `opencode`, `herdr`, `ccstatusline`, `caveman`, `beads`, `fabric`, `pet`, `aide`, `skillshare` |
| `cli-tools`   | `eza`, `bat`, `fd`, `ripgrep`, `fzf`, `zoxide`, `jump`, `any-nix-shell`                                                               |
| `editor`      | `nvim`, `vim`, `fresh`                                                                                                                |
| `git-tools`   | `git`, `gh-dash`, `git-absorb`, `git-lfs`, `git-lfs-transfer`, `delta`, `difftastic`, `jujutsu`, `lazygit`, `mergiraf`, `gpg`, `tig`, `hunk`, `leaf` |
| `mcp`         | `agentgateway`, `context7-mcp`, `serena-mcp`, `mcp-nixos`, `local-mcp`                                                                |
| `shell`       | `fish`, `zsh`, `starship`, `direnv`                                                                                                   |
| `ssh`         | `ssh`                                                                                                                                 |
| `terminal`    | `alacritty`, `ghostty`, `herdr-app`, `rex`, `tmux`, `tmuxp`                                                                           |

How to consume and override these from your own configuration —
including a cookbook — is in **[docs/consuming.md](docs/consuming.md)**.

`tools.antigravity-cli` and `tools.codex` install the corresponding nixpkgs
packages without managing authentication or agent settings. Both support
`enable = false` and a package override (including `null`). Antigravity CLI
requires unfree packages to be allowed and supports Apple Silicon macOS and
x86_64/aarch64 Linux; disable it on Intel macOS.

## Contributing

Run `nix develop ./dev` before committing to get the repository's hook tools
and install the local pre-commit hooks.

Per-tool detail — what each one writes, what it installs, and what it adds
to other tools — is in **[docs/tools.md](docs/tools.md)**.

Tools include `agentgateway`, `aide`, `alacritty`, `antigravity-cli`,
`any-nix-shell`, `bat`, `beads`, `caveman`, `ccstatusline`, `codebase-memory-mcp`,
`codex`, `context7-mcp`, `delta`, `difftastic`, `direnv`, `eza`, `fabric`,
`fd`, `fish`, `fzf`, `gh-dash`, `ghostty`, `git`, `git-lfs`, `git-lfs-transfer`, `gpg`,
`herdr`, `herdr-app`, `hunk`, `jump`, `lazygit`, `leaf`, `local-mcp`, `mcp-nixos`,
`nvim`, `pet`, `rex`, `ripgrep`, `serena-mcp`, `ssh`, `starship`, `tig`,
`tmux`, `tmuxp`, `vim`, `zoxide`, `zsh`.

`overlays.default` provides reusable packages including `beads`, `claude-code`,
`codebase-memory-mcp`, `entire`, `feather-font`, `gastown`, `herdr`, `hunk`,
`leaf`, `moshi-hook`, `pi-coding-agent`, `tala`, and `things-cloud-mcp`.

## Two options worth knowing

**`theme.variant`** (default `"gruvbox"`) is the one cross-cutting value.
Every themeable tool maps it to its own settings — Ghostty's capitalized
theme names, Alacritty's colorscheme file, and so on — so switching themes
is a one-line change.

**`terminal.*`** does the same for how the terminal apps draw text. Ghostty,
Rex, Herdr-app and Alacritty take their font, cell spacing, bold/italic,
cursor, copy-on-select and Option-as-Alt from it, so they look alike.
`terminal.keys` holds the keys pressed after the prefix (split, focus,
zoom, tabs), generated into both Ghostty (`ctrl+b`) and Rex (`ctrl+a`);
Herdr keeps its own `config.toml`, whose built-in defaults use the same
keys. `terminal.hotkey.app` picks the one app (`"rex"` or `"ghostty"`) that binds
the global show/hide hotkey, since only one app can own it.

**`nixModules.sourceRoot`** decides where config files come from:

- unset (default) — files are read from this flake's immutable store path.
  Hermetic, no checkout needed. This is what a disposable box wants.
- set to a local checkout of this repo — files are symlinked out of store,
  so edits take effect immediately with no rebuild. This is what a
  daily-driver config wants.

## Scope

Every value a consumer might reasonably override is wrapped in
`lib.mkDefault`, so downstream wins without editing anything here.

These modules carry no identity: no names, no email addresses, no
organization names, no absolute paths under a particular home directory.
Anything in that category belongs in the consuming configuration, layered on
top. Config that could not be written without such a value — Claude Code's
`settings.json`, for one — is deliberately not shipped here.
