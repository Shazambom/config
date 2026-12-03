#!/usr/bin/env bash

set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# Explicit import only; ordinary Pi setup does not modify Codex configuration.
if [[ $# == 1 && "$1" == --codex-mcp ]]; then
  exec bash "$repo/codex/import-mcp.sh"
fi
setup_antigravity() {
  printf '%s\n' 'Setting up Antigravity...' >&2
  (
    if ! command -v jq >/dev/null 2>&1; then
      source "$repo/pi/runtime.sh"
      source "$repo/pi/jq.sh"
      ensure_pi_jq
    fi
    bash "$repo/antigravity/setup.sh"
  )
  printf '%s\n' 'Antigravity setup complete.' >&2
}
if [[ $# == 1 && "$1" == --antigravity ]]; then
  setup_antigravity
  exit 0
fi
delivery_receipt=''
if [[ $# == 2 && "$1" == --pi-delivery && -n "$2" ]]; then
  delivery_receipt="$2"
  set -- --pi-no-terminal
fi
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--pi" && "$1" != "--pi-no-terminal" ) ]]; then
  echo 'Usage: init.sh [--pi | --pi-no-terminal | --antigravity | --codex-mcp | --pi-delivery NEW_RECEIPT] (default: Pi, Antigravity, and Neovim; --pi-no-terminal skips tmux/iTerm setup; --antigravity deploys Antigravity/Neon only; --codex-mcp imports Pi MCP definitions only)' >&2
  exit 1
fi

printf '%s\n' 'Setting up Pi...' >&2
# Capture the user's npm prefix before selecting our private runtime. Isolated
# test/custom homes must not modify the user's global installation.
pi_global_prefix=''
export CONFIG_PI_COMMAND_PATH="$(type -P pi || true)"
if [[ -n "$CONFIG_PI_COMMAND_PATH" ]]; then
  CONFIG_PI_COMMAND_PATH="$(cd -- "$(dirname -- "$CONFIG_PI_COMMAND_PATH")" && pwd)/$(basename -- "$CONFIG_PI_COMMAND_PATH")"
fi
export CONFIG_PI_INSTALL_GLOBAL=0
export CONFIG_PI_GLOBAL_NEEDS_NODE=0
if [[ -z "${CONFIG_PI_HOME:-}" && -z "$CONFIG_PI_COMMAND_PATH" ]]; then
  pi_global_prefix="$HOME/.local"
  if command -v npm >/dev/null 2>&1; then
    pi_global_prefix="$(npm prefix -g)"
  else
    export CONFIG_PI_GLOBAL_NEEDS_NODE=1
  fi
  export CONFIG_PI_INSTALL_GLOBAL=1
  export CONFIG_PI_COMMAND_PATH="$pi_global_prefix/bin/pi"
fi
export CONFIG_PI_GLOBAL_PREFIX="$pi_global_prefix"
# Keep the private Pi runtime PATH out of the Neovim/global tool installers.
(
  source "$repo/pi/runtime.sh"
  ensure_pi_runtime
  source "$repo/pi/jq.sh"
  ensure_pi_jq
  if [[ -n "$delivery_receipt" ]]; then
    exec bash "$repo/pi/delivery.sh" "$delivery_receipt"
  fi
  bash "$repo/pi/setup.sh"
  if [[ "${1:-}" != "--pi-no-terminal" ]]; then
    bash "$repo/tmux/setup.sh"
    bash "$repo/iterm2/setup.sh"
    if ! bash "$repo/iterm2/runtime.sh"; then
      printf '%s\n' 'iTerm2 tab helper setup failed; Pi can still launch without repositioning.' >&2
    elif [[ -z "${CONFIG_PI_HOME:-}" && "$(uname -s)" == Darwin &&
            "$(defaults read com.googlecode.iterm2 LoadPrefsFromCustomFolder 2>/dev/null || true)" != 1 ]] && pgrep -x iTerm2 >/dev/null; then
      if ! "$HOME/.config/portable-pi/iterm2-venv/bin/python3" "$repo/iterm2/reorder.py" --native-selection; then
        printf '%s\n' 'iTerm2 native copy/paste setup failed; existing terminal preferences were not fully updated.' >&2
      fi
    fi
  fi
  if [[ "$CONFIG_PI_GLOBAL_NEEDS_NODE" == 1 ]]; then
    mkdir -p "$pi_global_prefix/bin"
    if [[ ! -e "$pi_global_prefix/bin/node" ]]; then
      ln -s "$pi_node_dir/bin/node" "$pi_global_prefix/bin/node"
    fi
  fi
)
if [[ -n "$pi_global_prefix" ]]; then
  case ":$PATH:" in
    *":$pi_global_prefix/bin:"*) ;;
    *) printf 'Add %s/bin to your shell PATH to run pi directly.\n' "$pi_global_prefix" >&2 ;;
  esac
fi
[[ -z "$delivery_receipt" ]] || exit 0
printf '%s\n' 'Pi setup complete.' >&2
[[ $# == 0 ]] || exit 0

setup_antigravity

printf '%s\n' 'Setting up Neovim...' >&2
cd "$repo"

mkdir -p ~/.config/nvim
cp ./init.vim ~/.config/nvim/init.vim
cp ./coc-settings.json ~/.config/nvim/coc-settings.json
bash "$repo/nvim/setup-language-tools.sh"

# tree-sitter CLI is required by nvim-treesitter (main branch) to build parsers
command -v tree-sitter >/dev/null 2>&1 || npm install -g tree-sitter-cli

sh -c 'curl -fLo "${XDG_DATA_HOME:-$HOME/.local/share}"/nvim/site/autoload/plug.vim --create-dirs \
       https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim'

mkdir -p "$HOME/.local/share/nvim/plugged"

# PlugUpdate (not PlugInstall) so existing checkouts follow branch changes,
# e.g. nvim-treesitter master -> main
nvim --headless +"PlugUpdate --sync" +PlugClean! +qall

echo "vim-plug plugins installed"

nvim --headless +"CocInstall -sync coc-pyright coc-tsserver coc-go coc-rust-analyzer coc-sql coc-json" +qall

echo "coc extensions installed"

nvim --headless +"CocUpdateSync" +qall

echo "coc extensions updated"

# GOBIN pinned so gopls lands at the path coc-settings.json points to,
# regardless of the machine's GOPATH/GOBIN
GOBIN="$HOME/go/bin" go install golang.org/x/tools/gopls@latest

echo "gopls updated"

# delve, used by nvim-dap-go for debugging
GOBIN="$HOME/go/bin" go install github.com/go-delve/delve/cmd/dlv@latest

echo "dlv updated"

nvim --headless "+lua require('nvim-treesitter').install({'go','python','typescript','javascript','rust','json','sql','lua'}):wait(600000)" +qall

echo "treesitter parsers updated"

echo "nvim install complete"
