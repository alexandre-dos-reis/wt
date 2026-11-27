# What wt needs to know about this project. Sourced shell, so a hook is just a
# function — the same shape as the project's own env scripts.

WT_PROJECT="wt-demo"
WT_DOMAIN="wt-demo.localhost"   # .localhost resolves at any depth via nss-myhostname,
                                # so this demo needs no DNS setup at all
WT_SERVICES="app"               # order is the port contract: app -> base+slot*10+0
WT_PORT_BASE=21000
WT_DEV_CMD="./dev"

# A real project shares one postgres/S3 and gives each branch a namespace inside
# it. Nothing to namespace in a static demo, so these are left empty on purpose:
WT_NAMESPACED=""
# wt_up_hook()   { createdb "$PGDATABASE"; }
# wt_down_hook() { dropdb --if-exists "$PGDATABASE"; }
