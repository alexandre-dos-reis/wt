local branch=${args[branch]} new=${args[--new-branch]:-} from=${args[--from]:-} dir
[ -n "$new" ] || [ -z "$from" ] || die "--from only makes sense with -b"
if [ -n "$new" ]; then
  git check-ref-format --branch "$branch" >/dev/null 2>&1 || die "invalid branch name: $branch"
  ! git show-ref --verify --quiet "refs/heads/$branch" \
    || die "branch '$branch' already exists (wt checkout '$branch' takes it)"
  # not what git does: -b would branch off HEAD. Here it is almost always a
  # typo or a stale idea of what origin holds, and silently forking someone
  # else's branch name is worse than stopping.
  ! git show-ref --verify --quiet "refs/remotes/origin/$branch" \
    || die "branch '$branch' already exists on origin (wt checkout '$branch' takes it)"
  git rev-parse --verify --quiet "${from:=HEAD}^{commit}" >/dev/null || die "reference not found: $from"
else
  # already checked out: that worktree IS the answer, wherever it sits
  dir=$(wt_path "$branch")
  [ -z "$dir" ] || { printf "next: cd %q\n" "$dir" >&2; echo "$dir"; exit 0; }
fi
# check before creating anything. A directory here is not our worktree (two
# branch names can slugify to the same one): refusing is the only safe move.
dir=$(new_dir "$branch")
[ ! -e "$dir" ] || die "directory already exists: $dir"
# stdout carries the directory alone, for cd "$(wt checkout ...)"
exec 3>&1 1>&2
if [ -n "$new" ]; then
  git worktree add --no-track -b "$branch" "$dir" "$from"
elif git show-ref --verify --quiet "refs/heads/$branch"; then
  git worktree add "$dir" "$branch"   # local branch wins: it may be ahead
else
  # not here yet: it may be a branch someone else pushed
  git fetch origin
  git show-ref --verify --quiet "refs/remotes/origin/$branch" \
    || die "no branch '$branch' here or on origin (wt checkout -b makes a new one)"
  git worktree add --track -b "$branch" "$dir" "origin/$branch"
fi
printf "next: cd %q\n" "$dir"   # on stderr: a hint for humans
echo "$dir" >&3
