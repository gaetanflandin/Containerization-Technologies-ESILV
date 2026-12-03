# TD04 — Compose et diagnostic d'un incident proxy (Kristen GRU)

Environnement : Windows, Docker Desktop (Engine 29.9.2) et Ubuntu (WSL). Projet Compose `docker-delivery`. Les sorties brutes sont dans `evidence/`, chacune avec son heure UTC.

- Image API : `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:32c723db…` (ma release du TD2, révision `03bc34ba…`).
- Définitions : `compose.yaml` et `nginx/nginx.conf` du dépôt de l'équipe.
- Commit de référence connu bon : `1874dee34ffe610095311fdcd46626a876217fdc` ([known-good-sha.txt](evidence/known-good-sha.txt)).

## 1. Du TD3 au modèle Compose

Avant de supprimer quoi que ce soit, j'ai vérifié les labels `course.lab=TD03` des conteneurs `delivery-api` et `postgres` et du réseau `td03-private`, ainsi que la présence des volumes `td03-pgdata` et `td03-pgsecret` ([step1-td03-before.txt](evidence/step1-td03-before.txt)). J'ai ensuite supprimé les deux conteneurs et le réseau. **Les volumes ont été conservés.**

`docker compose config --quiet` valide le modèle. Sa version résolue est dans [resolved-compose.yaml](evidence/resolved-compose.yaml) :

- 3 services : `proxy` (Nginx), `api`, `db` ;
- **seul `proxy` publie un port**, `127.0.0.1:8080:8080`. `api` et `db` n'ont que `expose` ;
- 2 réseaux : `edge` (proxy et api) et `data` (api et db, `internal: true`) ;
- les volumes externes `td03-pgdata` et `td03-pgsecret` sont repris tels quels ;
- un ordre de démarrage basé sur la santé : `db` doit être healthy avant `api`, et `api` avant `proxy`.

## 2. État connu bon (10:33 UTC)

- `docker compose up --wait` : les 3 services sont **healthy** ([step2-startup.txt](evidence/step2-startup.txt), [ps-healthy.txt](evidence/ps-healthy.txt)).
- Via le proxy ([step2-http.txt](evidence/step2-http.txt)) : `/healthz` répond `ok`, `/readyz` répond `ready` (dépendance `postgres`), et `/version` donne `git_sha 03bc34ba…`.
- **Données du TD3 conservées** ([step2-persistence.txt](evidence/step2-persistence.txt)) : les lignes 1 (`td03-sql-102715`) et 2 (`td03-api-102715`) sont identiques à celles du TD3, et `GET /api/items/2` les renvoie à travers le proxy. `PASS: témoins TD03 intacts`.
- `scripts/smoke.sh` avec mon SHA attendu donne `PASS` ([step2-smoke.txt](evidence/step2-smoke.txt)).
- Port publié : `127.0.0.1:8080` ([proxy-port.txt](evidence/proxy-port.txt)).

## 3. Incident

**Comment la panne a été injectée.** Je travaillais seule. J'ai donc utilisé une commande préparée avec l'aide de Claude, qui modifie `nginx/nginx.conf` en choisissant **au hasard, sans l'afficher**, une panne parmi trois possibles entre le proxy et l'API. Je ne connaissais pas la cause avant de la diagnostiquer. Seul le proxy a été recréé.

**Première observation : 10:35:33 UTC** ([incident-start.txt](evidence/incident-start.txt)).
- `GET http://127.0.0.1:8080/healthz` → **HTTP 502** ([incident-status.txt](evidence/incident-status.txt), [incident-body.txt](evidence/incident-body.txt)).
- Pourtant, les 3 services étaient **healthy** ([incident-ps.txt](evidence/incident-ps.txt)). Un conteneur sain ne garantit donc pas que la chaîne complète fonctionne.

**Hypothèses, puis tests faits avant toute modification** ([step3-diagnosis.txt](evidence/step3-diagnosis.txt), 10:37:35 UTC) :

