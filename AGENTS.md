## Environnement de développement (un worktree par agent)
- Travaille uniquement dans ce worktree.
- Une application écoute sur `PORT` et joint les autres uniquement par leur URL
  (`$FRONT_URL`, `$API_URL`). N'utilise jamais le port d'une autre application.
- Base : `$DATABASE_URL`. N'écris aucun domaine, port ou nom de base en dur.
- Daemons : `mise daemons status`, `mise daemons logs api -n 50`, `mise daemons restart api`.
- N'arrête pas l'instance Postgres du projet ni Caddy, et ne lance pas `wt rm`.
