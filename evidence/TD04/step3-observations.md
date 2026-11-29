# TD04 — Étape 3. Incident NGINX et diagnostic

Le commit de référence `f4c8ff6bf9c001fbe3b1d077edddd0145d837370` contient l’amont `api:8000`. Avant l’essai, les trois services étaient `healthy`, `/healthz` renvoyait HTTP 200 via NGINX et les deux témoins TD03 correspondaient aux résultats de référence. Le commit donne un point de comparaison précis et permettra de rétablir la configuration à l’étape suivante. [État initial](step3-baseline.txt)

Le seul changement a été `api:8000` → `api:8001` dans `nginx/nginx.conf`. La commande `docker compose -p docker-delivery up --detach --no-build --no-deps --force-recreate proxy` a recréé uniquement NGINX. La première requête, pendant le démarrage du proxy, a donné le code curl `000` (sortie 56, aucune réponse HTTP). Cette capture est conservée. Après HTTP 204 sur le contrôle local `/proxy-healthz`, la même requête sur `/healthz` a reçu **HTTP 502**. [Diff](proxy-diff.txt) · [Relance du proxy](step3-proxy-recreate.txt) · [Première capture](incident-status-initial.txt) · [Statut 502](incident-status.txt) · [Corps HTTP](incident-body.txt)

Le 502 est la réponse visible du proxy lorsque l’échange avec l’amont échoue. NGINX a journalisé `connect() failed (111: Connection refused)` vers `172.19.0.2:8001/healthz`. Un pair temporaire sur `docker-delivery_edge` a résolu `api` vers cette même adresse, obtenu `ECONNREFUSED` sur `8001` et HTTP 200 sur `/healthz` et `/readyz` via `api:8000`. Ces observations identifient le port amont erroné comme cause du 502. [Journal NGINX](incident-proxy-logs.txt) · [Diagnostic](step3-diagnosis.txt)

Une panne de l’API ou de PostgreSQL est écartée pour cet essai. Les deux conteneurs sont restés `healthy` avec les mêmes IDs et heures de démarrage. `pg_isready` a confirmé que PostgreSQL acceptait les connexions et le `/readyz` direct a confirmé l’accès de l’API à la base. [Services](incident-ps.txt) · [Journal API](incident-api-logs.txt)

L’amont fautif `api:8001` reste dans le fichier et dans le proxy actif. La modification n’est pas indexée. [Horodatage de la capture](incident-start.txt)
