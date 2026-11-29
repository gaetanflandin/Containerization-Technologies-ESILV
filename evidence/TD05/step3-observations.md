# TD05 — Étape 3. Durcissement et vérification des usages permis

## Contrôles appliqués

L’API tourne avec l’UID et le GID `10001:10001`, et NGINX avec `101:101`. Ces identités limitent les droits sur les fichiers et les processus. Compose retire toutes les capacités Linux des deux services et active `no-new-privileges:true`, qui empêche l’obtention de nouveaux privilèges lors de l’exécution d’un programme. Les processus principaux ont des masques `CapEff` et `CapBnd` à zéro et `NoNewPrivs` vaut 1. Les limites mémoire, CPU et processus ont été conservées. [Avant](step3-runtime-before.txt) · [Après](step3-runtime-after.txt)

Les racines de l’API et de NGINX sont montées en lecture seule afin de protéger les fichiers de l’image contre les écritures à l’exécution. Les besoins observés sont couverts par des montages temporaires privés en mode `0700`, avec le propriétaire du service et les options `noexec,nosuid,nodev`.

| Service | Chemin | Limite | Usage |
| --- | --- | ---: | --- |
| API | `/tmp` | 16 Mio | Fichiers temporaires des workers Gunicorn |
| NGINX | `/tmp` | 1 Mio | PID NGINX |
| NGINX | `/var/cache/nginx` | 16 Mio | Répertoires temporaires utilisés par NGINX pour traiter les requêtes et réponses |

PostgreSQL conserve le volume `td03-pgdata` inscriptible sous `/var/lib/postgresql/data` pour les transactions. Sa racine reste inscriptible pour préserver le fonctionnement de son point d’entrée et son répertoire de socket `/var/run/postgresql`. Les processus PostgreSQL tournent en `70:70`. L’API et la base conservent le montage `td03-pgsecret` en lecture seule. [Montages et permissions](step3-runtime-after.txt)

## Vérification

`docker compose -p docker-delivery config --quiet` et `git diff --check` ont réussi. Compose a recréé les trois services avec `--no-build` en réutilisant leurs images épinglées et les deux volumes TD03. Le Dockerfile utilisait déjà `USER 10001:10001` et n’avait aucun marqueur TD05. Il est resté intact, tout comme la configuration NGINX et le digest API de `release.env`. Les empreintes du SBOM et du rapport de scan concordent toujours. [Validation](step3-validation.txt) · [Démarrage](step3-startup.txt)

Les trois services sont `healthy`. Via NGINX sur `127.0.0.1:8080`, les routes `/healthz`, `/readyz` et `/version` répondent HTTP 200. La version et la révision OCI attendues sont toujours servies. Le smoke test et la régression ont confirmé que l’API atteint PostgreSQL et que les deux témoins TD03 conservent leurs IDs, noms et dates. Aucun port hôte n’est publié pour l’API ou la base. [Services](hardened-ps.txt) · [HTTP](step3-http.txt) · [Smoke test](smoke-hardened.txt) · [Régression](regression-hardened.txt)

Les métadonnées et les requêtes permises ont été vérifiées. L’essai d’écriture interdite reste à faire à l’étape 4.
