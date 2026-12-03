# Rejeu sur hôte de cours jetable

Les commandes ci-dessous partent de la racine du dépôt. Utiliser un
hôte Docker Linux amd64 dédié, après validation institutionnelle et
avec accès au registre via le canal du cours. Les arguments entre
chevrons désignent des valeurs d’opérateur. Les commandes de rejeu ne
doivent pas être exécutées contre les stacks actives `raceops` et
`docker-delivery`. Ne pas supprimer de volume pour récupérer des données.

## R1 — Build, contrat et image publiée

```bash
git rev-parse --verify HEAD
python3 -m unittest discover -s raceops/tests -v
RACEOPS_SECRET_GID="$(id -g)" docker compose -p raceops-review-config -f raceops/compose.yaml config --quiet
```

Pour rejouer le build, utiliser un checkout propre du SHA publié
`f4e5e040f1d7c2a6236b26c33bc606402ca7578e`, puis :

```bash
docker build --platform linux/amd64 --build-arg RACEOPS_VERSION=0.1.0 \
  --build-arg "RACEOPS_GIT_SHA=$(git rev-parse --verify HEAD)" \
  --tag raceops-review:local raceops
RACEOPS_EXPECTED_GIT_SHA="$(git rev-parse HEAD)" RACEOPS_VERIFY_API_RECREATE=1 \
  bash raceops/ci/smoke.sh raceops-review:local
```

Pour vérifier l’image réellement publiée, utiliser la référence `image`
dans [registry-metadata.txt](evidence/release-d/registry-metadata.txt).
La variable `D` ci-dessous désigne cette référence et `D_SHA` son SHA.

```bash
D="$(sed -n 's/^image=//p' final-docker-delivery-pack/evidence/release-d/registry-metadata.txt)"
D_SHA="$(cat final-docker-delivery-pack/evidence/release-d/source-sha.txt)"
bash raceops/scripts/verify-registry.sh "$D" "$D_SHA"
```

Attendus : digest et revision OCI conformes, sondes HTTP 200, version
cohérente, CRUD, identité de fiche après recréation de l’API, seul le
proxy exposé. La CI emploie la même archive testée avant publication.
Le contrôle D du run 47091991935 et son scan sont archivés dans
[security](security.md). Le nouveau build local peut différer du digest
publié, notamment parce que le registre publie un index OCI et que les
dépendances transitives restent résolues au build.

## R2 — Panne PostgreSQL, SIGTERM, posture et ports

Pour reproduire la démonstration documentée sur l’arbre de travail
modifié, construire l’image locale marquée `0.1.0+dirty` selon le
[README RaceOps](../raceops/README.md), puis :

```bash
python3 raceops/scripts/runtime-demonstration.py raceops-phase6a:local
```

Le script vérifie les limites, le PID 1 non-root, les écritures interdites
et l’isolation. Il crée une fiche, arrête uniquement le PostgreSQL de test,
attend l’échec readiness, redémarre la base sur le même volume nommé,
puis vérifie l’égalité de la fiche. Il adresse directement SIGTERM au
PID 1 Gunicorn et enregistre code, durée et journaux. Le volume nommé
jetable est volontairement conservé après le nettoyage des conteneurs.

Sur un hôte désigné où le port 8080 est libre, ajouter `--port 8080`
à cette démonstration pour constituer la preuve du port du cours.
Le [journal disponible](../raceops/evidence/phase6b/port-convention.txt)
atteste seulement la validation du modèle 8080 et son occupation par TD06
sur l’hôte initial. Le [run CI 8080](evidence-inventory.md#port-loopback-8080--preuve-ci-phase-6f)
apporte la preuve d’exécution complémentaire. Pour le rejouer, utiliser le
job de validation sur un runner Docker dédié où 8080 est libre. L’étape
`Verify the API through NGINX on loopback port 8080` du
[workflow RaceOps](../.github/workflows/raceops-ci.yml) fixe le port à 8080
et archive `port-8080.txt`.

## R3 — Sauvegarde et restauration

Voir les contrôles de cible et les commandes détaillées dans le
[README RaceOps](../raceops/README.md#phase-5a--sauvegarde-et-restauration-postgresql).

```bash
docker build --tag raceops-recovery-api:local raceops
bash raceops/scripts/recovery-demo.sh raceops-recovery-api:local
```

Le test crée une fiche et une archive nommée, vérifie le SHA-256, supprime
la fiche dans le projet isolé, restaure via `pg_restore` transactionnel
puis vérifie le JSON d’origine. La sauvegarde reste dans
`raceops/backups/`, local et ignoré. Une erreur de digest est bloquante.
Le test logique ne couvre ni les rôles du cluster ni la reprise à un
instant donné.

## R4 — Retour automatique sur image locale défectueuse

```bash
bash raceops/scripts/release-demo.sh
```

La fixture B répond volontairement 503 à `/readyz`. Le code 20 de
l’opération signale le retour A vérifié et le code 21 un retour non
vérifié. Le script de démonstration doit terminer par 0 après contrôle
des cas. Si le retour ne se vérifie pas, conserver le marqueur et
examiner la cause avant une autre activation. [Preuve 5B](../raceops/evidence/phase5b/release-demo.txt).

## R5 — Retour manuel indépendant GHCR

Sur le même shell, avec `D` défini comme en R1 :

```bash
P='ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2'
workspace="$(mktemp -d /tmp/raceops-digest-rollback.XXXXXXXX)"
python3 raceops/scripts/digest-rollback.py init "$workspace" "$P"
python3 raceops/scripts/digest-rollback.py deploy "$workspace" "$D"
python3 raceops/scripts/digest-rollback.py rollback "$workspace" "$P"
python3 raceops/scripts/digest-rollback.py cleanup "$workspace"
```

Les quatre commandes ont été exécutées séparément en
[phase 6D](../raceops/evidence/phase6d/README.md). D est interrogée sur
`/version`, tandis que P est vérifiée par son label OCI et son contrat
HTTP historique. Les mêmes objets PostgreSQL doivent être disponibles
après chaque changement. En cas d’état en attente ou d’erreur d’identité,
conserver les journaux du projet temporaire, analyser et nettoyer
uniquement via la commande dédiée. Le rollback applicatif ne rembobine
pas les données PostgreSQL.

## R6 — Contrôle des preuves avant remise

```bash
sha256sum --check final-docker-delivery-pack/evidence/SHA256SUMS
git diff --check
```

Pour rejouer le scan sur une image D déjà tirée et vérifiée par R1,
utiliser un répertoire temporaire dédié :

```bash
scan_dir="$(mktemp -d)"
docker image save --output "$scan_dir/image.tar" "$D"
bash raceops/ci/scan.sh "$scan_dir/image.tar" "$scan_dir/reports"
```

Comparer le digest de configuration et la politique. Les nombres
d’avis d’un nouveau scan peuvent évoluer avec la base Trivy.
L’archive d’image temporaire reste hors du dossier de remise.

Les chemins du relevé SHA-256 sont relatifs à la racine du dépôt.
Utiliser ensuite le validateur institutionnel à partir de la version et
des instructions fournies par le cours. Cette étape reste bloquée
tant que ce validateur et la spécification exacte sont indisponibles.
