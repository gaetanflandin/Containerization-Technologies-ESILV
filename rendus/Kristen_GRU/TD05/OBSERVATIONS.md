# TD05 — Durcissement, analyse de l'image et rejeu (Kristen GRU)

Environnement : Windows, Docker Desktop (Engine 29.9.2) et Ubuntu (WSL). Projet `docker-delivery`. Les preuves sont dans `evidence/`, chacune avec son heure UTC. Voir aussi [THREAT_MODEL.md](THREAT_MODEL.md) et [TRIAGE.md](TRIAGE.md).

## 1. Image analysée = image en marche

[image-under-review.txt](evidence/image-under-review.txt) : l'image analysée et celle du conteneur `api` en marche sont **identiques**, `ghcr.io/kristengru04/…/delivery-api@sha256:32c723db…`. Avant l'analyse, les 3 services étaient healthy et le smoke test passait ([before-ps.txt](evidence/before-ps.txt), [before-smoke.txt](evidence/before-smoke.txt)).

## 2. SBOM et scan, sans le socket Docker

- L'image a été exportée en archive tar (50 Mo), puis montée **en lecture seule** dans le conteneur Trivy. Le socket Docker n'a jamais été monté.
- Trivy 0.73.0 (image épinglée). La base de failles a été téléchargée de **10:42:16 à 10:43:03 UTC**, depuis `mirror.gcr.io/aquasec/trivy-db:2` ([scanner-db-status.txt](evidence/scanner-db-status.txt), [trivy-vulnerabilities-stderr.txt](evidence/trivy-vulnerabilities-stderr.txt)).
- [sbom.cdx.json](evidence/sbom.cdx.json) : format **CycloneDX**, **101 composants**.
- [vulnerabilities.json](evidence/vulnerabilities.json), sans filtre : **0 CRITICAL, 61 HIGH, 143 MEDIUM, 99 LOW, 12 UNKNOWN**, soit 18 identifiants HIGH distincts, dont 5 avec correctif.
- Empreintes vérifiées avec `sha256sum -c` ([scanner-artifacts.sha256](evidence/scanner-artifacts.sha256)) : `sbom.cdx.json: OK`, `vulnerabilities.json: OK`.

**Décision de triage** (détails dans `TRIAGE.md`) : les 5 failles HIGH corrigeables (dont CVE-2026-84782 sur OpenSSL et CVE-2026-85091 sur zlib) seront corrigées en **reconstruisant l'image sur une base Python corrigée**. Le nouveau digest sera ensuite rescanné, retesté et approuvé. Les 13 autres sont acceptées de façon temporaire, **avec une revue au plus tard le 10 décembre 2026**.

## 3. Contrôles actifs

À 10:45:30 UTC ([runtime-controls.txt](evidence/runtime-controls.txt)) :

| Service | Utilisateur | Racine en lecture seule | Capacités | no-new-privileges | Écriture permise | Limites |
| --- | --- | --- | --- | --- | --- | --- |
| api | `10001:10001` | oui | `ALL` retirées | oui | tmpfs `/tmp` 16 Mo, `noexec` | 256 Mo, 128 processus |
| proxy | `101:101` | oui | `ALL` retirées | oui | tmpfs `/tmp` 1 Mo et `/var/cache/nginx` 16 Mo | 128 Mo, 64 processus |
| db | utilisateur de l'image | **non** (exception) | celles par défaut | non | volume de données | 256 Mo, 128 processus |

- Dans le processus API ([api-identity.txt](evidence/api-identity.txt)) : `uid=10001`, **`CapEff: 0000000000000000`**, **`NoNewPrivs: 1`**, et le fichier secret est lisible.
- Dans le proxy ([proxy-identity.txt](evidence/proxy-identity.txt)) : `uid=101`, `CapEff: 0000000000000000`, `NoNewPrivs: 1`.
- PostgreSQL ([postgres-process.txt](evidence/postgres-process.txt)) : ses processus permanents tournent en **UID 70**, non-root. L'exception d'écriture est justifiée dans `THREAT_MODEL.md`.

## 4. Action interdite et action autorisée

- **Interdite** ([root-write-denied.txt](evidence/root-write-denied.txt)) : `docker exec --user 0 … touch /app/td05-denied` → `touch: cannot touch '/app/td05-denied': Read-only file system`, **`exit_code=1`**. Le refus vient bien de la **racine en lecture seule**, et pas d'un problème de droits sur un fichier : l'erreur indique `Read-only file system` alors même que la commande tourne en root.
- **Autorisée** juste après ([allowed-after-denial.txt](evidence/allowed-after-denial.txt)) : smoke `PASS`, avec liveness, readiness et identité de la release.
- **Secret** ([secret-leak-check.txt](evidence/secret-leak-check.txt)) : un conteneur isolé (réseau `none`, lecture seule, UID 10001) a cherché la valeur exacte du mot de passe dans tous mes fichiers `rendus/Kristen_GRU/`. Résultat : **PASS, aucune fuite**. Ce contrôle ne détecte pas une version transformée du mot de passe, par exemple encodée.

## 5. Rejeu de la définition connue bonne, puis retour

- Commit connu bon du TD4 : `1874dee…`. `git diff` entre ce commit et l'actuel, sur `compose.yaml`, `nginx/` et `Dockerfile`, ne montre **aucune différence** ([step5-definition-diff.txt](evidence/step5-definition-diff.txt)). Le durcissement était déjà présent dans la définition de l'équipe au TD4. Je ne l'ai pas modifié : je l'ai vérifié.
- J'ai démarré depuis un `git worktree` de ce commit, ce qui donne 3 services healthy, puis smoke `PASS` ([step5-known-good-startup.txt](evidence/step5-known-good-startup.txt), [known-good-smoke.txt](evidence/known-good-smoke.txt)).
- Je suis ensuite revenue à la définition actuelle : 3 services healthy, smoke `PASS` ([step5-return-startup.txt](evidence/step5-return-startup.txt), [returned-hardened-smoke.txt](evidence/returned-hardened-smoke.txt)).
- À 10:46:13 UTC ([step5-final.txt](evidence/step5-final.txt)), les témoins du TD3 (lignes 1 et 2) sont toujours présents, et les volumes n'ont pas été touchés.

Ce rejeu teste la **définition**, pas un retour en arrière de l'image : c'est le TD6 qui fait le rollback par digest.

## Résultat et limites

**PASS** : l'image analysée correspond exactement à celle qui tourne, le SBOM et le scan ont des empreintes vérifiées, les failles HIGH sont triées, les contrôles sont actifs, l'écriture est refusée pour la bonne raison, le service reste fonctionnel et la définition connue bonne est rejouable.

Limites :

- `scripts/regression.sh` n'a pas été utilisé : il compare avec les preuves et le SHA de Gaëtan (voir TD4). Il a été remplacé par le smoke test avec mon SHA et par la vérification de mes témoins du TD3.
- Le démon Docker (Docker Desktop, mode rootful) garde une autorité de type root sur la machine : c'est un risque résiduel.
- Les 5 failles HIGH corrigeables sont toujours présentes dans l'image qui tourne, jusqu'à ce qu'elle soit reconstruite.
- PostgreSQL n'est pas en lecture seule (exception documentée).