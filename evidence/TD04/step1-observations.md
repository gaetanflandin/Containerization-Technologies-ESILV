# TD04 — Étape 1. Modèle Compose

Compose regroupe `proxy`, `api` et `db` dans le projet `docker-delivery`. Les trois images sont épinglées par digest. L’API utilise la référence de `release.env`. Les dépendances attendent l’état `service_healthy` dans l’ordre base → API → proxy. Les limites de TD03 restent de 256 Mio, 1 CPU et 128 processus pour l’API et la base. Le proxy a des limites de 128 Mio, 0,5 CPU et 64 processus.

Seul NGINX publie `127.0.0.1:8080`, ce qui limite l’écoute publiée à l’interface de boucle locale. Le proxy rejoint `edge` et atteint `api:8000`. L’API rejoint aussi le bridge interne `data`, où elle joint `db:5432`. PostgreSQL rejoint uniquement `data`. NGINX résout `api` via le DNS Docker, transmet les en-têtes de proxy et applique des délais bornés. Son contrôle local `/proxy-healthz` vérifie que NGINX répond. L’essai avec le mauvais port amont et le contrôle HTTP 502 sont réservés à la suite du TD.

Les volumes externes `td03-pgdata` et `td03-pgsecret` conservent leurs noms et leur cycle de vie indépendant de Compose. La base et l’API montent le volume de secret en lecture seule et reçoivent le chemin `/run/secrets/postgres_password.txt`. PostgreSQL conserve la base et le rôle `delivery` ainsi que le montage SQL en lecture seule. Les témoins IDs `1` et `2` ont été relus et comparés aux preuves TD03 avant l’arrêt.

`docker compose -p docker-delivery config --quiet` et `nginx -t` ont validé la configuration. Le test de syntaxe NGINX s’est exécuté dans un conteneur auxiliaire sans réseau. L’inspection des labels et des IDs identifie les ressources appartenant à TD03 et évite de retirer celles d’un autre projet. L’ancien réseau a été retiré après contrôle de l’absence de connexions. Les deux volumes ont conservé leurs métadonnées. La stack n’a pas été créée.

[État TD03 avant arrêt](step1-td03-before.txt) · [Validation](step1-validation.txt) · [Modèle résolu](resolved-compose.yaml) · [Retrait TD03](step1-cleanup.txt)
