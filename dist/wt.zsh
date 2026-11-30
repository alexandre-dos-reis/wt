#compdef wt
# generated from src/bashly.yml by scripts/completions.ts -- do not edit

_wt_completions() {
  local -a commands=('clone:bare repo + main checkout' 'create:New branch, its worktree, and its setup' 'checkout:Existing branch on origin' 'setup:Start the current checkout' 'rm:Removes the worktree AND its resources' 'ls:List the worktrees')
  if ((CURRENT == 2)); then
    _describe -t commands 'wt command' commands
    return
  fi
  local current=$words[CURRENT] previous=$words[CURRENT-1]
  case $words[2] in
    clone)
      if [[ $current == -* ]]; then
        local -a flags=('--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      _directories
      ;;
    create)
      if [[ $current == -* ]]; then
        local -a flags=('--from:Reference to branch from' '--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      if [[ $previous == (--from) ]]; then
        compadd -- ${(f)"$(git branch --format='%(refname:short)')"}
        compadd -- ${(f)"$(git tag)"}
        return
      fi
      ;;
    checkout)
      if [[ $current == -* ]]; then
        local -a flags=('--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      compadd -- ${(f)"$(git branch -r --format='%(refname:lstrip=3)' | grep -v '^HEAD$')"}
      ;;
    setup)
      if [[ $current == -* ]]; then
        local -a flags=('--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      ;;
    rm)
      if [[ $current == -* ]]; then
        local -a flags=('--force:Remove even with uncommitted changes' '--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      compadd -- ${(f)"$(git worktree list --porcelain | sed -n 's|^branch refs/heads/||p')"}
      ;;
    ls)
      if [[ $current == -* ]]; then
        local -a flags=('--help:Show this help' '-h:Show this help')
        _describe -t flags flag flags
        return
      fi
      ;;
  esac
}

_wt_completions "$@"
