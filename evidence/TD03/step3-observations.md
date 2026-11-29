# TD03 — Étape 3. Essai interrompu avant le remplacement

L’expérience doit comparer deux témoins avant et après la suppression puis la recréation des conteneurs, en conservant `td03-pgdata`. Le schéma SQL autorise un `INSERT` qui fournit seulement `name` et laisse PostgreSQL attribuer `id` et `created_at`. Les tests de l’API confirment le contrat `POST /api/items` avec un objet JSON contenant `name`, puis `GET /api/items/<id>`.

L’inspection initiale a confirmé les labels TD03, le réseau `td03-private`, les volumes nommés et l’absence de ports hôte publiés. L’INSERT direct a renvoyé l’enregistrement `id=1`, `name=td03-sql-d8c17ee4412b4e1d`.

Le conteneur pair s’est arrêté pendant le contrôle HTTP de disponibilité, avant le POST. Le code de vérification a tenté de lire `Request.method` sur une requête GET. Python a renvoyé `AttributeError: 'Request' object has no attribute 'method'`. L’essai a été interrompu avant la relecture SQL, l’arrêt des services et leur remplacement. La persistance reste à démontrer.

Preuves disponibles dans [step3-initial.txt](step3-initial.txt) et [step3-before.txt](step3-before.txt).

## Reprise réussie

`Request.get_method()` renvoie la méthode déduite par urllib, même lorsque le constructeur ne reçoit aucun argument `method`. Le témoin SQL existant a été relu avec `docker exec … psql`. Un seul POST depuis un pair temporaire sur `td03-private` a créé l’item API. Le GET par identifiant a renvoyé le même objet avant le remplacement.

| Témoin | Avant et après |
| --- | --- |
| SQL | ID `1`, `td03-sql-d8c17ee4412b4e1d`, `2026-11-29T14:03:02.800562+00:00` |
| API | ID `2`, `td03-api-d8c17ee4412b4e1d`, `Sun, 29 Nov 2026 14:06:23 GMT` |

Après contrôle des labels, `docker stop` et `docker rm` ont ciblé les deux identifiants d’origine. Leur absence a été vérifiée avant de relancer `bash scripts/td03-run.sh`. PostgreSQL est passé de `6a16c4af93c4` à `7ecef43f3bba`, et l’API de `12b8aecb6b3c` à `e806730a059d`. Le réseau et les volumes `td03-pgdata` et `td03-pgsecret` ont été conservés. Les liaisons de ports hôte sont restées vides.

`pg_isready` a confirmé que PostgreSQL acceptait les connexions. Le pair a obtenu HTTP 200 sur `/healthz`, `/readyz` et `/api/items/2`. Les deux témoins ont conservé leurs trois champs à l’identique. Les anciens conteneurs ayant été supprimés, la relecture confirme que les données ont survécu dans le volume PostgreSQL.

[Avant, avec l’erreur initiale conservée](step3-before.txt) · [Remplacement](step3-replacement.txt) · [Après](step3-after.txt) · [Comparaison](step3-comparison.txt)
