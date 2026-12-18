# Shell options and completion setup.

# SHARE_HISTORY appends timestamped commands across shells. Atuin keeps
# its own searchable history via hooks, while Zsh history feeds autosuggestions.
setopt SHARE_HISTORY
setopt HIST_IGNORE_DUPS
setopt HIST_REDUCE_BLANKS

setopt AUTO_CD
setopt NO_CASE_GLOB

# Keep compinit's dump validation and permission checks.
typeset -U fpath
autoload -Uz compinit
compinit

zstyle ':completion:*' format $'\e[38;2;125;133;144mCompleting %d\e[0m'

# Regenerate the command list daily or after a Carapace upgrade. Publish
# atomically so two starting shells never read a partially written script.
if (( $+commands[carapace] )); then
  () {
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/carapace.zsh" tmp
    local -a fresh=("$cache"(N.Umh-24))
    if (( $#fresh )) && [[ -s "$cache" && "$cache" -nt "$commands[carapace]" ]]; then
      source "$cache"
      return
    fi
    if mkdir -p -m 700 "${cache:h}" 2>/dev/null && tmp=$(mktemp "$cache.XXXXXX" 2>/dev/null); then
      if carapace _carapace zsh > "$tmp" && [[ -s "$tmp" ]] && mv -f "$tmp" "$cache"; then
        source "$cache"
        return
      fi
      rm -f -- "$tmp"
    fi
    source <(carapace _carapace zsh)
  }
fi