| Hypothèse | Test | Observation | Conclusion |
| --- | --- | --- | --- |
| H2 : l'API ne répond pas | Appel direct `http://api:8000` depuis un conteneur pair sur le réseau `edge`, sans passer par le proxy | `/healthz` 200, `/readyz` 200 `ready` | Écartée |
| H3 : la base a un problème | `pg_isready` dans `db` | `accepting connections` | Écartée. De toute façon, une base indisponible donnerait un 503 renvoyé par l'API, pas un 502 |
| H1 : la configuration du proxy vers l'API est fausse | Contrôle interne du proxy, puis son journal | `/proxy-healthz` 204, et dans le log : `apii could not be resolved (110: Operation timed out)` | **Confirmée** |

Journal complet : [incident-proxy-logs.txt](evidence/incident-proxy-logs.txt). Côté API, aucune requête n'est arrivée ([incident-api-logs.txt](evidence/incident-api-logs.txt)).

**Cause, confirmée par la différence avec la version connue bonne** ([proxy-diff.txt](evidence/proxy-diff.txt)) :
```diff
-            set $api_upstream api:8000;
+            set $api_upstream apii:8000;
```
Le proxy cherchait un service `apii`, qui n'existe pas sur le réseau. Le DNS de Docker n'a donc rien résolu, et Nginx a répondu 502 parce qu'il ne pouvait pas joindre son amont.

## 4. Réparation minimale et vérification

J'ai remis le fichier à sa version connue bonne (`git checkout -- nginx/nginx.conf`), validé le modèle avec `compose config --quiet` ([step4-validation.txt](evidence/step4-validation.txt)), puis **recréé uniquement le proxy** avec `--no-deps --force-recreate` ([step4-proxy-recreate.txt](evidence/step4-proxy-recreate.txt)).

| Service | Avant (10:38:12) | Après (10:38:19) |
| --- | --- | --- |
| db | `37df782262a4` | `37df782262a4` (inchangé) |
| api | `81e084fb0da2` | `81e084fb0da2` (inchangé) |
| proxy | `21e062a0b031` | `aad39ab97a74` (recréé) |

Voir [step4-before.txt](evidence/step4-before.txt) et [step4-after.txt](evidence/step4-after.txt).

La même requête qu'au moment de l'incident :
- `/healthz` passe de **502 à 200** ([repaired-status.txt](evidence/repaired-status.txt), [repaired-body.json](evidence/repaired-body.json)) ;
- `/readyz` répond `ready` ([repaired-ready.json](evidence/repaired-ready.json)) ;
- `/version` répond avec la même révision `03bc34ba…` ([repaired-version.json](evidence/repaired-version.json)) ;
- `smoke.sh` → `PASS` ([step4-smoke.txt](evidence/step4-smoke.txt)) ;
- le port publié est toujours `127.0.0.1:8080` uniquement, et les 3 services sont healthy ([ps-final.txt](evidence/ps-final.txt)).

## Résultat et limites

**PASS** : la pile Compose démarre de façon reproductible, avec seulement le proxy exposé en loopback et les données du TD3 conservées. L'incident a été diagnostiqué par élimination avant toute modification, puis corrigé par un changement d'une ligne et la recréation d'un seul service.

Ce que cet exercice ne teste pas, ou les limites :

- **`scripts/regression.sh` n'a pas été utilisé.** Il compare l'état avec les preuves du TD3 de Gaëtan (`evidence/TD03/…`) et avec son SHA de référence `07bbc1e7…`. Sur mes données et ma release, il échouerait pour cette raison, pas à cause d'une régression. J'ai fait à la place ma propre vérification : comparaison avec mes témoins du TD3 (section 2) et `smoke.sh` avec mon SHA.
- La panne a été injectée par un script que j'ai lancé moi-même. La cause était cachée, mais pas choisie par une autre personne.
- Une seule classe de panne a été rencontrée : un mauvais nom d'hôte amont. Les deux autres possibilités du script (mauvais port amont, protocole HTTPS vers un amont HTTP) n'ont pas été observées.
- Ce TD ne teste ni le durcissement (TD5) ni le déploiement d'une nouvelle image (TD6).