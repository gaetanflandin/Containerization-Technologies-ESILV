# RaceOps — Karting Equipment Management System

Projet ESILV Containerization Technologies. Gaëtan Flandin et Kristen GRU.

## Démarrage avec Docker Compose

Depuis la racine du dépôt, avec Docker, le plugin Compose et OpenSSL.
Le projet `raceops` publie NGINX sur `127.0.0.1:8081`. NGINX joint
Gunicorn sur le réseau `edge`. Gunicorn joint PostgreSQL 16 sur le réseau
interne `data`. Les images de base reprennent les digests du cours.

Initialisez le secret une seule fois. Le répertoire est privé côté hôte.
Le fichier est en mode `0440`. Compose ajoute son groupe à l’API,
et l’entrypoint PostgreSQL lit le secret au démarrage avant de passer au
compte `postgres`. Les montages sont en lecture seule. Git et le contexte de
build excluent le répertoire `secrets/`.

```bash
install -d -m 700 raceops/secrets
if [ ! -f raceops/secrets/db_password ]; then
  (umask 077; set -o noclobber; openssl rand -hex 32 > raceops/secrets/db_password)
fi
chmod 0440 raceops/secrets/db_password
export RACEOPS_SECRET_GID="$(stat -c '%g' raceops/secrets/db_password)"

docker compose -p raceops -f raceops/compose.yaml config --quiet
docker compose -p raceops -f raceops/compose.yaml up -d --build --wait --wait-timeout 120
docker compose -p raceops -f raceops/compose.yaml ps
curl -fsS http://127.0.0.1:8081/healthz
curl -fsS http://127.0.0.1:8081/readyz
```

Au premier démarrage sur le volume `raceops_db-data`, PostgreSQL exécute
`schema.sql` depuis `/docker-entrypoint-initdb.d`. Les démarrages suivants
réutilisent le volume et ses données. Conservez le même fichier de mot de
passe tant que ce volume est utilisé.

Pour vérifier la persistance, relevez l’identifiant retourné par le POST
puis interrogez la même URL avant et après recréation de l’API.

```bash
curl -fsS -X POST http://127.0.0.1:8081/api/equipment \
  -H 'Content-Type: application/json' \
  -d '{"name":"Casque intégral","category":"Protection","status":"available"}'
read -r -p 'Identifiant retourné par le POST : ' equipment_id
curl -fsS "http://127.0.0.1:8081/api/equipment/$equipment_id"
docker compose -p raceops -f raceops/compose.yaml up -d --no-deps --force-recreate --wait --wait-timeout 120 api
curl --retry 5 --retry-delay 2 -fsS "http://127.0.0.1:8081/api/equipment/$equipment_id"
```

Pour arrêter et retirer les conteneurs RaceOps en conservant les données,
exécutez `docker compose -p raceops -f raceops/compose.yaml down`.

## Sécurité des conteneurs

Les trois services utilisent un système de fichiers racine en lecture seule,
des espaces temporaires en mémoire et des limites de ressources.
NGINX et Gunicorn tournent avec un UID dédié et sans capacité Linux.
PostgreSQL conserve les capacités nécessaires à son entrypoint pour préparer
les répertoires et démarrer sous le compte `postgres`. Son volume de données
reste accessible en écriture. Les observations et résultats Trivy sont
regroupés dans [evidence/phase3/README.md](evidence/phase3/README.md).

## Démarrage local sans Docker

Prérequis sous Linux ou WSL : Python 3.12 avec le module `venv`, et les
binaires PostgreSQL `initdb`, `pg_ctl`, `createdb` et `pg_config` sur l’hôte.
Exécutez les commandes depuis la racine du dépôt, avec votre compte utilisateur.

```bash
python3 -m venv raceops/.venv
source raceops/.venv/bin/activate
python -m pip install -r raceops/requirements.txt

export PATH="$(pg_config --bindir):$PATH"
raceops_pg_dir="$(mktemp -d /tmp/raceops-pg.XXXXXXXX)"
mkdir -m 700 "$raceops_pg_dir/socket"
initdb -D "$raceops_pg_dir/data" --auth-local=trust --auth-host=scram-sha-256 --encoding=UTF8
pg_ctl -D "$raceops_pg_dir/data" -l "$raceops_pg_dir/postgres.log" \
  -o "-c listen_addresses='' -c unix_socket_directories=$raceops_pg_dir/socket" -w start
createdb -h "$raceops_pg_dir/socket" raceops
export RACEOPS_DATABASE_URL="host=$raceops_pg_dir/socket dbname=raceops"

python -m flask --app raceops.app init-db
python -m flask --app raceops.app run --host 127.0.0.1 --port 8001
```

