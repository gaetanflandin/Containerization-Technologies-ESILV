# TD03 — Isolation réseau, persistance et restauration

## 1. Communication privée

PostgreSQL et l’API sont connectés à `td03-private`, un réseau Docker de type `bridge` avec `Internal=true`. Les inspections des deux conteneurs affichent `PortBindings={}`. Les ports `5432/tcp` et `8000/tcp` n’ont aucune liaison vers un port de l’hôte.

```bash
docker network inspect td03-private --format 'Network={{.Name}} Driver={{.Driver}} Internal={{.Internal}} Labels={{json .Labels}}'
for service in postgres delivery-api; do
  docker container inspect "$service" --format 'Name={{.Name}} Image={{.Config.Image}} Status={{.State.Status}} Labels={{json .Config.Labels}} Networks={{json .NetworkSettings.Networks}} PortBindings={{json .HostConfig.PortBindings}} Ports={{json .NetworkSettings.Ports}} Memory={{.HostConfig.Memory}} NanoCPUs={{.HostConfig.NanoCpus}} PidsLimit={{.HostConfig.PidsLimit}}'
done
docker exec delivery-api python -c 'import os,socket; host=os.environ["DATABASE_HOST"]; assert host == "postgres" and os.environ["DATABASE_PORT"] == "5432"; print("API Docker DNS:",host,"->",socket.gethostbyname(host))'
```

L’API utilise `postgres:5432` et son test DNS a résolu `postgres` vers `172.18.0.2` lors de l’essai. Le pair temporaire ci-dessous, lancé avec la référence lue dans `release.env`, a obtenu HTTP 200 et `{"dependency":"postgres","status":"ready"}` sur `http://delivery-api:8000/readyz`. Ce contrôle de l’API ouvre une connexion PostgreSQL et exécute `SELECT 1`.

```bash
docker run --rm -i --pull=never --network td03-private --read-only --cap-drop ALL \
  --label course.lab=TD03 --label course.environment=course-lab \
  --entrypoint python "$DELIVERY_API_IMAGE" - "$COURSE_API_PRIVATE_PORT"
```

Le code de test, fourni sur l’entrée standard du pair, utilisait `socket.gethostbyname` et `urllib.request.urlopen`. Les services échangent donc sur le bridge privé sans publication de leurs ports. Les autres conteneurs autorisés à rejoindre le bridge peuvent atteindre ces adresses. L’isolation réseau reste une mesure parmi les contrôles d’accès. [Inspection, DNS et HTTP](step2-verification.txt) · [Configuration](../../scripts/td03-run.sh)

## 2. Persistance après remplacement

Après vérification des labels, `docker stop` et `docker rm` ont ciblé les deux identifiants d’origine. Leur absence a été vérifiée avec `docker container ls -a --no-trunc`. `bash scripts/td03-run.sh` a créé de nouveaux conteneurs en remontant le volume de données `td03-pgdata`.

| Service | ID d’origine supprimé | Nouvel ID |
| --- | --- | --- |
| PostgreSQL | `6a16c4af93c4` | `7ecef43f3bba` |
| API | `12b8aecb6b3c` | `e806730a059d` |

| Témoin | Avant et après le remplacement |
| --- | --- |
| SQL | ID `1`, nom `td03-sql-d8c17ee4412b4e1d`, date `2026-11-29T14:03:02.800562+00:00` |
| API | ID `2`, nom `td03-api-d8c17ee4412b4e1d`, date HTTP `Sun, 29 Nov 2026 14:06:23 GMT` |

Le témoin SQL a été relu avec `docker exec --user postgres postgres psql`, en sélectionnant `id`, `name` et `created_at`. Le pair a créé le second témoin par `POST /api/items` (HTTP 201), puis l’a relu par `GET /api/items/2` avant et après le remplacement (HTTP 200). Les trois champs de chaque témoin concordent. `docker restart` conserve le même conteneur et sa couche d’écriture. La disparition des anciens IDs suivie d’une relecture avec un nouveau conteneur PostgreSQL démontre que les données sont restées dans le volume. Le journal avant remplacement conserve l’erreur du premier pair corrigée avec `Request.get_method()`. [État initial](step3-initial.txt) · [Avant](step3-before.txt) · [Remplacement](step3-replacement.txt) · [Après](step3-after.txt) · [Comparaison](step3-comparison.txt)

## 3. Restauration indépendante

`pg_dump -Fc` a produit `backups/td03.dump`, une archive PostgreSQL au format custom de **2 746 octets**. `docker exec -i postgres pg_restore --list < backups/td03.dump` a listé la table `public.items`, ses données et sa séquence. `sha256sum backups/td03.dump` a produit l’empreinte suivante, contrôlée de nouveau avant la restauration et après le nettoyage.

```text
ab3edcc5daa35195e131ef7658fa02750145e40054aded5db57146163eaff700
```

Le conteneur `td03-restore` a utilisé le volume neuf `td03-restore-data`, `--network none` et aucun port hôte. Le volume de données de travail n’y était pas monté. La base jetable `delivery_restore` était dépourvue de la table `public.items` avant la commande suivante.

```bash
docker exec -i --user postgres td03-restore pg_restore -w -U delivery \
  -d delivery_restore --exit-on-error --single-transaction --verbose < backups/td03.dump
```

Les lignes restaurées ont les mêmes IDs, noms et dates que les deux lignes d’origine. La date SQL de l’item API est `2026-11-29T14:06:23.295788+00:00` dans les deux bases. Après l’essai, les mêmes lignes étaient toujours présentes dans la base de travail. Ses deux services avaient gardé leurs IDs et leurs heures de démarrage. PostgreSQL acceptait les connexions et l’API répondait HTTP 200 sur `/healthz` et `/readyz`. [Archive](step4-backup.txt) · [Catalogue](step4-archive-list.txt) · [Empreinte](step4-checksum.txt) · [Restauration et erreur initiale d’inspection](step4-restore.txt) · [Originaux](step4-original-records.jsonl) · [Restaurés](step4-restored-records.jsonl) · [Comparaison](step4-comparison.txt)

**Durée de restauration non vérifiable.** Le catalogue donne l’heure de création de l’archive. Le journal de restauration ne contient ni chronométrage ni horodatages de début et de fin de `pg_restore`.

Le test démontre la récupération des données capturées par cette archive dans une base indépendante. Les écritures postérieures au point de sauvegarde restent hors de cette archive. L’exercice ne valide ni un plan complet de reprise, ni un délai maximal de reprise (RTO), ni une perte maximale de données (RPO).

## État à la remise

`bash -n scripts/td03-run.sh` a réussi. Les conteneurs de travail sont actifs, PostgreSQL accepte les connexions et l’API est `healthy` avec `/readyz` à HTTP 200. Le bridge interne et les volumes `td03-pgdata` et `td03-pgsecret` sont présents. Les liaisons de ports hôte sont vides. Le conteneur de restauration et son volume jetable sont absents après leur nettoyage ciblé. Les répertoires `secrets/` et `backups/` restent ignorés par Git. [Nettoyage enregistré](step4-cleanup.txt)
