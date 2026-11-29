# TD04 — Étape 2. État de référence avant incident

Le commit local `f4c8ff6bf9c001fbe3b1d077edddd0145d837370` versionne uniquement `compose.yaml` et `nginx/nginx.conf`. Il fixe la configuration de référence avec l’amont NGINX `api:8000`. `docker compose -p docker-delivery config --quiet` et `git diff --cached --check` ont réussi avant le commit. [SHA](known-good-sha.txt)

`docker compose -p docker-delivery up --detach --no-build --wait --wait-timeout 120` a lancé la base, puis l’API et le proxy. `docker compose ps` indique `healthy` pour les trois services. L’inspection confirme les références et identifiants des trois images épinglées, les montages et les réseaux attendus. Seul le proxy publie `127.0.0.1:8080`. [Démarrage](step2-startup.txt) · [État des services](ps-healthy.txt) · [Inspection](step2-runtime.txt)

Les tests `curl` depuis l’hôte vérifient le chemin complet via NGINX. `/healthz` confirme que l’API répond, `/readyz` que l’API atteint PostgreSQL et `/version` que l’image servie rapporte `2.0.0` et le commit d’application `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`. Les trois routes répondent HTTP 200. [Réponses HTTP](step2-http.txt) · [Journaux bornés du proxy et de l’API](step2-proxy-api-logs.txt)

Le service `db` remonte le volume externe `td03-pgdata`, et la base et l’API montent `td03-pgsecret` en lecture seule. Une transaction SQL en lecture seule a retrouvé les témoins `1` et `2`. Leurs identifiants, noms et dates de création correspondent aux preuves TD03. [Lignes](step2-persistent-records.jsonl) · [Comparaison](step2-record-comparison.txt)

La stack reste en service avec la configuration de référence. L’incident HTTP 502 est réservé à l’étape suivante.
