# TD02 — Construction, publication et passage à TD03

## Construction et cache

Le Dockerfile utilise deux étapes. Dans `builder`, la commande suivante installe les dépendances dans `/install`. L’étape `runtime` copie le résultat avec `COPY --from=builder` et ajoute le code de l’API.

```dockerfile
RUN python -m pip install --require-hashes --prefix=/install -r requirements.txt
```

`requirements.txt` fixe les versions et liste les empreintes SHA-256 autorisées. Avec `--require-hashes`, pip vérifie que chaque distribution téléchargée correspond à une empreinte attendue. Une distribution différente fait échouer l’installation.

Docker copie `requirements.txt` avant l’installation et ajoute le code de l’API plus tard. Si le fichier des dépendances et les entrées de cette couche restent identiques, Docker peut réutiliser la couche d’installation.

| Preuve | Lignes marquées `CACHED` |
| --- | ---: |
| [build-first.txt](build-first.txt) | 0 |
| [build-second.txt](build-second.txt) | 9 |
| [build-corrected.txt](build-corrected.txt) | 8 |

Les deux premiers journaux portent sur la révision `5c165cfab2186f287acc3d5a6c64f8f18caa2e70`. Le journal corrigé correspond à l’image finale `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`.

## Utilisateur et métadonnées OCI

```bash
git rev-parse HEAD
docker image inspect delivery-api:07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955 \
  --format '{{json .Config.Labels}} {{.Config.User}}'
```

L’image exécute Gunicorn avec l’UID et le GID `10001`. Ce compte non-root limite les privilèges du processus dans le conteneur. Les labels OCI donnent la version du logiciel (`2.0.0`), l’URL source (`https://github.com/gaetanflandin/Containerization-Technologies-ESILV`) et le commit de construction (`07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`).

[image-inspection.txt](image-inspection.txt) conserve l’inspection de l’image antérieure. [step5-release.txt](step5-release.txt) contient l’inspection de l’image finale et la comparaison avec le SHA de Git et les deux réponses de l’API.

## Résultats HTTP

Les requêtes GET ont été exécutées sur `127.0.0.1:8080` avec l’image locale, puis sur `127.0.0.1:8081` avec l’image tirée par digest. Les publications de ports sont consignées dans [step3-container.txt](step3-container.txt) et [step4-container.txt](step4-container.txt).

| Endpoint | Résultat sur les deux conteneurs |
| --- | --- |
| `/healthz` | HTTP 200, le processus API répond. |
| `/version` | HTTP 200, version `2.0.0` et SHA complet identique au label OCI de l’image finale. |
| `/readyz` | HTTP 503, `not_ready`, dépendance `postgres`. L’API répond, mais elle ne peut pas utiliser PostgreSQL, volontairement absent à cette étape. |

Réponses enregistrées dans [step3-http.txt](step3-http.txt) et [step4-http.txt](step4-http.txt).

## Publication GHCR

```bash
sha=07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955
image=ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api
docker tag "delivery-api:$sha" "$image:$sha"
docker --config /tmp/td02-ghcr push "$image:$sha"
docker --config /tmp/td02-ghcr buildx imagetools inspect "$image:$sha"
digest=sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e
docker --config /tmp/td02-ghcr pull "$image@$digest"
```

Le premier push a transféré les couches, puis GHCR a renvoyé `error from registry: denied`. Le message ne précise pas la cause. Le second push a publié l’image et annoncé le digest ci-dessus. [push.txt](push.txt) conserve les deux sorties. [registry-digest.txt](registry-digest.txt) confirme le digest de l’index OCI lu dans GHCR et [pull-digest.txt](pull-digest.txt) confirme le pull par cette référence.

Un tag peut être redirigé vers une autre image, même si son nom est un SHA Git. Le digest identifie le contenu publié dans le registre. `release.env` fixe la référence `image@sha256:…` en utilisant le digest confirmé par GHCR. Le SHA Git identifie le code source utilisé pour construire l’image.

## Nettoyage et suite

```bash
docker inspect td02-api --format '{{index .Config.Labels "course.lab"}}'
docker stop 35d4d53bb3e45c1b1677cc2ba70a6887d08731ede02d44865bb7067e7efdce6c
docker rm 35d4d53bb3e45c1b1677cc2ba70a6887d08731ede02d44865bb7067e7efdce6c
ss -ltn 'sport = :8080'
```

Le conteneur `td02-api` portait le label `course.lab=TD02`. Il a été arrêté puis supprimé par son ID. Le contrôle de [step5-cleanup.txt](step5-cleanup.txt) montre que le port TCP 8080 est libre. Le conteneur de test par digest et la configuration GHCR temporaire avaient déjà été supprimés à l’étape 4. La référence est prête pour le Live Checkpoint et pour TD03, où PostgreSQL sera ajouté.
