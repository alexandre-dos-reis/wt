# Un worktree par agent : https://<branche>.<app>.my-project

    navigateur -> dnsmasq (*.my-project = 127.0.0.1)
               -> Caddy :443 (TLS interne) -> 127.0.0.1:<port du worktree>
    mise + pitchfork : daemons de chaque worktree
    1 instance Postgres par projet : 1 base par worktree

pitchfork a son propre proxy, mais ses noms sont `<daemon>.<worktree>.<projet>`
(sans partie worktree sur le checkout principal). Pour obtenir
`<branche>.<app>`, et comme Caddy tient déjà le 443, le routage passe par Caddy.
N'activez pas le proxy pitchfork pour ce projet.

## 1. Une fois par machine

Prérequis : mise récent (testé : 2026.11.14), la commande `caddy`, git, curl.
Les daemons de mise sont **expérimentaux**.

### ~/.config/mise/config.toml (fusionner avec l'existant)

    [env]   # seulement si les valeurs par défaut de mise.toml ne conviennent pas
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

Les applications s'appellent entre elles en HTTPS. Pour Node, ajoutez sous
`[env]` dans la même config globale `NODE_EXTRA_CA_CERTS`, avec le chemin absolu
du `root.crt` de Caddy (lisible par vous). La démo en a besoin.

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

Copiez à la racine de votre projet `mise.toml`, `bin/`, `AGENTS.md`, la
ligne du `.gitignore` (et `dev/` pour la démo). Fusionnez les fichiers existants.

**Toute la configuration est dans `mise.toml`** ; `bin/wt` ne contient
que la logique. À adapter : `project` et `namespace` (même valeur), les domaines,
les daemons, `caddy:routes`, `app:setup` et `app:teardown`.

`bin/wt` n'écrit aucun nom de votre projet : les quatre crochets qu'il appelle
sont désignés par des variables de `mise.toml`, que vous pouvez pointer vers vos
propres tâches.

| variable | valeur ici | rôle |
| --- | --- | --- |
| `WT_SETUP` | `app:setup` | prépare ce worktree : dépendances, migrations, ressources hors dépôt (ici `db:create`) |
| `WT_TEARDOWN` | `app:teardown` | détruit ce que `WT_SETUP` a créé (ici `db:drop`) ; appelé par `wt rm` |
| `WT_ROUTES` | `caddy:routes` | les blocs Caddy du worktree ; `wt setup` en extrait les URLs à afficher |
| `WT_DAEMONS` | `apps` | groupe de daemons que démarre chaque worktree (sans Postgres) |

Une variable manquante arrête `wt`, qui affiche les noms manquants et le bloc
`[env]` à copier. Un projet sans base de données
garde donc `bin/wt` tel quel : il enlève `[daemons.postgres]`, les tâches `db:*`
et les `depends` correspondants.

Pour ajouter une application : ses `_DOMAIN` / `_URL`, son daemon, son bloc dans
`caddy:routes`, et un `-u NOM_PORT` dans la commande de chaque application.

**Commitez avant de créer des worktrees**, puis :

    mise trust
    wt setup                                     # checkout principal
    wt create feat/login                         # nouvelle branche depuis HEAD
    wt create fix/bug --from origin/main         # depuis une branche, un tag ou un commit
    wt ls
    wt rm feat/login                             # lance app:teardown ; garde la branche git

### Clone nu (optionnel)
Pour un nouveau clone, `wt clone` met le dépôt dans `.bare` et le checkout
principal dans un sous-dossier, au lieu d'un clone classique :

    path/vers/bin/wt clone <url du dépôt> [dossier]   # hors de tout dépôt
    cd <dossier>/<branche par défaut>
    mise trust && mise exec -- wt setup

`wt clone` ne lit aucune configuration du projet : n'importe quelle copie de
`bin/wt` peut cloner n'importe quel dépôt, qu'il utilise ce kit ou non. Vous
pouvez donc en garder une copie hors projet (`~/.local/bin/wt`, par exemple)
et n'utiliser que `wt clone` ; les autres commandes, elles, ont besoin de
`mise.toml` et s'exécutent dans le projet.

