local branch=${args[branch]} from=${args[--from]} dir
git check-ref-format --branch "$branch" >/dev/null 2>&1 || die "invalid branch name: $branch"
! git show-ref --verify --quiet "refs/heads/$branch" || die "branch '$branch' already exists"
! git show-ref --verify --quiet "refs/remotes/origin/$branch" \
  || die "branch '$branch' already exists on origin"
git rev-parse --verify --quiet "$from^{commit}" >/dev/null || die "reference not found: $from"
# check before creating anything
dir=$(new_dir "$branch")
[ ! -e "$dir" ] || die "directory already exists: $dir"
git worktree add --no-track -b "$branch" "$dir" "$from"
start_worktree "$dir"
