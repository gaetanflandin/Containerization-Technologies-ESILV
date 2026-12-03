# TD03 — Réseau privé, persistance et restauration (Kristen GRU)

Environnement : Windows, Docker Desktop (Engine 29.9.2) et Ubuntu (WSL). Les sorties brutes sont dans `evidence/`, chacune avec son heure UTC.

- Image API : ma release du TD2, `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:32c723db…`, lue depuis `rendus/Kristen_GRU/TD02/release.env`.
- Script de lancement : `scripts/td03-run.sh` de l'équipe. Je lui ai ajouté une option `RELEASE_ENV_FILE` pour qu'il puisse lire mon `release.env`. Sans cette variable, il lit toujours celui de la racine.

## 1. Ressources

Voir [step1-resources.txt](evidence/step1-resources.txt), capturé à 10:23:12 UTC.

- Réseau `td03-private` : `bridge`, **`Internal=true`**, donc aucune route vers l'extérieur. Labels `course.lab=TD03` et `course.environment=course-lab`.
- Volumes `td03-pgdata` (données) et `td03-pgsecret` (secret), avec les mêmes labels.
- Le fichier secret `postgres_password.txt` est en mode `0440`, avec le propriétaire UID 70 (postgres) et le groupe GID 10001 (l'API). Il a été généré aléatoirement dans le volume, sans que sa valeur soit jamais affichée, écrite dans un fichier du dépôt ou passée en argument. PostgreSQL et l'API le lisent via `POSTGRES_PASSWORD_FILE`.

## 2. Communication privée

Au démarrage ([step2-startup.txt](evidence/step2-startup.txt)), le script attend que PostgreSQL soit prêt (`pg_isready`), vérifie que la table `public.items` existe, puis lance l'API.

Inspection ([step2-verification.txt](evidence/step2-verification.txt)) :

| Conteneur | Utilisateur | Ports publiés | Mémoire | Processus max |
| --- | --- | --- | --- | --- |
| `postgres` | utilisateur de l'image | **`{}`** | 256 Mo | 128 |
| `delivery-api` | `10001:10001` | **`{}`** | 256 Mo | 128 |

Aucun port n'est publié sur la machine. Pour tester la communication, j'ai lancé un conteneur pair temporaire sur `td03-private`, en lecture seule et sans capacités ([step2-private-check.txt](evidence/step2-private-check.txt), 10:27:14 UTC) :

- DNS de Docker : `postgres -> 172.18.0.2`, `delivery-api -> 172.18.0.3` ;
- `GET http://delivery-api:8000/readyz` → **200**, `{"dependency":"postgres","status":"ready"}`. Ce contrôle prouve que l'API ouvre réellement une connexion à PostgreSQL.

**Limite :** tout autre conteneur ajouté à `td03-private` pourrait aussi joindre ces services. Le réseau isole de l'extérieur, pas entre les conteneurs d'un même réseau.

## 3. Persistance après remplacement des conteneurs

J'ai créé deux témoins :

- **SQL** : `INSERT` direct, qui a donné l'id `1`, `td03-sql-102715`, créé le `2026-12-03 10:27:15.502289+00` ([step3-witness-sql.txt](evidence/step3-witness-sql.txt)) ;
- **API** : `POST /api/items` depuis le pair → **201**, id `2`, `td03-api-102715` ([step3-witness-api.txt](evidence/step3-witness-api.txt)).

J'ai ensuite **supprimé les deux conteneurs** avec `docker rm -f`, après avoir vérifié leur label `TD03`, puis je les ai recréés avec le même script et le même volume ([step3-replacement.txt](evidence/step3-replacement.txt)).

| | Avant (10:27:16) | Après (10:27:25) |
| --- | --- | --- |
| ID `postgres` | `fad741ea0368` | `de865472b910` |
| ID `delivery-api` | `e1b1c3b6d012` | `5bbbd6903c64` |
| Témoin 1 | `1\|td03-sql-102715\|…10:27:15.502289+00` | identique |
| Témoin 2 | `2\|td03-api-102715\|…10:27:16.386457+00` | identique |

Voir [step3-before.txt](evidence/step3-before.txt), [step3-after.txt](evidence/step3-after.txt) et [step3-comparison.txt](evidence/step3-comparison.txt).

Les IDs ont changé, ce sont donc **de nouveaux conteneurs**. Les données sont pourtant identiques : elles vivent dans le volume nommé, pas dans le conteneur. Un simple `docker restart` ne l'aurait pas prouvé, puisqu'il garde le même conteneur.

## 4. Sauvegarde et restauration sur une cible jetable

**Sauvegarde** ([step4-backup.txt](evidence/step4-backup.txt), 10:29:50 UTC) : j'ai lancé `pg_dump -Fc` (format custom) via le socket local du conteneur, sans transmettre de mot de passe, vers `backups/td03.dump`. Ce fichier est ignoré par Git et en mode `0600`.

- `test -s` : PASS, 2 738 octets ;
- catalogue `pg_restore --list` : `Format: CUSTOM`, `TABLE public items`, `TABLE DATA public items` ([step4-archive-list.txt](evidence/step4-archive-list.txt)) ;
- SHA-256 : `9ec48b54c9eda51a505eb50dd857a32587de868d93899870e1b5c465186a77df` ([step4-checksum.txt](evidence/step4-checksum.txt)).

**Restauration** avec mon script `scripts/restore.sh` ([step4-restore.txt](evidence/step4-restore.txt), de 10:29:51 à 10:29:56 UTC) :

1. Le checksum recalculé est identique au checksum enregistré : **OK**. Sans cette correspondance, le script aurait refusé de restaurer.
2. Il crée une cible jetable `delivery-restore-20261203t102951z`, avec un volume neuf, le réseau `none` et des liaisons de port `{}`.
3. Il vérifie que la cible est vide avant restauration (`public.items` absente).
4. Il lance `pg_restore --exit-on-error --single-transaction` : **la restauration a duré 1 s**.
5. Résultat : **2 items restaurés**, identiques aux originaux. L'item attendu `2|td03-api-102715|…` est présent.
6. **RESULT: PASS**. Le script a ensuite supprimé le conteneur et le volume jetables, par leur nom exact.

**La base de travail n'a pas été touchée** ([step4-working-before.txt](evidence/step4-working-before.txt), [step4-working-after.txt](evidence/step4-working-after.txt), [step4-comparison.txt](evidence/step4-comparison.txt)). Elle contient les mêmes lignes avant et après, et les mêmes conteneurs sont toujours en marche (`delivery-api` healthy).

## Résultat et limites

**PASS** pour les trois affirmations : communication privée sans port publié, données qui survivent au remplacement des conteneurs, sauvegarde vérifiée et restaurable dans une cible séparée.

Limites :

- la sauvegarde ne contient que l'état de 10:29:50 UTC : toute écriture postérieure serait perdue. Ce n'est pas un plan complet de reprise après sinistre ;
- la sauvegarde est stockée sur la même machine que la base ; une vraie production la copierait ailleurs ;
- la restauration est testée dans une cible jetable. Remettre des données dans la base de travail serait une opération séparée, à faire avec prudence ;
- `docker compose down -v` ou la suppression du volume `td03-pgdata` détruirait les données : ce n'est jamais une procédure de récupération.