Le cluster est créé dans un répertoire privé. PostgreSQL écoute uniquement
sur le socket Unix de ce répertoire, accessible à votre compte. Le mode
`trust` est réservé à ce démarrage local isolé. Flask ouvre une connexion par
requête qui accède à la base. Pour conserver les données entre deux démarrages,
gardez le chemin du répertoire et réutilisez-le avec `pg_ctl`.

Après avoir arrêté Flask avec Ctrl+C, arrêtez le cluster depuis le même terminal.

```bash
pg_ctl -D "$raceops_pg_dir/data" -m fast -w stop
unset RACEOPS_DATABASE_URL
```

## API

| Méthode et route | Réponse en cas de succès |
| --- | --- |
| `GET /healthz` | `200`, le processus Flask répond |
| `GET /readyz` | `200`, PostgreSQL et la table RaceOps sont accessibles |
| `GET /version` | `200`, identité `application`, `version` et SHA complet `git_sha` |
| `GET /api/equipment` | `200`, liste dans la clé `equipment` |
| `GET /api/equipment/<id>` | `200`, équipement demandé |
| `POST /api/equipment` | `201`, équipement créé et en-tête `Location` |
| `PATCH /api/equipment/<id>` | `200`, équipement après modification partielle |
| `DELETE /api/equipment/<id>` | `204`, réponse vide |

Envoyez un objet JSON avec `name`, `category` et `status` à la création.
Un PATCH accepte au moins un de ces champs. Les textes `name` et `category`
doivent contenir entre 1 et 120 caractères après suppression des espaces en
bordure. Les statuts admis sont `available`, `in_use` et `maintenance`.
PostgreSQL génère l’identifiant et la date de création, renvoyée en ISO 8601 UTC.

```bash
curl -i http://127.0.0.1:8001/readyz
curl -i -X POST http://127.0.0.1:8001/api/equipment \
  -H 'Content-Type: application/json' \
  -d '{"name":"Casque intégral","category":"Protection","status":"available"}'
```

Les erreurs sont renvoyées en JSON avec `error` et `message`. Une base
inaccessible entraîne une réponse `503`. Les valeurs client sont transmises
à PostgreSQL comme paramètres SQL.

## Tests

```bash
python -m unittest discover -s raceops/tests -v
```

Les tests utilisent le client Flask et simulent les connexions PostgreSQL.
Ils couvrent les routes, les erreurs, la validation et la transmission des
paramètres SQL. Ils peuvent être exécutés sans démarrer le cluster.

## CI et publication GHCR

Le workflow [RaceOps CI and controlled publication](../.github/workflows/raceops-ci.yml)
valide les changements RaceOps poussés sur `feature/raceops` et les pull requests
ciblant `main`, `coursework` ou `feature/raceops`. Les changements limités à
`raceops/evidence/` ne le déclenchent pas. Pour une PR, le SHA validé est le commit
de fusion de test fourni par GitHub. Les autres exécutions valident le SHA de
l’événement. Les actions tierces sont épinglées sur des SHA complets.

La CI exécute les tests Python, vérifie Compose, puis construit une seule
image `linux/amd64`, identifiée localement par le tag `raceops-ci:<sha>` et
l’étiquette OCI de révision. Le smoke test utilise cette image avec un projet
Compose aléatoire, un port NGINX loopback attribué par Docker, un secret
éphémère et les données PostgreSQL en tmpfs. Son nettoyage retire uniquement
les conteneurs et réseaux de ce projet.

### Politique Trivy

La CI exporte un SBOM CycloneDX et un rapport Trivy complet pour l’image
testée. Une erreur de scan ou d’export, un rapport inexploitable ou au moins
une entrée **CRITICAL** bloque la validation. Les entrées **HIGH** restent
visibles dans le rapport et le résumé, avec le nombre de versions corrigées
indiquées. Le seuil permet de valider la CI en présence des constats hérités.
La phase 3 a relevé **61 HIGH**, dont **8** avec une version corrigée indiquée,
et **0 CRITICAL**. Ces chiffres sont historiques et les prochains scans
recalculent le résultat d’après la base Trivy disponible. Une validation
réussie indique que le seuil est respecté et que les contrôles ont abouti.

