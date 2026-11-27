#!/usr/bin/env bash
# Asserts the parts of wt that are easy to get quietly wrong: slug sanitising
# and its socket-path bound, slot allocation, the generated environment, and
# that the generated edge config is something Caddy actually accepts.
#
# Run: bash test/wt-test.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0

is() { # is <got> <want> <what>
  if [ "$1" = "$2" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$3"
  else fail=$((fail+1)); printf '  FAIL %s\n       got:  %s\n       want: %s\n' "$3" "$1" "$2"; fi
}
has() { # has <haystack> <needle> <what>
  case "$1" in *"$2"*) pass=$((pass+1)); printf '  ok   %s\n' "$3" ;;
  *) fail=$((fail+1)); printf '  FAIL %s\n       missing: %s\n' "$3" "$2" ;; esac
}

# shellcheck disable=SC1091
. "$HERE/wt"
# wt sets `set -euo pipefail`, which sourcing imports. The asserts below need to
# keep running past a failure, and `wait` on a killed child returns non-zero.
set +e

echo "slugify"
is "$(slugify 'feat/Foo_Bar')" 'feat-foo-bar'   'a branch name becomes one DNS label'
is "$(slugify 'feat//--x--')"  'feat-x'         'runs of separators collapse and trim'
long=$(slugify 'feature/a-very-long-branch-name-that-nobody-should-write-but-someone-will')
is "${#long}" '32' 'an over-long slug is capped at 32 characters'
is "$(slugify 'feature/a-very-long-branch-name-that-nobody-should-write-but-someone-will')" "$long" \
   'the cap is deterministic'
# The cap exists for sun_path, not DNS: a 63-char label would overflow the
# 108-byte socket path on a project with a long name.
[ "${#long}" -le 32 ] || { fail=$((fail+1)); echo "  FAIL slug cap"; }

echo
echo "a throwaway project"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
git init -q . && git commit -q --allow-empty -m init
cat > .wt.sh <<'WTSH'
WT_PROJECT="t"
WT_DOMAIN="t.localhost"
WT_SERVICES="app api"
WT_PORT_BASE=30000
WT_NAMESPACED="PGDATABASE"
WT_DEV_CMD="true"
WT_DOMAIN_api="api-apex.localhost"   # a service on a domain of its own
WTSH
load_project
is "$WT_PROJECT" 't' 'project name comes from .wt.sh'
is "$(service_domain app)" 'app.t.localhost'   'a plain service sits under WT_DOMAIN'
is "$(service_domain api)" 'api-apex.localhost' 'an override wins verbatim'
# labels: 0=localhost 1=t 2=app 3=<branch>  vs  0=localhost 1=api-apex 2=<branch>
is "$(branch_label_index app)" '3' 'branch label index follows the domain depth'
is "$(branch_label_index api)" '2' 'a shallower domain shifts the index'

echo
echo "slots"
is "$(free_slot)" '1' 'slot 0 is the main checkout, so the first branch takes 1'
write_env "$TMP" main 0
git worktree add -q -b a "$TMP/.worktrees/a"
write_env "$TMP/.worktrees/a" a 1
is "$(free_slot)" '2' 'an occupied slot is not handed out twice'

echo
echo "generated environment"
env_a=$(cat "$TMP/.worktrees/a/.wt/env.sh")
has "$env_a" 'export APP_DOMAIN=a.app.t.localhost' 'the slug is prefixed onto the domain'
has "$env_a" 'APP_URL=https://a.app.t.localhost'   'the URL follows the domain'
has "$env_a" 'API_DOMAIN=a.api-apex.localhost'     'an apex service is prefixed the same way'
has "$env_a" 'APP_PORT=30010'                      'ports are base + slot*10 + index'
has "$env_a" 'API_PORT=30011'                      'the second service takes the next offset'
has "$env_a" 'export DOMAIN=a.app.t.localhost'     'the first service also supplies bare DOMAIN'
has "$env_a" 'export PGDATABASE="${PGDATABASE}_a"' 'a namespaced var appends the slug'
env_main=$(cat "$TMP/.wt/env.sh")
has "$env_main" 'export APP_DOMAIN=app.t.localhost' 'the main checkout is not prefixed'
has "$env_main" 'APP_PORT=30000'                    'the main checkout sits at the base port'

echo
echo "port_in_use (the guard that stops a dev server being orphaned)"
free=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
if port_in_use "$free"; then fail=$((fail+1)); echo "  FAIL a closed port reads as free"
else pass=$((pass+1)); echo "  ok   a closed port reads as free"; fi
python3 -c "
import socket,time,sys
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
s.bind(('127.0.0.1',$free)); s.listen(1); time.sleep(4)
" & listener=$!
sleep 1
if port_in_use "$free"; then pass=$((pass+1)); echo "  ok   a listening port is detected"
else fail=$((fail+1)); echo "  FAIL a listening port reads as free"; fi
kill $listener 2>/dev/null; wait $listener 2>/dev/null || true

echo
echo "edge config"
conf=$(edge_conf)
has "$conf" '*.app.t.localhost {'          'a wildcard block covers every branch'
has "$conf" '{labels.3}.sock'              'the upstream is the hostname, not a port'
has "$conf" '*.api-apex.localhost {'       'a shallower service gets its own block'
has "$conf" '{labels.2}.sock'              'with its own label index'
has "$conf" 'unix/'                        'upstreams are sockets'
case "$conf" in *a.app.t.localhost*) fail=$((fail+1)); echo '  FAIL no branch may be named in the edge config' ;;
  *) pass=$((pass+1)); echo '  ok   no branch is named in the edge config' ;; esac

if command -v caddy >/dev/null; then
  printf '{\n\tadmin off\n\thttps_port 8443\n}\n%s\n' "$conf" > "$TMP/Caddyfile"
  if caddy validate --config "$TMP/Caddyfile" >/dev/null 2>&1; then
    pass=$((pass+1)); echo '  ok   caddy accepts the generated config'
  else
    fail=$((fail+1)); echo '  FAIL caddy rejects the generated config'
    caddy validate --config "$TMP/Caddyfile" 2>&1 | tail -3
  fi
else
  echo '  skip caddy not on PATH'
fi

echo
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
