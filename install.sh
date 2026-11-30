#!/usr/bin/env bash
# bamboo installer for macOS and Linux.
#
#   curl -fsSL https://raw.githubusercontent.com/Devin-M5706/bamboo/main/install.sh | bash
#
# Installs into your home directory and never needs sudo:
#   - Node 22+ via fnm, only if you do not already have it
#   - bamboo into ~/.local (command at ~/.local/bin/bamboo)
#   - one PATH line in your shell profile, only if ~/.local/bin is not already on PATH
# Your data lives in ~/.bamboo and is never touched beyond seeding missing templates.
# Re-run to update.
#
# Environment:
#   BAMBOO_REF        branch or tag to install (default: main)
#   BAMBOO_TARBALL    install this tarball/path instead (CI uses a local `npm pack`)
#   BAMBOO_PREFIX     install prefix (default: ~/.local)
#   BAMBOO_SKIP_NODE  set to 1 to stop with instructions instead of installing Node
#   BAMBOO_NO_MODIFY_PATH  set to 1 to leave shell profiles alone

set -euo pipefail

NODE_MAJOR=22
MARK='# added by the bamboo installer'

say() { printf '  %s\n' "$*"; }
die() { printf '\n  bamboo install failed: %s\n\n' "$*" >&2; exit 1; }

node_major() {
  command -v node >/dev/null 2>&1 || { echo 0; return; }
  node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0
}

ensure_node() {
  local have
  have=$(node_major)
  if [ "$have" -ge "$NODE_MAJOR" ]; then
    say "node $(node -v) found"
    return
  fi

  if [ "${BAMBOO_SKIP_NODE:-}" = 1 ]; then
    local found=none
    if [ "$have" != 0 ]; then found=$(node -v); fi
    die "bamboo needs Node ${NODE_MAJOR}+ (found: $found). Install it from https://nodejs.org and re-run."
  fi

  local fnm_dir="${FNM_DIR:-$HOME/.local/share/fnm}"
  if ! command -v fnm >/dev/null 2>&1 && [ ! -x "$fnm_dir/fnm" ]; then
    command -v curl >/dev/null 2>&1 || die "curl is required to install Node"
    if [ "$(uname -s)" = Linux ]; then
      command -v unzip >/dev/null 2>&1 || die "unzip is required to install Node (e.g. sudo apt install unzip), or install Node ${NODE_MAJOR}+ yourself and re-run"
    fi
    say "installing Node ${NODE_MAJOR} with fnm (into $fnm_dir, no sudo)"
    curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$fnm_dir" --force-no-brew >/dev/null 2>&1 \
      || die "could not install fnm; install Node ${NODE_MAJOR}+ from https://nodejs.org and re-run"
  fi
  export PATH="$fnm_dir:$PATH"
  eval "$(fnm env --shell bash)"
  fnm install "$NODE_MAJOR" >/dev/null
  fnm default "$NODE_MAJOR"
  fnm use "$NODE_MAJOR" >/dev/null
  [ "$(node_major)" -ge "$NODE_MAJOR" ] || die "Node ${NODE_MAJOR} was installed but is not usable in this shell"
  say "node $(node -v) installed"
}

profile_file() {
  case "$(basename "${SHELL:-sh}")" in
    zsh) echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash) if [ "$(uname -s)" = Darwin ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
    fish) echo "$HOME/.config/fish/config.fish" ;;
    *) echo "$HOME/.profile" ;;
  esac
}

ensure_path() {
  local bin="$1" rc line
  case ":$PATH:" in *":$bin:"*) return ;; esac
  rc=$(profile_file)
  if [ "${BAMBOO_NO_MODIFY_PATH:-}" = 1 ]; then
    say "add $bin to your PATH to run bamboo from any terminal"
    return
  fi
  if [ "$(basename "$rc")" = config.fish ]; then
    line="fish_add_path \"$bin\""
  else
    line="export PATH=\"$bin:\$PATH\""
  fi
  mkdir -p "$(dirname "$rc")"
  if ! grep -qF "$MARK" "$rc" 2>/dev/null; then
    printf '\n%s\n%s\n' "$MARK" "$line" >>"$rc"
    say "added $bin to PATH in $rc"
  fi
  RESTART_HINT=$rc
}

main() {
  local ref="${BAMBOO_REF:-main}"
  local src="${BAMBOO_TARBALL:-https://codeload.github.com/Devin-M5706/bamboo/tar.gz/$ref}"
  local prefix="${BAMBOO_PREFIX:-$HOME/.local}"
  local bin="$prefix/bin"
  RESTART_HINT=

  printf '\n  bamboo installer\n\n'
  ensure_node

  say "installing bamboo ($ref) into $prefix"
  npm install --global --prefix "$prefix" --no-fund --no-audit --loglevel=error "$src" >/dev/null \
    || die "npm install failed"
  [ -x "$bin/bamboo" ] || die "expected $bin/bamboo after install"

  ensure_path "$bin"
  PATH="$bin:$PATH" "$bin/bamboo" install

  if [ -n "$RESTART_HINT" ]; then
    say "open a new terminal (or run: source $RESTART_HINT), then run: bamboo"
    printf '\n'
  fi
}

main "$@"
