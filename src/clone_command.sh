# bare repo in .bare + one directory per worktree; run it outside any repo
# Taken from : https://dev.to/metal3d/git-worktree-like-a-boss-2j1b
local url=${args[url]} dir=${args[dir]:-} branch main
[ -n "$dir" ] || { dir=${url%.git}; dir=${dir%/}; dir=${dir##*/}; }
[ -n "$dir" ] || die "no directory name in the url: $url"
[ ! -e "$dir" ] || [ -z "$(ls -A "$dir")" ] || die "directory is not empty: $dir"
mkdir -p "$dir"
git clone --bare "$url" "$dir/.bare"
echo "gitdir: ./.bare" > "$dir/.git"
# without this refspec, a bare clone sees no remote branch
git -C "$dir" config remote.origin.fetch "+refs/heads/*:refs/remotes/origin/*"
git -C "$dir" fetch --all
branch=$(git -C "$dir" symbolic-ref --short HEAD) || die "no default branch found"
git -C "$dir" worktree add "${branch//\//-}" "$branch"   # path relative to $dir
main=$dir/${branch//\//-}
echo "main checkout: $main"
echo "next: cd $main, load its environment, then wt setup"
