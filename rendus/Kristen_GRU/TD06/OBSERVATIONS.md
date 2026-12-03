# TD06 — Déploiement d'un digest immuable et rollback (Kristen GRU)

Environnement : Windows, Docker Desktop (Engine 29.9.2) et Ubuntu (WSL). Projet `docker-delivery`. Les preuves sont dans `evidence/`, chacune avec son heure UTC.

## Identités

| Release | Référence immuable | Révision source (OCI) |
| --- | --- | --- |
| **P** (connue bonne, TD2) | `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:32c723dbb505ca4fcd576733521430c7e25944a7083a1dfd2113cb30355a3f20` | `03bc34bab877cee7552050931a63e470097974fc` |
| **D** (candidate) | `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:b4dcceaad4f11a8b42bf932f8e5614dd379279366b17ba530e330845b576cb55` | `184f213b146c1e7b08cddf76fe1703246d9cd7f0` |

Voir [previous-release.txt](evidence/previous-release.txt), [release-source.txt](evidence/release-source.txt) et [candidate.txt](evidence/candidate.txt).

## 1. P enregistrée et refus d'un tag mobile

- À 10:54:06 UTC, P était l'image active, et le smoke test passait avec le SHA de P ([before-smoke.txt](evidence/before-smoke.txt)).
- `bash scripts/deploy.sh delivery-api:mutable-tag` → `ERROR: supply exactly one lowercase immutable ghcr.io/...@sha256:<64 hex> reference.`, **`exit_code=64`**. L'image active était toujours P après le refus ([mutable-rejected.txt](evidence/mutable-rejected.txt)).

## 2. Candidat D

**CI : BLOCKED pour mon espace.** Le workflow de l'équipe (`.github/workflows/container-delivery.yml`) publie dans l'espace GHCR privé de Gaëtan, auquel je n'ai pas accès. Je n'ai donc **pas de run CI** qui ait produit D. J'ai construit D localement, depuis le commit `184f213b…` (version `0.3.0`), puis je l'ai publié dans mon propre espace ([candidate-build.txt](evidence/candidate-build.txt), [candidate-push.txt](evidence/candidate-push.txt)). Le digest a été relu sur le registre avec `buildx imagetools inspect`. **Cette chaîne ne remplace pas la garantie « construit une seule fois par la CI ».**

**Scan de D** (Trivy 0.73.0, image exportée en tar, sans le socket Docker) : SBOM CycloneDX ([sbom.cdx.json](evidence/sbom.cdx.json)), rapport sans filtre ([vulnerabilities.json](evidence/vulnerabilities.json)), empreintes vérifiées `OK` ([scanner-artifacts.sha256](evidence/scanner-artifacts.sha256)). Résultat ([scan-summary.txt](evidence/scan-summary.txt)) : **61 HIGH, 143 MEDIUM, 99 LOW, 12 UNKNOWN, 0 CRITICAL, 5 identifiants HIGH corrigeables**. Ce sont les mêmes compteurs que P, ce qui est attendu puisque la base Python est la même. Seul le code source change. La décision de triage du TD5 s'applique.

## 3. Approbation

J'ai ouvert une demande d'approbation pour **le digest exact de D** dans l'[issue n°3](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/issues/3). **`gaetanflandin` a répondu `APPROVED` à 10:58:11 UTC** ([commentaire](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/issues/3#issuecomment-7376029524)). Le relecteur est donc une autre personne que la déployeuse, `kristengru04`. Il n'a pas écrit de raison détaillée. Tout est consigné dans [APPROVAL.md](evidence/APPROVAL.md), et l'approbation a été vérifiée avant le déploiement : D, P et `decision=APPROVED` correspondent exactement (`APPROBATION VÉRIFIÉE`).

Lors d'une première saisie, j'avais tapé `APPROUVED` et une heure approximative. Le fichier a été réécrit avec l'orthographe exacte et l'heure lue sur GitHub avant le déploiement.