Le dossier doit être vide ou inexistant. Le refspec `remote.origin.fetch` est
réglé pour que `git fetch` voie toutes les branches du serveur. Les worktrees
créés ensuite par `wt create` vont, comme avec un clone classique, dans
`<checkout principal>.worktrees/`.

mise ajoute `bin/` au `PATH` du projet : `wt` est disponible si mise est activé
dans votre shell (`mise activate`). Sinon : `mise exec -- wt ...`.

`wt create` refuse une branche qui existe déjà (localement ou sur `origin`, selon
le dernier `git fetch`). La référence de `--from` doit contenir `bin/wt` ; elle
n'est pas suivie comme upstream. Pour travailler avec un agent, lancez-le dans
le dossier affiché par `wt create`.

Pour rouvrir une branche conservée après `wt rm`, depuis le checkout principal :

    git worktree add ../<projet>.worktrees/<dossier> <branche>
    cd ../<projet>.worktrees/<dossier>
    mise trust
    mise exec -- wt setup

Après un redémarrage de la machine : `wt setup` dans chaque worktree.

Chaque projet a **sa propre instance Postgres**, déclarée dans son `mise.toml`
(`[daemons.postgres]`). Seul le checkout principal la démarre ; ses données lui
sont rattachées. Les worktrees y créent leurs bases. Donnez à chaque projet un
`port` différent. `mise daemons stop` dans le checkout principal arrête aussi
Postgres, donc l'accès aux bases de tous les worktrees. Pour le relancer :
`mise run db:start`. `mise daemons start apps` seul ne démarre pas Postgres :
`wt setup` le fait. Un message `database ... does not exist` peut
apparaître au démarrage de Postgres, avant la création de la base. N'utilisez pas `mise daemons start` sans argument dans un
worktree : lancez `mise daemons start apps`.

La base porte le nom de la branche : `feat/login` donne `feat_login`. Au-delà de
63 caractères, le nom est tronqué avec un hash. Les branches `postgres`,
`template0` et `template1` sont refusées.

## 3. Côté applications
- Écoutez sur 127.0.0.1, port `PORT`. Aucune application ne reçoit le port
  d'une autre : pour les joindre, utilisez `FRONT_URL` / `API_URL`
  (avec Vite, exposez-les sous un nom `VITE_...`).
- Proxy Vite vers l'API : `target: process.env.API_URL`, `changeOrigin: true`.
- Base : `$DATABASE_URL`.
- CORS : autorisez exactement `$FRONT_URL`.
- Cookies : pas de `Domain=.my-project`, sinon ils sont partagés entre branches.
- Vite : `server.allowedHosts: ['.my-project']`. Si le HMR échoue :
  `server.hmr: { protocol: 'wss', clientPort: 443 }`.
- `.env` et autres fichiers ignorés par git ne sont pas copiés dans les worktrees.

La séparation des ports porte sur l'environnement des daemons. Les tâches mise
et le shell d'un agent voient toujours toutes les variables.

## Limites
- Le namespace est unique sur la machine : un second clone du même projet, ou un
  ancien dossier encore enregistré, entre en conflit (`pitchfork config list`).
- Isolation du code, des ports et des bases. **Ce n'est pas un bac à sable** :
  les agents partagent votre compte et le superutilisateur Postgres.
- Redis, files d'attente, stockage de fichiers hors dépôt : à isoler séparément.
- Ports attribués parmi 511 emplacements : une collision rare est possible.
- Domaines et base suivent la branche courante : ne changez pas de branche dans
  un checkout configuré. L'ancienne route et l'ancienne base resteraient en place.
- `wt rm` lance `mise daemons prune`, qui nettoie aussi l'état des autres projets
  dont le dossier a été supprimé.