### Publication manuelle

Dans les paramètres GitHub du dépôt, configurez l’environnement
`raceops-release` avec des réviseurs obligatoires et une règle limitant les
déploiements de cet environnement à `feature/raceops`. Accordez au dépôt
l’accès Actions en écriture au package GHCR s’il existe déjà. Le bouton
**Run workflow** requiert que le fichier du workflow soit présent sur la
branche par défaut du dépôt.

Dans **Actions → RaceOps CI and controlled publication → Run workflow**,
sélectionnez `feature/raceops` et saisissez le SHA Git complet de la révision
choisie. La validation vérifie la concordance avec le SHA de l’événement. Le
job de publication attend la validation complète et l’approbation de
l’environnement lorsqu’elle est configurée. En cas de relance, relancez
l’ensemble des jobs pour recréer l’archive de la tentative.

Le job publie exactement l’image testée, transférée par artefact, dont il
vérifie la somme SHA-256, l’identifiant Docker et l’étiquette OCI de révision.
Seul ce job reçoit `packages: write` et s’authentifie avec `GITHUB_TOKEN`.
L’image est publiée dans
`ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api`
avec un tag `sha-<sha>-<run_id>-<attempt>`. L’artefact `release.env`
conserve le SHA Git complet, l’identifiant Docker et la référence immuable
`image@sha256:…` pendant 90 jours. Les rapports CI sont conservés 14 jours.

### Validation locale de la CI

```bash
bash -n raceops/ci/smoke.sh
bash -n raceops/ci/scan.sh
python -m unittest discover -s raceops/tests -v
RACEOPS_SECRET_GID="$(id -g)" docker compose -p raceops-ci-config -f raceops/compose.yaml config --quiet
docker build --platform linux/amd64 --tag raceops-ci-local:check raceops
bash raceops/ci/smoke.sh raceops-ci-local:check
raceops_scan_dir="$(mktemp -d)"
docker image save --output "$raceops_scan_dir/image.tar" raceops-ci-local:check
bash raceops/ci/scan.sh "$raceops_scan_dir/image.tar" "$raceops_scan_dir/reports"
git diff --check
```

## Phase 5A — Sauvegarde et restauration PostgreSQL

Depuis la racine du dépôt, avec Docker Compose, OpenSSL, Python 3 et les
utilitaires GNU, lancez la démonstration avec une image API disponible
localement. Si nécessaire, construisez une image dédiée.

```bash
docker build --tag raceops-recovery-api:local raceops
bash raceops/scripts/recovery-demo.sh raceops-recovery-api:local
```

La commande crée un projet `raceops-recovery-<16 caractères hexadécimaux>`
avec un port NGINX loopback attribué par Docker, un secret éphémère et un
répertoire de données PostgreSQL en tmpfs. Elle utilise la configuration
isolée du smoke test CI. Elle crée et relit une fiche, la sauvegarde, vérifie
le SHA-256, supprime la fiche puis confirme son absence. Après restauration,
elle vérifie `/healthz`, `/readyz` et compare tous les champs de la fiche
avec la réponse d’origine. La démonstration retire ses conteneurs et réseaux
à la fin et conserve la sauvegarde locale.

### Sauvegarde et restauration séparées

Pour un projet de récupération compatible déjà démarré, renseignez son nom
exact dans `recovery_project` et choisissez un nom de sauvegarde inédit
dans `backup_name`. Exécutez les deux commandes depuis la racine du dépôt.

```bash
bash raceops/scripts/backup.sh "$recovery_project" "$backup_name"
(cd "raceops/backups/$backup_name" && sha256sum --check --strict SHA256SUMS)
bash raceops/scripts/restore.sh "$recovery_project" "$backup_name"
```

Les deux scripts vérifient le nom et les labels du conteneur PostgreSQL,
l’absence de port PostgreSQL publié, le montage réel de PGDATA en tmpfs
et l’identité de la base `raceops` sous PostgreSQL 16. Ils exécutent les
outils PostgreSQL embarqués via le socket Unix du conteneur.

`pg_dump` crée une archive au format personnalisé dans
`raceops/backups/<nom>/database.dump`. Chaque sauvegarde a un fichier
`SHA256SUMS` et un relevé `backup.txt` avec l’heure UTC, le projet, le
conteneur, la base, le rôle et la version de PostgreSQL. Git et le contexte
de build excluent le répertoire des sauvegardes. Conservez les fichiers
ensemble dans un emplacement protégé.

