## Environnement de développement (un worktree par agent)
- Travaille uniquement dans ce worktree.
- URLs : `$FRONT_PUBLIC_URL` et `$API_PUBLIC_URL`. Base : `$DATABASE_URL`. N'écris aucun port ni nom de base en dur.
- Daemons : `mise daemons status`, `mise daemons logs api -n 50`, `mise daemons restart api`.
- N'arrête pas le serveur Postgres partagé ni Caddy, et ne lance pas `wt:rm`.
