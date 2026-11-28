#!/usr/bin/env bash
# Logique des worktrees. La configuration est dans mise.toml.
set -euo pipefail

die() { echo "erreur : $*" >&2; exit 1; }
wt_path() {  # dossier du worktree qui a la branche $1
  git worktree list --porcelain | awk -v b="branch refs/heads/$1" \
    '/^worktree /{p=substr($0,10)} $0==b{print p}'
}
route_file() { echo "$CADDY_SITES_DIR/$APP_PROJECT--$APP_BRANCH.caddy"; }
reload() { caddy reload --config "$CADDYFILE" --adapter caddyfile --address "$CADDY_ADMIN"; }
lock() {  # un reload à la fois, même avec plusieurs agents
  local i=0
  until mkdir "$CADDY_SITES_DIR/.lock" 2>/dev/null; do
    i=$((i+1)); [ $i -lt 120 ] || die "verrou bloqué : $CADDY_SITES_DIR/.lock"; sleep 0.5
  done
  trap 'rmdir "$CADDY_SITES_DIR/.lock"' EXIT
}
unlock() { rmdir "$CADDY_SITES_DIR/.lock"; trap - EXIT; }
owns() { grep -qxF "# $PWD" "$1" 2>/dev/null; }

setup() {
  local file routes
  [ -n "$APP_BRANCH" ] || die "HEAD détaché"
  case $PGDATABASE in postgres|template0|template1) die "nom de branche réservé par Postgres : $APP_BRANCH" ;; esac
  file=$(route_file)
  # réserver le nom AVANT de toucher à la base : feat/x et feat-x donnent le même
  lock
  if [ -f "$file" ]; then
    owns "$file" || die "le nom '$APP_BRANCH' (domaine et base) est déjà pris ($file)"
  else
    echo "# $PWD" > "$file"
  fi
  unlock
  mise run app:setup
  mise daemons start apps     # avant les routes : échoue si un port est occupé
  routes=$(mise run caddy:routes)
  lock
  printf '# %s\n%s\n' "$PWD" "$routes" > "$file"
  reload || { echo "# $PWD" > "$file"; die "caddy reload a échoué"; }
  echo "$FRONT_URL"; echo "$API_URL"
}

new() {
  local branch=${1:?usage : wt:new <branche>} dir main
  dir=$(wt_path "$branch")
  if [ -z "$dir" ]; then
    main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
    dir="$main.worktrees/${branch//\//-}"
    # branche locale ou origin/<branche> si elle existe, sinon nouvelle branche
    git worktree add "$dir" "$branch" 2>/dev/null || git worktree add -b "$branch" "$dir"
  fi
  ( cd "$dir" && mise trust --quiet && mise run wt:setup )
  echo "dossier : $dir"
}

agent() {
  local branch=${1:?usage : wt:agent <branche> [commande...]}; shift
  [ "${1:-}" != "--" ] || shift
  [ $# -gt 0 ] || set -- claude
  new "$branch"
  cd "$(wt_path "$branch")" && exec mise exec -- "$@"
}

# s'exécute dans le worktree à supprimer, donc avec SES variables
remove_inside() {
  local file
  file=$(route_file)
  # échoue si rien n'a jamais démarré : cela ne doit pas bloquer la suppression
  mise daemons stop || echo "aucun daemon arrêté" >&2
  # on ne supprime que la base dont ce worktree a réservé le nom
  if owns "$file"; then
    mise run db:drop
    lock
    rm -f "$file"
    reload
  else
    echo "base $PGDATABASE conservée : ce worktree n'a pas réservé ce nom" >&2
  fi
}

remove() {
  local branch=${1:?usage : wt:rm <branche> [--force]} force=${2:-} dir main
  main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
  dir=$(wt_path "$branch")
  [ -n "$dir" ] || die "aucun worktree pour $branch"
  [ "$dir" != "$main" ] || die "refus de supprimer le checkout principal"
  # vérifier AVANT de détruire quoi que ce soit
  [ "$force" = --force ] || [ -z "$(git -C "$dir" status --porcelain)" ] \
    || die "modifications non commitées dans $dir (--force pour les perdre)"
  ( cd "$dir" && mise exec -- bash scripts/wt.sh remove-inside )
  cd "$main"
  git worktree remove ${force:+"$force"} "$dir"
  mise --yes daemons prune || echo "à faire à la main : mise daemons prune" >&2
}

cmd=${1:?commande : setup | new | agent | rm}; shift
case $cmd in
  setup|new|agent) "$cmd" "$@" ;;
  rm) remove "$@" ;;
  remove-inside) remove_inside ;;
  *) die "commande inconnue : $cmd" ;;
esac
