# TD04 — Diagnostic d’un incident NGINX

## État de référence et première observation

Le commit de référence est `f4c8ff6bf9c001fbe3b1d077edddd0145d837370`. Les trois services de `docker-delivery` étaient `healthy`. Via NGINX, `/healthz`, `/readyz` et `/version` renvoyaient HTTP 200. L’API rapportait la version `2.0.0` et la révision `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`. La référence de `release.env` et celle du conteneur concordaient. [SHA de référence](known-good-sha.txt) · [Modèle](resolved-compose.yaml) · [Démarrage](step2-startup.txt) · [Services](ps-healthy.txt) · [HTTP](step2-http.txt) · [Images](step2-runtime.txt)

```text
ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e
```

Le premier `GET http://127.0.0.1:8080/healthz` après la recréation du proxy a eu lieu à **2026-11-29T15:23:08Z**. Le proxy démarrait encore et curl a enregistré `000` avec le code de sortie 56. Aucune réponse HTTP n’a été reçue à cet instant. À **2026-11-29T15:24:05Z**, timestamp de `incident-start.txt`, la même requête a reçu **HTTP 502** après confirmation que le contrôle local NGINX répondait HTTP 204. [Premier horodatage](incident-start-initial.txt) · [Premier statut](incident-status-initial.txt) · [Premier état](incident-ps-initial.txt) · [Horodatage du 502](incident-start.txt) · [Statut](incident-status.txt) · [Corps](incident-body.txt)

## Diagnostic

Trois causes étaient possibles. Les observations ont permis de les distinguer.

| Hypothèse | Observation |
| --- | --- |
| Port amont erroné | Seul `api:8000` avait été changé en `api:8001`. NGINX a résolu le nom et journalisé `Connection refused` vers `172.19.0.2:8001`. Un pair du réseau `edge` a obtenu le même refus sur le port 8001. |
| Défaillance de l’API | L’API était `healthy` et le pair a obtenu HTTP 200 sur `api:8000/healthz`. |
| Défaillance de PostgreSQL | La base était `healthy` et `pg_isready` indiquait qu’elle acceptait les connexions. En direct sur `api:8000/readyz`, HTTP 200 et `status: ready` confirmaient que l’API pouvait interroger PostgreSQL. |

Le mauvais port amont explique donc le 502 observé pendant cet essai. Le 502 est la réponse renvoyée par NGINX lorsque sa connexion vers cet amont échoue. [Diff](proxy-diff.txt) · [Journal NGINX](incident-proxy-logs.txt) · [Journal API](incident-api-logs.txt) · [Diagnostic direct](step3-diagnosis.txt) · [État des services](incident-ps.txt)

## Correction et rejeu

La directive a été rétablie à `set $api_upstream api:8000;`. La comparaison avec le commit de référence et `docker compose config --quiet` ont réussi. Seul NGINX devait relire la configuration réparée. Compose l’a recréé avec `--no-deps`. Le proxy est passé de `0e3b6e089334` à `eb338f6a3c4d`. Les IDs et les heures de démarrage de l’API (`829623a4dd2d`) et de PostgreSQL (`1aa1d84e678e`) sont restés identiques. [Validation](step4-validation.txt) · [Recréation](step4-proxy-recreate.txt) · [Avant](step4-before.txt) · [Après](step4-after.txt)

Le même GET sur `/healthz` est passé de HTTP 502 à HTTP 200 avec `status: ok`. `/readyz` a répondu HTTP 200 avec `status: ready` et `dependency: postgres`. `/version` a répondu HTTP 200 avec la version et la révision de référence. [Statut incident](incident-status.txt) · [Statut réparé](repaired-status.txt) · [Santé](repaired-body.json) · [Disponibilité](repaired-ready.json) · [Version](repaired-version.json) · [Statuts HTTP](step4-http-statuses.txt)

Le smoke test a réussi. Deux exécutions de la régression en lecture seule ont confirmé les noms et dates de création des témoins SQL `1` et `2`, dont l’item API `2` relu par GET. L’API utilise toujours le digest attendu, les volumes `td03-pgdata` et `td03-pgsecret` sont conservés et seul NGINX publie `127.0.0.1:8080`. [Smoke](step4-smoke.txt) · [Régression](step4-regression.txt) · [Port](proxy-port.txt) · [Journaux bornés après réparation](step4-proxy-api-logs.txt) · [Services finaux](ps-final.txt) · [Vérification finale](step5-verification.txt)

## Limites

L’exercice couvre une erreur de port reproductible et son diagnostic sur une stack locale. PostgreSQL est resté disponible pendant l’essai. Ce résultat ne mesure ni la reprise après une panne réelle de la base, ni le comportement sous charge, ni la disponibilité en production.
