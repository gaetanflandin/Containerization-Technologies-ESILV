# Publication et vérification d’une release RaceOps

## État de préparation

La [CI distante du push](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/47080335877)
a réussi pour `41a0317f130869a1f00ae800fafc0966ab685817`. Le job de
publication a été ignoré pour ce push. La consultation en lecture seule
des exécutions RaceOps sur la branche a retrouvé ce push et aucun
run manuel.
Ce SHA précède les changements locaux des phases 5A à 5C. La release
doit provenir du **nouveau SHA complet** calculé après le commit retenu.
Aucun manifeste GHCR RaceOps vérifié ne figure dans les preuves locales.

Le workflow déclenché manuellement vérifie la branche, le dépôt et
l’égalité entre l’entrée `source_sha`, le SHA de l’événement et le commit
chargé. Il exécute la validation complète sur ce commit. Le job
`publish`, dépendant de `validate`, vérifie l’archive de l’image testée,
son ID Docker et son étiquette OCI avant de la publier avec `GITHUB_TOKEN`.
Seul ce job a le droit `packages: write`. Le package est
`ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api`.
Le tag contient le SHA complet, l’identifiant du run et la tentative.
Les fixtures sous `raceops/scripts/` sont exclues du contexte de build.
Le tag sert à retrouver la publication. La référence `image@sha256:…`
identifie le manifeste à utiliser.

## Sélection et envoi du commit

Les commandes suivantes sont à exécuter après revue, dans un shell Bash,
depuis la racine du dépôt. Les répertoires de preuves choisis contiennent
les rapports Trivy, les vérifications et les traces des démonstrations sur
données fictives. Les sauvegardes, fichiers de secrets, caches et espaces
de travail Docker temporaires restent hors de cette sélection. Les
attributs Git de six journaux bruts préservent leurs fins de ligne et espaces
capturés tout en gardant les autres contrôles d’espaces.

```bash
set -euo pipefail
test "$(git branch --show-current)" = feature/raceops
git diff --check
git add -- raceops/.dockerignore raceops/.gitignore raceops/README.md \
  raceops/RELEASE.md raceops/ci/smoke.sh raceops/scripts/ \
  raceops/evidence/.gitattributes raceops/evidence/phase3/ \
  raceops/evidence/phase5a/ raceops/evidence/phase5b/
git diff --cached --check
git diff --cached --name-status
git diff --cached --stat
```

Après vérification des fichiers indexés :

```bash
git commit -m "Complete RaceOps recovery and registry release readiness"
SOURCE_SHA="$(git rev-parse --verify HEAD)"
git push origin HEAD:refs/heads/feature/raceops
REPO=gaetanflandin/Containerization-Technologies-ESILV
gh run list --repo "$REPO" --workflow raceops-ci.yml --branch feature/raceops \
  --event push --commit "$SOURCE_SHA"
```

Attendez le résultat de ce push. La validation sera exécutée à nouveau
dans le run de publication sur le même commit.

## Activation du lancement manuel

Vérifiez la branche par défaut et la présence du fichier à son chemin exact :

```bash
DEFAULT_BRANCH="$(gh api "repos/$REPO" --jq .default_branch)"
if ! gh api --method GET "repos/$REPO/contents/.github/workflows/raceops-ci.yml" \
  -f ref="$DEFAULT_BRANCH" --jq .path; then
  printf '%s\n' 'Vérifier le code HTTP et appliquer le bootstrap si le fichier manque.'
fi
```

