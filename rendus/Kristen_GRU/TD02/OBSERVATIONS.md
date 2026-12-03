# TD02 — Construire, tester et publier l'image de l'API (Kristen GRU)

Environnement : Windows, Docker Desktop (Engine 29.9.2) et Ubuntu (WSL). Les sorties brutes sont dans `evidence/`, chacune avec son heure de capture UTC. Le `Dockerfile` et le `.dockerignore` sont ceux du dépôt de l'équipe.

## 1. Définition de l'image

Le `Dockerfile` a deux étapes :

- **`builder`** installe les dépendances avec `pip install --require-hashes`. pip refuse tout paquet dont l'empreinte SHA-256 ne correspond pas à `requirements.txt`.
- **`runtime`** repart de la même image Python, épinglée par digest. Elle copie seulement les dépendances installées et le code de l'API, puis lance Gunicorn sous l'utilisateur **10001:10001** (non-root).

Le `.dockerignore` exclut Git, les environnements locaux, les tests, les preuves et les sauvegardes du contexte de build.

## 2. Identité de la source et builds

- SHA Git au moment du build : `03bc34bab877cee7552050931a63e470097974fc` ([source-sha.txt](evidence/source-sha.txt), 10:11:49 UTC).
- Deux builds identiques, avec la version `0.2.0`, ce SHA et l'URL du dépôt en arguments ([build-first.txt](evidence/build-first.txt), [build-second.txt](evidence/build-second.txt)).

| Journal | Lignes `CACHED` |
| --- | ---: |
| build-first | 8 |
| build-second | 9 |

**Limite honnête :** le premier build n'était pas « à froid ». J'avais déjà construit la même source plus tôt dans la matinée (image `delivery-api:local`). La plupart des couches étaient donc déjà en cache, y compris l'installation des dépendances. Le second build réutilise une couche de plus. Les deux montrent que Docker réutilise une couche tant que ses entrées (fichiers copiés, instruction) ne changent pas.

Inspection de l'image ([image-inspection.txt](evidence/image-inspection.txt)) :

- `user=10001:10001` ;
- labels OCI : `revision=03bc34ba…` (le même SHA que la source), `source=https://github.com/gaetanflandin/Containerization-Technologies-ESILV`, `version=0.2.0` ;
- healthcheck : `GET /healthz` toutes les 30 s, avec un délai d'attente de 5 s, un démarrage de 10 s et 3 essais.

## 3. Test local du contrat HTTP

Le conteneur `td02-api` (label `course.lab=TD02`) est publié uniquement sur `127.0.0.1:8080 → 8000`. PostgreSQL est volontairement absent. `POSTGRES_PASSWORD=unused-td02-placeholder` est une valeur factice imposée par le TD, pas un vrai secret.

Avant de lancer ce conteneur, j'ai inspecté puis supprimé mon ancien `td02-api` arrêté, issu d'un essai précédent (image `delivery-api:td02`, état `exited`) : voir [step0-old-container.txt](evidence/step0-old-container.txt).

Résultats ([step3-http.txt](evidence/step3-http.txt)) :

| Route | Code | Réponse | Interprétation |
| --- | --- | --- | --- |
| `/healthz` | 200 | `status: ok` | Le processus API tourne (liveness) |
| `/version` | 200 | `git_sha: 03bc34ba…`, `version: 0.2.0` | Identique au label OCI de l'image |
| `/readyz` | 503 | `not_ready`, `dependency: postgres` | L'API fonctionne mais ne peut pas joindre PostgreSQL, ce qui est attendu |

Remarque : `/readyz` a répondu environ 14 s après les deux autres routes (10:12:02 puis 10:12:16 UTC). L'API attend l'échec de sa connexion à une base absente avant de renvoyer 503.

## 4. Publication sur GHCR et test par digest

La connexion au registre s'est faite avec un token saisi de façon masquée, dans une configuration Docker temporaire supprimée à la fin. Aucun token n'apparaît dans les preuves.

1. **Premier essai, BLOCKED :** connexion réussie, mais le push a été refusé avec `permission_denied: The token provided does not match expected scopes`. Mon token n'avait pas la permission `write:packages`. Erreur conservée dans [push-denied-scope.txt](evidence/push-denied-scope.txt).
2. **Second essai, avec un token qui a `write:packages` :** push réussi ([push.txt](evidence/push.txt)), avec le tag `03bc34ba…` et le digest `sha256:32c723dbb505ca4fcd576733521430c7e25944a7083a1dfd2113cb30355a3f20`.
3. Référence immuable relue sur le registre ([registry-digest.txt](evidence/registry-digest.txt)) :
   `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:32c723db…`
4. Le pull par digest a renvoyé le même digest ([pull-digest.txt](evidence/pull-digest.txt)).

J'ai ensuite lancé l'image **par son digest** ([step4-container.txt](evidence/step4-container.txt), [step4-http.txt](evidence/step4-http.txt), 10:19:25 UTC) :

- `/healthz` → 200 ;
- `/version` → 200, `git_sha: 03bc34bab877cee7552050931a63e470097974fc` ;
- `/readyz` → 503 `not_ready`.

**Le SHA renvoyé par l'image publiée est identique au SHA de la source et au label OCI.** On sait donc exactement quel code tourne.

Mon digest est enregistré dans `rendus/Kristen_GRU/TD02/release.env`. Le `release.env` de la racine reste celui de l'équipe, qui sert au Compose et au TD6.

## 5. Nettoyage

À 10:19:39 UTC, `td02-api` est supprimé. L'image publiée reste disponible en local (`image_kept=sha256:32c723db…`). Voir [step5-cleanup.txt](evidence/step5-cleanup.txt).

## Résultat et limites

**PASS** : image non-root construite depuis un SHA connu, contrat HTTP conforme (liveness OK, readiness 503 sans base), publication par digest et même SHA après le pull.

Limites :

- le premier build n'était pas à froid (voir section 2) ;
- le tag `03bc34ba…` peut être déplacé sur le registre, alors que le digest ne le peut pas. Pour la suite, seul le digest doit servir à déployer ;
- l'URL `source` pointe vers le dépôt de l'équipe, alors que l'image est publiée sous mon propre espace GHCR ;
- ce TD ne teste pas encore la base de données : c'est l'objet du TD3.