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

setup() {
  local file routes
  [ -n "$APP_BRANCH" ] || die "HEAD détaché"
  file=$(route_file)
  if [ -f "$file" ] && ! grep -qxF "# $PWD" "$file"; then
    die "le domaine de la branche '$APP_BRANCH' est déjà pris ($file)"
  fi
  mise run app:setup
  mise daemons start          # avant les routes : échoue si un port est occupé
  routes=$(mise run caddy:routes)
  lock
  printf '# %s\n%s\n' "$PWD" "$routes" > "$file"
  reload || { rm -f "$file"; die "caddy reload a échoué"; }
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
  local url db
  url=$(printenv DATABASE_URL); db=${url##*/}
  # seules les bases nommées automatiquement par mise sont supprimées
  case $db in mise_*) ;; *) die "base inattendue : $db" ;; esac
  mise daemons stop
  mise daemons providers start local-postgres
  mise exec postgres@18 -- psql "${url%/*}/postgres" -v ON_ERROR_STOP=1 \
    -c "DROP DATABASE IF EXISTS \"$db\" WITH (FORCE)"
  lock
  rm -f "$(route_file)"
  reload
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
