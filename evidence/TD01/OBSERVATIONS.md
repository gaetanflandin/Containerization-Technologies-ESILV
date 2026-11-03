Observations : Container Lifecycle

1. Vérification de Docker et de l'image

Le serveur Docker fonctionne sous Linux avec Docker Desktop 29.9.2.

L'image Nginx imposée par le cours a été téléchargée avec la commande `docker pull`.

- Image : `nginxinc/nginx-unprivileged:1.29-alpine`
- Plateforme : `linux/amd64`
- SHA256 : `8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`

2. Création du conteneur

Le script `scripts/td01-run.sh` a permis de créer un conteneur nommé `td01-web`.

- État : `running`
- Port : `127.0.0.1:8080 → 8080/tcp`
- Labels : `course.lab=TD01` et `course.environment=course-lab`
- Restart policy : `no`

La commande `curl -i http://127.0.0.1:8080/` a renvoyé `HTTP/1.1 200 OK`, confirmant que Nginx fonctionne.

3. Inspection du conteneur

Les commandes utilisées sont :

- `docker ps` : vérification de l'état du conteneur.
- `docker inspect` : identification de l'image, de l'ID et de l'état.
- `docker top` : observation d'un processus Nginx master et de huit workers.
- `docker port` : confirmation du port local `127.0.0.1:8080`.
- `docker logs` : observation du démarrage et des requêtes HTTP.

Ces vérifications confirment que le conteneur fonctionne et que le serveur est accessible localement.

## 4. Arrêt, redémarrage et recréation

Identifiant original :

`d727ed08cd7db5a26f04c3ea1a1ad5a03a82d7c50fdd50266d11c89419809aaa`

Après `docker stop`, le conteneur est passé à `Exited (0)` et la connexion HTTP a échoué avec `curl: (7)`.

Après `docker start`, le conteneur a conservé son identifiant original et HTTP a de nouveau renvoyé `200 OK`.

Après `docker rm` et une nouvelle exécution du script, le nouvel identifiant était :

`02534a95ce705e3cb85219e0b923f6e2413616f75716a06eeb29b533cd6cb8fb`

Explication : `docker start` redémarre un conteneur existant, ce qui conserve son identifiant. En revanche, `docker rm` supprime le conteneur et `docker run` crée un nouvel objet avec un identifiant différent.

5. Nettoyage final

Le nouveau conteneur `td01-web` a été arrêté et supprimé.

La commande `docker ps -a --filter name=td01-web` ne retourne aucun conteneur.

L'image Nginx reste disponible localement avec le même identifiant SHA256.

6. Échecs et observations particulières

- La requête HTTP après l'arrêt a échoué avec `curl: (7)`, comme prévu.
- Une requête du navigateur vers `/favicon.ico` a renvoyé `404`, sans empêcher le fonctionnement de la page principale.
- Aucun problème bloquant n'a été constaté lors des dernières vérifications.

Conclusion

Ce TD a permis de comprendre la différence entre une image et un conteneur Docker, ainsi que le cycle de vie d'un conteneur : création, exécution, arrêt, redémarrage et suppression.

Il a également permis de vérifier les processus, le réseau et les réponses HTTP du serveur Nginx.