Lors de cette vérification, GitHub a renvoyé `main` comme branche par défaut
et HTTP 404 pour le chemin du workflow sur cette branche. Si le fichier
manque sur la branche par défaut, `--ref feature/raceops`
ne suffit pas à initialiser `workflow_dispatch`. Demandez au mainteneur
une PR de bootstrap contenant uniquement le fichier suivant au chemin
`.github/workflows/raceops-ci.yml`. Ce bootstrap initialise l’entrée
manuelle sans exécuter de code RaceOps ni publier sur la branche par
défaut. Une fois la PR approuvée et intégrée, sélectionnez
`feature/raceops` pour exécuter la version complète de son workflow.
[Documentation GitHub sur le lancement manuel](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

```yaml
name: RaceOps CI and controlled publication
"on":
  workflow_dispatch:
    inputs:
      source_sha:
        description: Full SHA of the selected feature/raceops revision
        type: string
        required: true
permissions: {}
jobs:
  bootstrap:
    runs-on: ubuntu-latest
    steps:
      - run: echo "Run the RaceOps release workflow on feature/raceops."
```

Avant le lancement, faites configurer l’environnement `raceops-release`
avec des réviseurs obligatoires, une restriction à `feature/raceops` et,
si disponible, l’interdiction d’auto-approbation. Vérifiez l’accès en
écriture du dépôt au package si celui-ci existe déjà.
[Documentation GitHub sur les environnements](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)

```bash
gh workflow run raceops-ci.yml --repo "$REPO" --ref feature/raceops \
  -f source_sha="$SOURCE_SHA"
gh run list --repo "$REPO" --workflow raceops-ci.yml --branch feature/raceops \
  --event workflow_dispatch --commit "$SOURCE_SHA"
```

Prenez l’ID du run manuel correspondant, confirmez son SHA et approuvez
le job `publish` dans **Review deployments** après réussite de `validate`.
En cas de relance, relancez tous les jobs pour produire l’archive de la
nouvelle tentative.

```bash
read -r -p 'ID du run manuel approuvé : ' RUN_ID
test "$(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq .head_sha)" = "$SOURCE_SHA"
test "$(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq .event)" = workflow_dispatch
gh run watch "$RUN_ID" --repo "$REPO" --exit-status
ATTEMPT="$(gh api "repos/$REPO/actions/runs/$RUN_ID" --jq .run_attempt)"
RELEASE_DIR="$(mktemp -d)"
gh run download "$RUN_ID" --repo "$REPO" \
  --name "raceops-release-$SOURCE_SHA-$ATTEMPT" --dir "$RELEASE_DIR"
test "$(sed -n 's/^git_sha=//p' "$RELEASE_DIR/release.env")" = "$SOURCE_SHA"
IMAGE_REF="$(sed -n 's/^image=//p' "$RELEASE_DIR/release.env")"
EXPECTED_DIGEST="$(sed -n 's/^image_digest=//p' "$RELEASE_DIR/release.env")"
test "${IMAGE_REF##*@}" = "$EXPECTED_DIGEST"
```

`release.env` est lu comme des données. Conservez cet artefact et le lien
du run comme preuve de publication.

## Vérification isolée de l’image publiée

Sur un serveur Docker Linux amd64, assurez-vous que le package est lisible
avec la configuration Docker existante. Pour un package privé, utilisez la
méthode autorisée par le dépôt, avec des droits de lecture uniquement.
Ne transmettez aucun jeton en argument du script ni dans les preuves.

```bash
set -o pipefail
bash raceops/scripts/verify-registry.sh "$IMAGE_REF" "$SOURCE_SHA" \
  2>&1 | tee "$RELEASE_DIR/registry-verification.txt"
```

Le script compare le digest du registre à la référence fournie, télécharge
cette référence et vérifie les étiquettes OCI. Il distingue le digest du
manifeste de l’ID Docker local. Le smoke test réutilise la configuration
isolée, vérifie les ports publiés, la santé et le CRUD via NGINX, puis recrée
seulement l’API par la même référence. La fiche de test doit rester
identique et les conteneurs PostgreSQL et NGINX conserver leurs IDs. Le
PostgreSQL du test utilise un tmpfs et le projet temporaire est nettoyé
après le test.

Ce test permet de confirmer une release saine par digest. Il ne démontre
pas encore un retour arrière entre deux artefacts GHCR. Les identifiants
locaux des phases précédentes restent consignés dans leurs propres preuves.

## Contrôles de préparation et dossier de rendu

Pour cette phase, les 12 tests Python, la syntaxe Bash et du code Python
intégré, `actionlint`, le modèle Compose normal et le modèle isolé avec
un digest fictif ont été vérifiés. Les règles de sélection et les
contrôles d’espaces ont été testés sur un index d’un dépôt temporaire.
Les états Docker relevés en lecture seule correspondent aux inventaires
de la phase 5B. Aucun workflow distant ni test de déploiement n’a été
lancé pour cette phase.

Le document `FINAL_DOCKER_DELIVERY_PACK.md` n’a pas été trouvé dans le
dépôt ou son historique local, ni dans les fichiers accessibles sous le
répertoire de travail de l’équipe. Il reste à obtenir les critères exacts
du rendu et à les confronter aux pièces disponibles. Les éléments
à compléter pour RaceOps sont le nouveau SHA validé, le lien du run
manuel approuvé, le digest de manifeste GHCR, l’artefact `release.env`
et le journal de vérification isolée par digest. Conservez les preuves
CI, SBOM, Trivy, sauvegarde et retour arrière local pour le rendu.