La restauration vérifie la somme d’une copie privée, puis appelle
`pg_restore --clean --if-exists --single-transaction --exit-on-error`
pour remplacer les objets de l’archive dans la base de récupération.
Une erreur PostgreSQL annule la transaction. La commande consigne la
vérification et les métadonnées de restauration.

La procédure suppose une archive locale de confiance et PostgreSQL 16.
SHA-256 vérifie l’intégrité des octets par rapport au relevé enregistré.
La sauvegarde est logique et couvre une base. Les rôles du cluster,
les objets supplémentaires absents de l’archive, l’archivage continu et
la restauration à un instant donné sont hors périmètre.

Les résultats de la démonstration sont dans
[evidence/phase5a](evidence/phase5a/README.md).

## Phase 5B — Déploiement et retour arrière automatique

Depuis la racine du dépôt, sur Linux avec Docker Compose, Bash, OpenSSL,
Python 3, curl et `flock` :

```bash
bash raceops/scripts/release-demo.sh
```

La commande construit trois images locales distinctes. A et C exécutent
RaceOps et portent des étiquettes de démonstration différentes. B dérive de
A et remplace uniquement le traitement de `/readyz` par une réponse HTTP
503. Gunicorn et `/healthz` continuent de répondre. Le Dockerfile de B
requiert l’argument `HEALTHY_BASE`. Le projet temporaire utilise deux
réseaux, un port loopback dynamique et PostgreSQL en tmpfs. Les tags des
trois images servent à la construction. Le déploiement utilise leurs
identifiants Docker locaux complets.

`deploy.sh PROJECT WORKSPACE IMMUTABLE_IMAGE` s’adresse uniquement à un
projet `raceops-release-*` créé dans le cadre de la démonstration. Sous
verrou exclusif, il vérifie les identités des conteneurs et la santé de la
version active, puis enregistre cette version dans un fichier d’opération.
Il recrée seulement l’API, attend la santé Docker avec un délai Compose de
20 secondes, vérifie l’image exécutée, l’identité du proxy et de PostgreSQL,
puis vérifie `/healthz` et `/readyz` via NGINX avec au plus cinq tentatives.
Un échec déclenche le même contrôle après réactivation de l’image saine
enregistrée, à partir de l’image déjà disponible localement.

| Code | Résultat |
| --- | --- |
| `0` | Déploiement vérifié |
| `20` | Candidat en échec, retour à la version précédente vérifié |
| `21` | Retour arrière non vérifié. Le fichier `pending-release` préserve les identités et résultats pour réconciliation |
| `64` | Cible, identité ou état initial refusé |
| `75` | Verrou détenu ou état en attente de réconciliation |

La démonstration exerce le retour B → A, la transition réussie A → C,
puis un retour dont la disponibilité ne peut plus être confirmée parce
que le proxy temporaire est arrêté. Les journaux consignent les résultats
avant le nettoyage des conteneurs et réseaux de démonstration.
Le verrou couvre les appels à `deploy.sh` pour ce projet, et le fichier
d’opération bloque une nouvelle tentative après une interruption ou un
retour non vérifié. Ce mécanisme porte sur l’image API et suppose que
les versions partagent un schéma PostgreSQL compatible.

La syntaxe `ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:…`
est acceptée pour une image préchargée, mais seule la voie des identifiants
Docker locaux a été exercée. Un identifiant renvoyé par `docker image inspect`
sur l’hôte et le digest d’un manifeste dans GHCR identifient deux objets
distincts. La démonstration de publication, de téléchargement par digest
et de retour arrière avec un artefact approuvé dans GHCR reste à vérifier.

Voir les [preuves de la phase 5B](evidence/phase5b/README.md).

## Phase 5C — Release par digest GHCR

Le [guide de release](RELEASE.md) décrit la sélection Git, le lancement
contrôlé du workflow et la vérification d’un manifeste GHCR dans un projet
Compose isolé. Le journal de publication et la vérification réelle restent
à produire lors du run autorisé.

## Phase 6A — Version HTTP et image multi-stage

`GET /version` renvoie uniquement `application`, `version` et
`git_sha`. En développement sans métadonnées de build, la réponse utilise
`0.1.0-dev` et `git_sha: null`. Le Dockerfile écrit les métadonnées
dans l’image à partir des mêmes arguments que les labels OCI.

