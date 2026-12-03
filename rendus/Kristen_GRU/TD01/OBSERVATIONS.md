# TD01 — Cycle de vie d'un conteneur (Kristen GRU)

Environnement : Windows avec Docker Desktop et Ubuntu (WSL). Les sorties brutes sont dans `evidence/`. Chaque fichier commence par son heure de capture UTC. Le script de lancement est `scripts/td01-run.sh`, celui du dépôt de l'équipe.

## 1. Docker et image

Image imposée par le cours : `nginxinc/nginx-unprivileged:1.29-alpine`, épinglée par digest. Son identifiant local est `sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`. Les versions de Docker et le type de serveur (Linux) sont dans [step1-checks.txt](evidence/step1-checks.txt).

## 2. Incident : le port 8080 était déjà pris

Le premier lancement, vers 09:56 UTC, a échoué. Docker a créé le conteneur (`Created`) mais n'a pas pu le démarrer :
`ports are not available: exposing port TCP 127.0.0.1:8080 ... returned unexpected status: 500`.
L'erreur est enregistrée dans [step2-container.txt](evidence/step2-container.txt). `curl` renvoyait alors `curl: (7) Failed to connect`. Cette première sortie de `curl` a ensuite été écrasée par la capture réussie, elle n'est donc pas conservée.

Démarche suivie, sans rien modifier avant d'avoir identifié la cause :

| Hypothèse | Test | Résultat |
| --- | --- | --- |
| Un autre conteneur publie 8080 | `docker ps -a` avec les ports | Aucun conteneur en marche sur 8080 (`td02-api` était arrêté) |
| Un programme Windows écoute sur 8080 | `netstat -ano \| findstr :8080` dans PowerShell | `0.0.0.0:8080 LISTENING`, PID 6340 |
| Quel programme ? | `Get-Process -Id 6340` | `TNSLSNR`, le listener d'Oracle Database |

Correction ciblée : j'ai arrêté uniquement le service Oracle TNS Listener, puis relancé Docker Desktop. J'ai supprimé seulement le conteneur `td01-web` raté, après avoir vérifié son label `course.lab=TD01`. Le relancement a ensuite fonctionné.

Le premier `curl` juste après le démarrage a renvoyé `curl: (56) Connection reset by peer`. Nginx n'avait pas encore fini de démarrer. Deux secondes plus tard, la même requête a réussi.

## 3. Conteneur en marche

`curl -i http://127.0.0.1:8080/` a renvoyé `HTTP/1.1 200 OK`, `Server: nginx/1.29.8`, avec la page « Welcome to nginx! » ([step2-http-response.txt](evidence/step2-http-response.txt)).

Dans [step3-inspection.txt](evidence/step3-inspection.txt) :
- `docker ps` et `docker inspect` (état `running`) prouvent que le conteneur tourne ;
- `docker top` prouve que des processus Nginx s'exécutent dans le conteneur ;
- `docker port` prouve la liaison `127.0.0.1:8080`, uniquement en loopback ;
- `curl` prouve que le serveur répond réellement en HTTP.

## 4. Arrêt, redémarrage et recréation

Mes prédictions avant les changements sont dans [step4-predictions.txt](evidence/step4-predictions.txt).

| Étape | Heure UTC | ID du conteneur | État | HTTP |
| --- | --- | --- | --- | --- |
| Origine | 10:05:29 | `f2c7726bc668…` | running | 200 |
| Après `docker stop` | 10:05:29 | `f2c7726bc668` | `Exited (0)` | échec, `curl: (7)`, code `000` |
| Après `docker start` | 10:05:33 | `f2c7726bc668…` (identique) | running | 200 |
| Après `docker rm` puis le script | 10:05:34 | `03bd5535e344…` (nouveau) | running | 200 |

Toutes les prédictions se sont vérifiées.

- `docker start` relance **le même objet** conteneur, donc l'ID ne change pas.
- `docker rm` supprime le conteneur. Le script fait ensuite un `docker run`, qui crée **un nouvel objet** à partir de la même image, donc l'ID change.
- L'image est restée présente pendant tout le cycle (`image_still_present=sha256:80597010…`). Supprimer un conteneur ne supprime pas son image.

Fichiers : [original](evidence/step4-original-id.txt), [arrêté](evidence/step4-stopped.txt), [redémarré](evidence/step4-restarted.txt), [recréé](evidence/step4-recreated.txt).

## 5. Nettoyage

À 10:05:38 UTC, `docker ps -a --filter name=td01-web` ne renvoie plus aucun conteneur, et l'image est conservée (`image_kept=sha256:80597010…`). Voir [step5-cleanup.txt](evidence/step5-cleanup.txt). Je n'ai utilisé ni `docker system prune` ni aucune suppression large.

## Résultat et limites

**PASS** pour le cycle de vie : même ID après `start`, nouvel ID après recréation, HTTP qui fonctionne en marche et qui échoue à l'arrêt, image conservée.

Limites :
- les mesures sont faites sur une seule machine Windows/WSL ;
- l'arrêt du service Oracle est temporaire : il faudra le refaire si Oracle redémarre (au démarrage de Windows par exemple) ;
- la page servie est la page par défaut de Nginx, ce TD ne teste pas encore notre application.