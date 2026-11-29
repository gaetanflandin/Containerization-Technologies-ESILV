# TD05 — Modèle de menace et image examinée

Périmètre. La stack locale `docker-delivery` est accessible par NGINX sur `127.0.0.1:8080`. Les trois services étaient `healthy`. Le smoke test et la régression ont confirmé la disponibilité, l’identité de la version et les deux témoins TD03. Les tests de réfutation ci-dessous sont proposés pour les prochaines étapes. [État Compose](before-ps.txt) · [Smoke test](before-smoke.txt) · [Régression](before-regression.txt)

## A. Démon Docker

- **Actif et entrée possible.** Le contrôle de Docker Engine et les ressources de la machine qui l’héberge. Un processus compromis pourrait franchir la limite entre son conteneur et le plan d’administration si on lui donne le socket Docker, un accès à l’API du démon ou des privilèges hôte.
- **Impact et contrôle.** L’accès au démon permettrait de gérer d’autres conteneurs et de demander des montages sensibles. L’administration passe par un client de confiance. Les services et futurs outils de scan doivent fonctionner sans socket Docker monté, sans racine ou périphériques de l’hôte, sans mode privilégié et sans partage d’espaces de noms hôte. Le scan pourra recevoir une archive de l’image préparée depuis l’hôte.
- **Test de réfutation.** Inspecter les montages et `HostConfig` des services et du futur conteneur de scan. Un montage du socket, de la racine hôte ou un mode hôte interdit fait échouer le contrôle avant exécution.
- **Observation.** Les trois services inspectés n’ont aucun de ces accès explicitement configuré. L’inventaire n’a trouvé aucun conteneur Trivy, Syft ou Grype à inspecter. [Inspection Docker](step1-runtime.txt)

## B. Réseau PostgreSQL

- **Actif et entrée possible.** La base PostgreSQL. Un client local ou un conteneur attaché au mauvais réseau pourrait tenter d’atteindre le port 5432.
- **Impact et contrôle.** Un accès non autorisé permettrait de lire ou d’altérer des données selon les droits obtenus. Garder PostgreSQL sur le bridge interne `data`, sans port hôte. Limiter l’accès à ce réseau à l’API et à la base.
- **Test de réfutation.** Vérifier les membres du réseau et les liaisons de ports. Un pair attaché uniquement à `edge` ne doit pas pouvoir établir de connexion TCP vers PostgreSQL, même en testant l’adresse connue du conteneur. Depuis l’API, `/readyz` doit continuer de confirmer l’accès à la base.
- **Observation.** Le proxy est sur `edge`, l’API sur `edge` et `data`, et PostgreSQL uniquement sur `data` avec `Internal=true`. Les liaisons hôte de l’API et de PostgreSQL sont vides. [Réseaux et ports](step1-runtime.txt) · [Disponibilité](before-smoke.txt)

## C. Fichier de mot de passe PostgreSQL

- **Actif et entrée possible.** La valeur du mot de passe. Un utilisateur local dans un conteneur pourrait la lire si le fichier était monté dans trop de services ou lisible par tous.
- **Impact et contrôle.** Un lecteur non autorisé pourrait s’authentifier avec le rôle applicatif. Monter `td03-pgsecret` en lecture seule uniquement dans l’API et la base. Limiter le fichier à `0440`, propriétaire UID `70`, groupe GID `10001`. Transmettre son chemin à Docker.
- **Test de réfutation.** Avec une identité distincte, sans groupe autorisé ni capacité de contournement, tenter d’ouvrir le fichier en lecture sans en afficher les octets. Si l’ouverture réussit, le contrôle échoue. Vérifier aussi que les deux identités autorisées conservent leur accès.
- **Observation.** Les deux montages sont en lecture seule. Les contrôles de lisibilité ont réussi pour PostgreSQL et l’API, et `stat` confirme le mode et les propriétaires attendus. La valeur n’a pas été lue pour produire ces preuves. [Montages et métadonnées](step1-runtime.txt)

## D. Racine de l’API et du proxy

