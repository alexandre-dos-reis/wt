# Un worktree par agent : https://<branche>.<app>.my-project

> **Variante de `wt`, pas un remplacement.** Ce dossier est un modèle à copier à
> la racine d'un projet. L'outil `wt` du dépôt n'est pas modifié. `wt` route par
> socket unix sans reload ; ce kit s'appuie sur les daemons mise/pitchfork, des
> ports et un fichier Caddy par worktree.
>
> Non testé sur NixOS ni avec le Caddy de `nixos/wt-edge.nix`. D'après ce module,
> les réglages seraient `CADDYFILE=~/.config/caddy/Caddyfile` (chemin absolu),
> `CADDY_SITES_DIR=~/.config/caddy/conf.d` et `CADDY_ADMIN=localhost:2019` (ou
> votre socket). L'import existe alors déjà. Les instructions DNS et socket
> ci-dessous sont à adapter à NixOS.

    navigateur -> dnsmasq (*.my-project = 127.0.0.1)
               -> Caddy :443 (TLS interne) -> 127.0.0.1:<port du worktree>
    mise + pitchfork : daemons de chaque worktree
    1 seul Postgres (daemon_provider) : 1 base par worktree

pitchfork a son propre proxy, mais ses noms sont `<daemon>.<worktree>.<projet>`
(sans partie worktree sur le checkout principal). Pour obtenir
`<branche>.<app>`, et comme Caddy tient déjà le 443, le routage passe par Caddy.
N'activez pas le proxy pitchfork pour ce projet.

## 1. Une fois par machine

Prérequis : mise récent (testé : 2026.11.14), la commande `caddy`, git, curl.
Les daemons de mise sont **expérimentaux**.

### ~/.config/mise/config.toml (fusionner avec l'existant)

    [daemon_providers.local-postgres]
    preset = "postgres"
    version = "18"
    port = 5432        # prenez 5433 si un Postgres tourne déjà

    [env]
    CADDYFILE = "/etc/caddy/Caddyfile"             # votre Caddyfile
    CADDY_ADMIN = "unix//run/caddy/admin.sock"     # votre socket
    CADDY_SITES_DIR = "/etc/caddy/sites"           # écrivable par vous

Sur macOS (Homebrew), le Caddyfile est en général `$(brew --prefix)/etc/Caddyfile`.

### Caddy
Ajoutez à la fin du Caddyfile (même dossier que CADDY_SITES_DIR) :

    import /etc/caddy/sites/*.caddy

Créez ce dossier : il doit être écrivable par vous et lisible par Caddy
(sinon les routes disparaissent au redémarrage du service).
Votre utilisateur doit pouvoir écrire sur le socket admin, par exemple avec
`admin "unix//run/caddy/admin.sock|0220"` et le bon groupe. Cet accès donne le
contrôle total de Caddy.

**Attention** : le script fait un `caddy reload` depuis le Caddyfile. Cela
remplace toute la config active. Si vous ajoutez des routes par l'API JSON
(ou lancez Caddy avec `--resume`), n'utilisez pas ce kit tel quel.
Si votre Caddyfile utilise `{$VARIABLES}`, elles doivent exister dans votre shell.

Faites confiance à l'autorité locale :

    caddy trust --address unix//run/caddy/admin.sock

Si un process Node appelle une URL HTTPS locale, définissez aussi
`NODE_EXTRA_CA_CERTS` vers le `root.crt` de Caddy.

### DNS (/etc/hosts n'accepte pas les jokers)
`my-project` sert ici de suffixe local : ce n'est pas un nom réservé à cet usage.
Dans le navigateur, tapez l'adresse avec `https://`, sinon elle peut être prise
pour une recherche. Le DNS sécurisé (DoH) du navigateur peut contourner la
résolution locale.

macOS :

    brew install dnsmasq
    printf 'address=/my-project/127.0.0.1\nlocal=/my-project/\n' >> "$(brew --prefix)/etc/dnsmasq.conf"
    sudo brew services start dnsmasq
    sudo mkdir -p /etc/resolver
    echo 'nameserver 127.0.0.1' | sudo tee /etc/resolver/my-project

Linux avec systemd-resolved : dans la config dnsmasq

    port=5354
    listen-address=127.0.0.1
    bind-interfaces
    address=/my-project/127.0.0.1
    local=/my-project/

puis dans `/etc/systemd/resolved.conf.d/my-project.conf` :

    [Resolve]
    DNS=127.0.0.1:5354
    Domains=~my-project

et redémarrez dnsmasq puis systemd-resolved.

## 2. Dans le projet

Copiez `mise.toml`, `scripts/`, `AGENTS.md`, la ligne du `.gitignore` (et `dev/`
pour la démo). Si ces fichiers existent déjà, fusionnez-les. Adaptez :
- `PROJECT` (wt.sh) = `namespace` (mise.toml), `APP_DOMAIN`, `APPS` ;
- les `run` des daemons et la tâche `app:setup` (installation, migrations).

**Commitez avant de créer des worktrees**, puis :

    mise trust
    mise run wt:setup                    # sur master, dans le checkout principal
    mise run wt:agent feat/login         # worktree + environnement + claude
    mise run wt:agent fix/bug -- codex   # autre terminal, autre agent
    mise run wt:ls
    mise run wt:rm feat/login            # SUPPRIME la base ; garde la branche git

`wt:new <branche>` prépare l'environnement sans lancer d'agent.
Après un redémarrage de la machine : `mise run wt:setup` dans chaque worktree.

## 3. Côté applications
- Écoutez sur 127.0.0.1, port `$FRONT_PORT` / `$API_PORT`.
- Base : `$DATABASE_URL`. Appels front vers API : `$API_PUBLIC_URL`
  (avec Vite, exposez-la sous un nom `VITE_...`).
- CORS : autorisez exactement `$FRONT_PUBLIC_URL`.
- Cookies : pas de `Domain=.my-project`, sinon ils sont partagés entre branches.
- Vite : `server.allowedHosts: ['.my-project']`. Si le HMR échoue :
  `server.hmr: { protocol: 'wss', clientPort: 443 }`.
- `.env` et autres fichiers ignorés par git ne sont pas copiés dans les worktrees.

## Limites
- Isolation du code, des ports et des bases. **Ce n'est pas un bac à sable** :
  les agents partagent votre compte et le superutilisateur Postgres.
- Redis, files d'attente, stockage de fichiers hors dépôt : à isoler séparément.
- Ports attribués parmi 511 emplacements : une collision rare est possible.
- Un worktree garde le nom de sa branche d'origine : ne changez pas de branche dedans.
- `wt:rm` lance `mise daemons prune`, qui nettoie aussi l'état des autres projets
  dont le dossier a été supprimé.