```bash
revision="$(git rev-parse --verify HEAD)"
docker build --build-arg "RACEOPS_GIT_SHA=$revision" \
  --build-arg RACEOPS_VERSION=0.1.0+dirty --tag raceops-phase6a:local raceops
RACEOPS_EXPECTED_GIT_SHA="$revision" RACEOPS_VERIFY_API_RECREATE=1 \
  bash raceops/ci/smoke.sh raceops-phase6a:local
```

Dans l’exemple avec un arbre modifié, le SHA désigne le commit de base
et le suffixe `+dirty` identifie le build local. La CI construit depuis
le commit effectivement chargé, passe son SHA complet au Dockerfile
et vérifie que la réponse HTTP correspond aux labels. Le build
multi-stage installe les dépendances hors du runtime et copie le
préfixe installé. Gunicorn reste sous l’utilisateur `10001:10001`.
La base Python est épinglée et les dépendances directes restent
versionnées. Les dépendances transitives restent résolues à la
construction et le scan Trivy reste nécessaire.

## Phase 6B — Panne PostgreSQL, SIGTERM et sécurité

Le brief indique `127.0.0.1:8080` comme convention locale. RaceOps
conserve `127.0.0.1:8081` par défaut pour cohabiter avec le proxy TD06.
Configurez `RACEOPS_PROXY_PORT=8080` pour une démonstration isolée
sur un hôte où ce port est libre. L’adresse de publication reste
`127.0.0.1` et le port interne NGINX reste `8080`.

Pour tester l’image locale Phase 6A, exécutez depuis la racine du dépôt :

```bash
python3 raceops/scripts/runtime-demonstration.py raceops-phase6a:local
```

Le script attribue un nom aléatoire au projet et utilise un port
loopback dynamique. L’option `--port 8080` demande le port du cours
après un contrôle de disponibilité. Le projet utilise un volume nommé
dédié pour que l’arrêt réel de PostgreSQL préserve les données.
Les conteneurs et réseaux sont retirés après le test. Le nouveau volume
de démonstration est conservé et les volumes préexistants sont évités.

Le scénario envoie SIGTERM au processus maître Gunicorn et attend sa
sortie. Une sonde connectée uniquement au réseau frontal tente de joindre
l’API puis PostgreSQL. Le mot de passe éphémère est recherché dans les
métadonnées et couches de l’image, ainsi que dans les journaux
des trois services, sans afficher sa valeur. Ce contrôle ciblé est
distinct d’un scan exhaustif de secrets.

Voir les [preuves de la phase 6B](evidence/phase6b/README.md).

## Phase 6D — Retour manuel indépendant par digest GHCR

Sur un serveur Docker Linux amd64 autorisé à lire le package GHCR,
depuis la racine du dépôt, exécutez les trois commandes séparément dans
le même shell. La troisième commande est le retour manuel, sans
déclenchement automatique par un échec.

```bash
workspace="$(mktemp -d /tmp/raceops-digest-rollback.XXXXXXXX)"
package='ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:'
previous="${package}fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2"
candidate="${package}dcef538ed96e477d5dad7c15fce5f859347b3d298398370666d27b80911b5992"
python3 raceops/scripts/digest-rollback.py init "$workspace" "$previous"
python3 raceops/scripts/digest-rollback.py deploy "$workspace" "$candidate"
python3 raceops/scripts/digest-rollback.py rollback "$workspace" "$previous"
python3 raceops/scripts/digest-rollback.py cleanup "$workspace"
```

Le script vérifie les digests et révisions OCI auprès du registre avant
chaque activation. Il limite les opérations à un projet nommé
`raceops-digest-rollback-*`, avec réseaux dédiés, port loopback dynamique,
secret éphémère et PostgreSQL en tmpfs. Le passage entre releases recrée
seulement l’API. D doit rapporter sa version et son SHA via `/version`.
P est vérifiée avec son contrat historique et sa révision OCI.
Le même JSON de fiche, les IDs et les heures de démarrage de PostgreSQL
et NGINX doivent être conservés. Le nettoyage efface seulement les
conteneurs, réseaux et fichiers de la répétition isolée.

La procédure suppose un schéma commun aux deux releases. Elle est
distincte du retour automatique sur image locale défectueuse de la
[phase 5B](evidence/phase5b/README.md). Voir les
[preuves de la phase 6D](evidence/phase6d/README.md).
