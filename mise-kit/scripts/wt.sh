#!/usr/bin/env bash
# Un worktree = une branche = ses ports, sa base Postgres et ses domaines HTTPS.
# Compatible bash 3.2 (macOS).
set -euo pipefail

APPS="front api"                       # daemons HTTP exposés par Caddy
PROJECT="my-project"                   # = [daemons_settings].namespace
PROVIDER="local-postgres"              # défini dans ~/.config/mise/config.toml
PG_TOOL="postgres@18"
DOMAIN="${APP_DOMAIN:-my-project}"
CADDYFILE="${CADDYFILE:-/etc/caddy/Caddyfile}"
CADDY_ADMIN="${CADDY_ADMIN:-unix//run/caddy/admin.sock}"
CADDY_SITES_DIR="${CADDY_SITES_DIR:-$HOME/.config/caddy/sites}"
MARK="# généré par scripts/wt.sh"
LOCK="$CADDY_SITES_DIR/.lock"

die() { echo "erreur : $*" >&2; exit 1; }

# minuscules, [a-z0-9-], 40 car. max ; suffixe de hash si tronqué
slugify() {
  local s h
  s=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -c 'a-z0-9' '-' | tr -s '-')
  s=${s#-}; s=${s%-}
  if [ ${#s} -gt 40 ]; then
    h=$(printf '%s' "$1" | git hash-object --stdin | cut -c1-6)
    s="${s:0:33}"; s="${s%-}-$h"
  fi
  [ -n "$s" ] || die "nom de branche inutilisable : $1"
  printf '%s' "$s"
}
db_name()  { printf '%s_%s' "$PROJECT" "$1" | tr '-' '_' ; }
snippet()  { printf '%s/%s--%s.caddy' "$CADDY_SITES_DIR" "$PROJECT" "$1"; }
primary()  { git worktree list --porcelain | sed -n '1s/^worktree //p'; }
wt_path()  { # chemin du worktree qui a la branche $1
  git worktree list --porcelain | awk -v b="branch refs/heads/$1" \
    '/^worktree /{p=substr($0,10)} $0==b{print p}'
}

# verrou : plusieurs agents peuvent créer des worktrees en même temps
lock() {
  mkdir -p "$CADDY_SITES_DIR"
  local i=0
  until mkdir "$LOCK" 2>/dev/null; do
    i=$((i+1)); [ $i -lt 120 ] || die "verrou bloqué : $LOCK (à supprimer à la main)"
    sleep 0.5
  done
  trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT
}
unlock() { rmdir "$LOCK"; trap - EXIT; }

caddy_reload() {
  caddy reload --config "$CADDYFILE" --adapter caddyfile --address "$CADDY_ADMIN"
}

# valeur d'une variable dans l'environnement mise d'un checkout
wt_env() { ( cd "$1" && mise exec -- printenv "$2" ); }

setup() {
  local root branch slug db file app var port tmp old
  root=$(git rev-parse --show-toplevel); cd "$root"
  branch=$(git branch --show-current); [ -n "$branch" ] || die "HEAD détaché"
  slug=$(slugify "$branch"); db=$(db_name "$slug"); file=$(snippet "$slug")

  if [ -f mise.local.toml ]; then
    grep -qF "$MARK" mise.local.toml || die "mise.local.toml existe déjà : déplacez vos réglages ailleurs"
    old=$(sed -n 's/^APP_SLUG = "\(.*\)"/\1/p' mise.local.toml)
    [ "$old" = "$slug" ] || die "ce checkout est configuré pour '$old' ; revenez sur cette branche"
  fi
  if [ -f "$file" ] && ! grep -qxF "# root: $root" "$file"; then
    die "le nom '$slug' est déjà pris par un autre checkout ($file)"
  fi

  {
    echo "$MARK"
    echo '[env]'
    echo "APP_SLUG = \"$slug\""
    for app in $APPS; do
      var=$(printf '%s' "$app" | tr 'a-z-' 'A-Z_')
      echo "${var}_PUBLIC_URL = \"https://$slug.$app.$DOMAIN\""
    done
    echo
    echo '[daemons.db]'
    echo "provider = \"$PROVIDER\""
    echo "resource = \"$db\""
  } > mise.local.toml
  mise trust --quiet "$root/mise.toml"
  mise trust --quiet "$root/mise.local.toml"
  mise install --quiet

  lock
  tmp=$(mktemp)
  echo "# root: $root" > "$tmp"
  for app in $APPS; do
    var=$(printf '%s' "$app" | tr 'a-z-' 'A-Z_')
    port=$(wt_env "$root" "${var}_PORT")
    if grep -sh "reverse_proxy 127.0.0.1:$port\$" "$CADDY_SITES_DIR"/*.caddy >/dev/null \
       && ! grep -qs "127.0.0.1:$port\$" "$file"; then
      rm -f "$tmp"; die "collision : port $port déjà utilisé. Recréez le worktree dans un autre dossier."
    fi
    printf '%s.%s.%s {\n\ttls internal\n\treverse_proxy 127.0.0.1:%s\n}\n' \
      "$slug" "$app" "$DOMAIN" "$port" >> "$tmp"
  done
  old=""; if [ -f "$file" ]; then old=$(mktemp); cp "$file" "$old"; fi
  mv "$tmp" "$file"; chmod 644 "$file"
  if ! caddy_reload; then   # on ne laisse jamais une config cassée sur le disque
    if [ -n "$old" ]; then mv "$old" "$file"; else rm -f "$file"; fi
    die "caddy reload a échoué"
  fi
  [ -z "$old" ] || rm -f "$old"
  unlock

  mise run app:setup
  mise daemons start $APPS
  echo
  for app in $APPS; do echo "  https://$slug.$app.$DOMAIN"; done
  echo "  base : $db"
}

new() {
  local branch=${1:-} base=${2:-HEAD} main dir
  [ -n "$branch" ] || die "usage : wt:new <branche> [base]"
  dir=$(wt_path "$branch")
  if [ -z "$dir" ]; then
    main=$(primary)
    dir="$(dirname "$main")/$(basename "$main").worktrees/$(slugify "$branch")"
    [ ! -e "$dir" ] || die "$dir existe déjà (deux branches donnent le même nom ?)"
    if git show-ref --verify --quiet "refs/heads/$branch"; then
      git worktree add "$dir" "$branch"
    elif git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
      git worktree add --track -b "$branch" "$dir" "origin/$branch"
    else
      git worktree add -b "$branch" "$dir" "$base"
    fi
  fi
  [ -f "$dir/scripts/wt.sh" ] || die "cette branche ne contient pas scripts/wt.sh : fusionnez-y le kit"
  ( cd "$dir" && mise trust --quiet mise.toml && mise run wt:setup )
  echo "  dossier : $dir"
}

agent() {
  local branch=${1:-}; [ -n "$branch" ] || die "usage : wt:agent <branche> [commande...]"
  shift
  if [ "${1:-}" = "--" ]; then shift; fi
  [ $# -gt 0 ] || set -- claude
  new "$branch"
  cd "$(wt_path "$branch")"
  exec mise exec -- "$@"
}

list() {
  local f
  git worktree list
  echo
  for f in "$CADDY_SITES_DIR/$PROJECT"--*.caddy; do
    [ -e "$f" ] || continue
    sed -n 's/^\([^#[:space:]].*\) {$/https:\/\/\1/p' "$f"
  done
}

remove() {
  local branch="" force="" a main dir db url
  for a in "$@"; do case $a in --force) force=--force ;; *) branch=$a ;; esac; done
  [ -n "$branch" ] || die "usage : wt:rm <branche> [--force]"
  main=$(primary); dir=$(wt_path "$branch")
  [ -n "$dir" ] || die "aucun worktree pour $branch"
  [ "$dir" != "$main" ] || die "refus de supprimer le checkout principal"
  # vérifier AVANT toute destruction
  if [ -z "$force" ] && [ -n "$(git -C "$dir" status --porcelain)" ]; then
    die "modifications non commitées dans $dir (--force pour les perdre)"
  fi
  grep -qsF "$MARK" "$dir/mise.local.toml" || die "worktree non configuré : utilisez git worktree remove"
  db=$(sed -n 's/^resource = "\(.*\)"/\1/p' "$dir/mise.local.toml")
  url=$(wt_env "$dir" DATABASE_URL)
  [ -n "$db" ] && [ "${url##*/}" = "$db" ] || die "base inattendue ($url), abandon"

  ( cd "$dir" && mise daemons stop $APPS db )
  mise daemons providers start "$PROVIDER"
  mise exec "$PG_TOOL" -- psql "${url%/*}/postgres" -v ON_ERROR_STOP=1 \
    -c "DROP DATABASE IF EXISTS \"$db\" WITH (FORCE)"

  lock
  rm -f "$(snippet "$(slugify "$branch")")"
  caddy_reload
  unlock

  cd "$main"
  git worktree remove $force "$dir"
  # non bloquant : agit sur l'état de TOUS les projets dont le dossier a disparu
  mise --yes daemons prune || echo "à faire à la main : mise daemons prune" >&2
  echo "worktree et base $db supprimés (la branche git est conservée)"
}

cmd=${1:-}; [ $# -gt 0 ] && shift
case $cmd in
  setup) setup ;;
  new)   new "$@" ;;
  agent) agent "$@" ;;
  ls)    list ;;
  rm)    remove "$@" ;;
  *)     die "commande : setup | new | agent | ls | rm" ;;
esac