- **Actif et entrée possible.** Le code et la configuration dans les conteneurs. Un processus compromis pourrait tenter de modifier des fichiers ou de laisser une modification persistante sur la couche inscriptible du conteneur.
- **Impact et contrôle.** Une écriture pourrait altérer le comportement du service. Prévoir une racine en lecture seule pour l’API et le proxy, des utilisateurs non-root, la suppression des capacités inutiles, `no-new-privileges` et des zones temporaires inscriptibles limitées aux besoins mesurés.
- **Test de réfutation.** Dans un conteneur de test jetable, tenter de créer un fichier témoin neuf hors des montages inscriptibles, dans un répertoire dont les droits permettraient l’écriture sur une racine inscriptible. Après durcissement, attendre `EROFS` et confirmer que le fichier est absent. Une écriture réussie ou un simple refus lié aux droits ne valide pas la racine en lecture seule. Tester séparément le fonctionnement des chemins temporaires et les requêtes autorisées.
- **Observation.** L’API et NGINX sont déjà non-root. Leurs racines restent inscriptibles et les options de durcissement explicites restent à appliquer. Gunicorn utilise `/tmp`. NGINX écrit son PID dans `/tmp/nginx.pid` et ses chemins temporaires compilés pointent vers `/var/cache/nginx`. PostgreSQL monte `td03-pgdata` en écriture sous `/var/lib/postgresql/data`. [Configuration effective](step1-runtime.txt) · [Gunicorn](../../gunicorn.conf.py) · [NGINX](../../nginx/nginx.conf)

## E. Identité immuable de l’image

- **Actif et entrée possible.** La correspondance entre l’API testée, celle qui tourne et celle qui sera inspectée. Une référence par tag, une erreur de saisie ou une substitution de l’archive pourrait conduire à analyser une autre image.
- **Impact et contrôle.** Le rapport de sécurité serait attribué au mauvais artefact. Conserver la référence GHCR par digest, comparer la référence et l’identifiant local du conteneur avec l’image résolue depuis `release.env`, puis lier les futures preuves à ce digest.
- **Test de réfutation.** Donner une référence attendue différente à un contrôle en lecture seule. Il doit signaler l’écart et bloquer le scan, sans changer la stack.
- **Observation.** La référence du conteneur et l’ID local concordent avec l’image résolue par le digest de registre enregistré. Les labels OCI indiquent la version `2.0.0` et la révision `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`. [Référence horodatée](image-under-review.txt) · [Inspection de l’image](step1-runtime.txt)

## F. Dépendance d’exécution

- **Actif et entrée possible.** Le chemin de données entre l’API et PostgreSQL. Le pilote Python `psycopg` traite les échanges avec la base. Un défaut dans cette dépendance ou ses bibliothèques pourrait être sollicité par un échange inattendu sur cette connexion.
- **Impact et contrôle.** Un défaut pourrait, par exemple, interrompre les requêtes à la base et rendre des routes indisponibles. Inventorier les paquets et versions de l’image exacte avec le SBOM, puis utiliser un scanner pour identifier les avis applicables. Examiner les conditions d’exploitation et les versions corrigées avant de décider du traitement.
- **Test de réfutation.** Vérifier que le futur SBOM du digest enregistré contient `psycopg` à la version observée. Une absence ou une version différente met en cause la couverture de l’inventaire ou l’identité de l’artefact. Une alerte éventuelle doit être vérifiée dans son contexte d’usage.
- **Observation.** `importlib.metadata.version("psycopg")` dans le conteneur API renvoie `3.2.9`. Le code utilise ce pilote pour joindre PostgreSQL. Aucun résultat de scan n’a été produit à cette étape. [Dépendance installée](step1-runtime.txt) · [Code d’accès à la base](../../app/database.py)

## Compromis retenu

Une racine en lecture seule réduit les écritures possibles sur l’API et le proxy. Des zones temporaires ciblées doivent rester accessibles, par exemple `/tmp` pour Gunicorn et le PID NGINX, ainsi que les chemins nécessaires au traitement des requêtes NGINX. Le volume PostgreSQL reste distinct et inscriptible pour que les transactions survivent au remplacement d’un conteneur. Ce compromis garde les écritures nécessaires sans ouvrir toute la racine de l’API et du proxy.

## Exemple documentaire non évalué

Page publique « Docker Engine security ». Équipe responsable indiquée ici par l’éditeur de la documentation, **Docker Docs**. Date de revue de cet exemple, **29 novembre 2026**. Le lien a été ouvert le jour de la revue et la page portant ce titre a été chargée. [Docker Engine security](https://docs.docker.com/engine/security/)
