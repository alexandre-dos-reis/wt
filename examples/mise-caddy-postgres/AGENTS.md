## Development environment (one worktree per agent)
- Work only in this worktree.
- An application listens on `PORT` and reaches the others only through their URL
  (`$FRONT_URL`, `$API_URL`). Never use another application's port.
- Database: `$DATABASE_URL`. Never hardcode a domain, a port or a database name.
- Daemons: `mise daemons status`, `mise daemons logs api -n 50`, `mise daemons restart api`.
- Do not stop the project's Postgres instance or Caddy, and do not run `wt rm` or `mise run wt:rm`.
