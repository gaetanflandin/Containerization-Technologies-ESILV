# TD05 — Triage des vulnérabilités (Kristen GRU)

- Image : `ghcr.io/kristengru04/containerization-technologies-esilv/delivery-api@sha256:32c723dbb505ca4fcd576733521430c7e25944a7083a1dfd2113cb30355a3f20`
- Scanner : Trivy 0.73.0, image épinglée par digest (`versions.env`). Base de failles téléchargée de 10:42:16 à 10:43:03 UTC le 3 décembre 2026, depuis `mirror.gcr.io/aquasec/trivy-db:2` (`scanner-db-status.txt`).
- Résultats sans filtre (`vulnerabilities.json`) : **0 CRITICAL, 61 HIGH, 143 MEDIUM, 99 LOW, 12 UNKNOWN**. Les 61 occurrences HIGH correspondent à **18 identifiants distincts**, dont **5 ont une version corrigée**. Tous les paquets HIGH listés sont des paquets **Debian de l'image Python de base**, pas des dépendances Python de l'API.

Responsable proposé : Kristen GRU, en lien avec le mainteneur de l'équipe. **Date de revue : 10 décembre 2026.**

## HIGH avec correctif disponible

| CVE | Paquet(s) | Installé → corrigé | Atteint par la charge de travail ? | Décision |
| --- | --- | --- | --- | --- |
| CVE-2026-84782 | `openssl`, `libssl3t64`, `openssl-provider-legacy` | 3.5.7-1~deb13u2 → deb13u3 | **Possible** : le module `ssl` de Python repose sur cette bibliothèque. L'API ne termine pas de TLS elle-même (c'est le proxy qui reçoit le HTTP), et la connexion à PostgreSQL passe par le réseau privé. Le chemin exact n'est pas établi | **Reconstruire** sur une image Python de base corrigée et épinglée, rescanner le nouveau digest, rejouer smoke et régression, puis faire approuver avant promotion |
| CVE-2026-85091 | `zlib1g` | 1.3.1-1+b1 → 1.3.1-1+deb13u1 | **Non établi** : zlib est chargée par Python, mais je n'ai pas vérifié si l'API compresse ou décompresse des données venant d'un utilisateur | **Reconstruire** (même nouvelle base) |
| CVE-2026-124851 | `libzstd1` | 1.5.7+dfsg-1 → +deb13u1 | Non établi | Reconstruire (même nouvelle base) |
| CVE-2026-103111 | `libpcre2-8-0` | 10.46-1~deb13u2 → deb13u3 | Non établi | Reconstruire (même nouvelle base) |
| CVE-2026-109518 | `apt`, `libapt-pkg7.0` | 3.0.3 → 3.0.4 | **Peu probable** : `apt` ne sert jamais à l'exécution. Le conteneur est en lecture seule, non-root, sans capacités, et ne peut donc pas installer de paquets | Reconstruire avec la nouvelle base. À plus long terme, envisager une image d'exécution sans `apt` |

**Décision commune :** une seule action corrige les 5. Il faut reconstruire l'image avec une image Python de base plus récente, épinglée par digest, ce qui donne **un nouveau digest**. Ce nouveau digest doit être scanné à nouveau, testé (smoke et persistance), puis approuvé. On ne modifie jamais l'image en place.

## HIGH sans correctif (13 identifiants)

Décision : **acceptation limitée dans le temps**, jusqu'au 10 décembre 2026. Les raisons : aucune version corrigée n'existe à la date du scan, et les contrôles d'exécution réduisent l'impact (non-root, `read_only`, `cap_drop: ALL`, `no-new-privileges`, réseau `data` interne, aucun port publié sauf le proxy en loopback). À la date de revue, il faut relancer le scan et vérifier si des correctifs sont sortis.

## Risque résiduel

- Tant que l'image n'est pas reconstruite, les 5 failles corrigeables restent présentes dans le digest `32c723db…`, qui tourne actuellement.
- Je n'ai pas analysé en détail si chaque bibliothèque vulnérable est réellement atteinte par une requête. La colonne « atteint » reste donc une estimation prudente.
- Cette acceptation ne vaut que pour ce laboratoire local, **pas pour la production**.