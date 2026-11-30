# generated from src/bashly.yml by scripts/completions.ts -- do not edit
_wt_completions() {
  local current=${COMP_WORDS[COMP_CWORD]} previous=${COMP_WORDS[COMP_CWORD-1]}
  local command=${COMP_WORDS[1]:-}
  if ((COMP_CWORD == 1)); then
    mapfile -t COMPREPLY < <(compgen -W "clone create checkout setup rm ls" -- "$current")
    return
  fi
  case $command in
    clone)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--help -h" -- "$current")
        return
      fi
      mapfile -t COMPREPLY < <(compgen -d -- "$current")
      ;;
    create)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--from --help -h" -- "$current")
        return
      fi
      if [[ $previous == --from ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$(git branch --format='%(refname:short)') $(git tag)" -- "$current")
        return
      fi
      ;;
    checkout)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--help -h" -- "$current")
        return
      fi
      mapfile -t COMPREPLY < <(compgen -W "$(git branch -r --format='%(refname:lstrip=3)' | grep -v '^HEAD$')" -- "$current")
      ;;
    setup)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--help -h" -- "$current")
        return
      fi
      ;;
    rm)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--force --help -h" -- "$current")
        return
      fi
      mapfile -t COMPREPLY < <(compgen -W "$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')" -- "$current")
      ;;
    ls)
      if [[ $current == -* ]]; then
        mapfile -t COMPREPLY < <(compgen -W "--help -h" -- "$current")
        return
      fi
      ;;
  esac
}
complete -F _wt_completions wt
