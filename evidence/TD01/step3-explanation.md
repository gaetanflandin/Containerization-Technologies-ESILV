TD01

Step 3 : Inspection des processus et du réseau

- Processus actifs : La commande `docker top td01-web` confirme que Nginx fonctionne avec un processus principal (master) et huit processus secondaires (workers).

- Configuration réseau : La commande `docker port td01-web` montre que le port 8080 du conteneur est associé à `127.0.0.1:8080` sur notre machine. Le service est donc accessible uniquement via l'interface locale.

- Réponse HTTP : La commande `curl -i http://127.0.0.1:8080/` renvoie `HTTP/1.1 200 OK`, ce qui confirme que le serveur web répond correctement.

- État du conteneur : La commande `docker inspect` confirme que le conteneur `td01-web` est actif (`running`) et utilise l'image Nginx imposée par le cours.




Step 4 : Prédictions et observations

1. Arrêt du conteneur

Prédictions
Avant d'exécuter `docker stop td01-web`, je prévois que :

- **Identifiant :** il restera identique.
- **État :** le conteneur passera de `running` à `exited`.
- **HTTP :** le serveur ne sera plus accessible et la requête échouera.
- **Image :** l'image Nginx restera disponible localement.

Observations réelles
Après l'exécution de `docker stop td01-web` :

- L'identifiant est resté identique.
- Le conteneur est passé à `Exited (0)`.
- La requête HTTP a échoué avec l'erreur `curl: (7) Failed to connect`.
- L'image Nginx est toujours disponible.

Conclusion : toutes les prédictions sont confirmées.

2. Redémarrage du conteneur

Prédictions
Avant d'exécuter `docker start td01-web`, je prévois que :

- **Identifiant :** il restera identique.
- **État :** le conteneur repassera à `running`.
- **HTTP :** le serveur répondra de nouveau.
- **Image :** elle restera disponible localement.

#Observations réelles

Après l'exécution de `docker stop`, `docker rm` puis `bash scripts/td01-run.sh` :

- Identifiant : le nouveau conteneur possède l'identifiant `02534a95ce70...`, différent de l'ancien `d727ed08cd7d...`.
- État : le conteneur a disparu après `docker rm`, puis le nouveau est passé à `running`.
- HTTP : le serveur est redevenu accessible et la requête a renvoyé `HTTP/1.1 200 OK`.
- Image : l'image Nginx est restée disponible avec le même identifiant SHA256.

Conclusion : toutes les prédictions sont confirmées. La suppression détruit le conteneur, mais pas son image. Sa recréation génère un nouvel identifiant.

3. Suppression et recréation du conteneur

Prédictions
Avant de supprimer puis recréer `td01-web`, je prévois que :

- Identifiant : l'ancien conteneur sera supprimé et le nouveau aura un identifiant différent.
- État : le conteneur disparaîtra après sa suppression, puis le nouveau sera `running`.
- HTTP : le serveur sera inaccessible après la suppression, puis fonctionnera à nouveau après la recréation.
- Image : l'image Nginx restera disponible pendant toute l'opération.

Observations réelles
À compléter après les commandes de suppression et de recréation.