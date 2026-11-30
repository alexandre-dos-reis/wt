# a branch someone else pushed: fetch it, then the same worktree + setup
local branch=${args[branch]} dir
git fetch origin
git show-ref --verify --quiet "refs/remotes/origin/$branch" \
  || die "no branch '$branch' on origin (wt create makes a new one)"
dir=$(new_dir "$branch")
[ ! -e "$dir" ] || die "directory already exists: $dir"
if git show-ref --verify --quiet "refs/heads/$branch"; then
  [ -z "$(wt_path "$branch")" ] || die "branch '$branch' is already checked out"
  git worktree add "$dir" "$branch"   # local branch wins: it may be ahead
else
  git worktree add --track -b "$branch" "$dir" "origin/$branch"
fi
start_worktree "$dir"