## 4. Déploiement de D par digest

`deploy.sh` est lié à la release et aux fichiers de preuve de Gaëtan (son run CI, son `evidence/TD06`). Je l'ai seulement utilisé pour le test de refus. **J'ai exécuté les étapes du runbook à la main**, toujours par digest : `docker pull D`, puis recréation **du seul service `api`** avec `DELIVERY_API_IMAGE=D` (`--no-deps --no-build --force-recreate --wait`).

| | Avant (11:00:20) | Après le déploiement de D (11:00:29) |
| --- | --- | --- |
| Image active | P | **D** |
| db | `6cfbdf2fb415` | `6cfbdf2fb415` |
| api | `fdad115a1a13` | `0b15727d062a` |
| proxy | `5805677dee02` | `5805677dee02` |
| Témoins TD3 | lignes 1 et 2 | lignes 1 et 2 |

Voir [deploy-before.txt](evidence/deploy-before.txt), [deploy.txt](evidence/deploy.txt) et [deploy-after.txt](evidence/deploy-after.txt).

- Smoke avec le SHA de D → **PASS** ([after-smoke.txt](evidence/after-smoke.txt)).
- Écriture réelle sous D : `POST /api/items` → id **34**, `td06-sous-D` ([after-create.txt](evidence/after-create.txt)).

## 5. Déclencheur de rollback et rollback

**Panne de régression volontaire et sans danger** : le même test smoke exige le SHA de P alors que D est actif ([regression-before-rollback.txt](evidence/regression-before-rollback.txt)) :
`git_sha: expected '03bc34ba…', observed '184f213b…'`, **`exit_code=1`**. Seule la valeur attendue change. Ni les données ni l'exposition ne sont touchées.

**Rollback vers P par digest**, en recréant uniquement `api` avec `DELIVERY_API_IMAGE=P` ([rollback.txt](evidence/rollback.txt)) :

| | Après le rollback (11:00:40) |
| --- | --- |
| Image active | **P** (`rolled_back_image=…32c723db…`) |
| db | `6cfbdf2fb415` (inchangé depuis le début) |
| api | `3efb0b92269d` (nouveau conteneur P) |
| proxy | `5805677dee02` (inchangé) |
| Témoins TD3 | lignes 1 et 2 présentes |

Voir [rolled-back-release.txt](evidence/rolled-back-release.txt).

- Smoke avec le SHA de P → **PASS** ([after-rollback-smoke.txt](evidence/after-rollback-smoke.txt)).
- L'item 34, créé **sous D**, est toujours lisible **sous P** ([after-rollback-item.txt](evidence/after-rollback-item.txt)). **Le rollback de l'image ne remonte pas le temps sur la base** : les données écrites par D restent. Si D avait modifié le schéma de façon incompatible, il faudrait un plan de restauration ou de migration séparé (voir TD3 et `scripts/restore.sh`).

## Résultat et limites

**PASS** pour le déploiement par digest approuvé, la détection d'un échec et le rollback vers P : seule l'API change, et la base comme le proxy gardent les mêmes conteneurs.

**BLOCKED / limites :**

- **Pas de run CI** pour D dans mon espace : construction locale (voir section 2).
- `deploy.sh` et `rollback.sh` n'ont pas été utilisés pour le déploiement réel, parce qu'ils sont liés à la release de Gaëtan. Il n'y a donc pas de fichier d'état `deploy/state/current-image` ni de verrou chez moi : la trace de l'état repose sur mes fichiers de preuve.
- Le test de régression utilisé est `smoke.sh` avec le SHA attendu, complété par une vérification de persistance faite à la main. Ce n'est pas `regression.sh`, qui compare avec les preuves de Gaëtan.
- Le relecteur a approuvé sans écrire de raison.
- La source opérationnelle actuelle (les commits de preuves) a un SHA plus récent que la révision OCI de P qui tourne après le rollback. C'est normal : le code de l'image et les fichiers de preuve ne sont pas le même objet.