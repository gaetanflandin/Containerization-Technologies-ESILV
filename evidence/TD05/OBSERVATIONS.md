# TD05 — Durcissement, triage et rejeu d’une définition

## Artefact et résultats du scan

Contrôle final le **29 novembre 2026 à 19:28:25 UTC** avec Docker Engine **29.9.2**. Le conteneur API actif et l’image scannée sont identifiés par la même référence issue de `release.env`. [Contrôle final](step5-final.txt) · [Digest scanné](scanned-digest.txt) · [Image active](step5-return-runtime.txt)

```text
ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e
```

Trivy **0.73.0** a téléchargé la base de vulnérabilités le **29 novembre 2026 à 19:12:36 UTC** pour ce scan. L’heure de publication de la base en amont n’est pas disponible dans les diagnostics. Le SBOM CycloneDX contient **101 composants**. Le scan sans filtre contient **312 occurrences** : 0 CRITICAL, 61 HIGH, 142 MEDIUM, 91 LOW et 18 UNKNOWN. Les empreintes suivantes ont été revérifiées. [Provenance](scanner-provenance.txt) · [Empreintes](scanner-artifacts.sha256) · [SBOM](sbom.cdx.json) · [Rapport](vulnerabilities.json)

| Fichier | SHA-256 |
| --- | --- |
| `sbom.cdx.json` | `0cac19c046d364f813c0cd69cee063572a0b44054f5e93e4299a27dced2533b9` |
| `vulnerabilities.json` | `982a8e2066d5bde03ce26113e087ab697afad46bc23bc739489ea5210b1f242c` |

Les **61 occurrences HIGH**, représentant 18 identifiants distincts, ont été triées. Par exemple, Trivy signale une version corrigée de `zlib1g` pour `CVE-2026-85091`. La décision proposée est de reconstruire à partir d’une base corrigée épinglée, puis de scanner le nouveau digest et de rejouer les tests avant promotion. Le chemin d’écriture gzip concerné reste non établi dans ce projet. Responsable proposé, mainteneur du projet de cours (Gaëtan Flandin). Revue au plus tard le **6 décembre 2026**. [Triage](TRIAGE.md) · [Contexte d’exécution](step5-triage-context.txt)

## Contrôles runtime et usages permis

L’API suit l’identité `10001:10001` et NGINX `101:101`. Leurs racines sont en lecture seule, toutes les capacités sont retirées et `NoNewPrivs=1` a été vérifié. Leurs chemins temporaires inscriptibles sont des tmpfs privés et bornés. À l’étape 4, le diagnostic en UID 0 a tenté de créer `/app/td05-denied`. Il a renvoyé `Read-only file system`, code **1**, et le fichier est resté absent. Les trois routes `/healthz`, `/readyz` et `/version` ont ensuite renvoyé HTTP 200. [Contrôles runtime](runtime-controls.txt) · [Refus](root-write-denied.txt) · [HTTP après le refus](step4-http.txt)

Le volume de secret est monté en lecture seule. Le fichier est en mode `0440`, avec UID `70` et GID `10001`. Le test en conteneur isolé a confirmé la lecture avec le groupe autorisé et ne trouvait aucune occurrence littérale du secret dans les preuves contrôlées. Il ne couvre pas les transformations de la valeur ni des fichiers hors de son périmètre. [Métadonnées](step4-secret-check-config.txt) · [Contrôle de fuite](secret-leak-check.txt)

## Rejeu TD04 et retour à TD05

Le worktree Git détaché au SHA `f4c8ff6bf9c001fbe3b1d077edddd0145d837370` a fourni les anciens fichiers Compose, NGINX et SQL. Avant le premier démarrage, les deux montages relatifs ont été résolus dans le worktree et lus depuis un conteneur auxiliaire. Les références des trois images, les volumes externes, les droits de lecture du secret et la publication unique ont été contrôlés. Les trois services ont ensuite redémarré sous TD04. Les routes ont renvoyé HTTP 200 et la régression a retrouvé les témoins TD03. [Précontrôle](step5-preflight.txt) · [Démarrage TD04](step5-known-good-startup.txt) · [Runtime TD04](step5-known-good-runtime.txt) · [HTTP TD04](step5-known-good-http.txt) · [Smoke TD04](known-good-smoke.txt) · [Régression TD04](known-good-regression.txt)

La définition TD05 a ensuite été réappliquée. API et proxy ont retrouvé leurs racines en lecture seule, les capacités retirées, `NoNewPrivs` et les tmpfs attendus. Les trois services sont `healthy`, le digest est identique et seul NGINX publie `127.0.0.1:8080`. Les enregistrements `1` et `2` ont conservé leurs IDs, noms et dates de création. Le worktree a été supprimé après vérification. [Retour TD05](step5-return-startup.txt) · [Runtime rétabli](step5-return-runtime.txt) · [Smoke TD05](returned-hardened-smoke.txt) · [Régression TD05](returned-hardened-regression.txt) · [Nettoyage du worktree](step5-worktree-cleanup.txt)

### Comparaison des définitions

TD05 ajoute aux services API et NGINX une racine en lecture seule, `cap_drop: ALL`, `no-new-privileges:true` et des tmpfs privés. Les écritures temporaires restent possibles dans `/tmp` pour Gunicorn et pour le PID de NGINX, ainsi que dans `/var/cache/nginx` pour les fichiers temporaires du proxy. L’API désactive la création de bytecode Python et NGINX fixe explicitement son UID/GID. PostgreSQL conserve son chemin de socket inscriptible et le volume `td03-pgdata` en écriture pour valider les transactions. [Diff exact](step5-definition-diff.txt) · [Comparaison runtime](step5-known-good-runtime.txt) · [Runtime TD05](step5-return-runtime.txt)

Le rejeu remplace les définitions de conteneur sans changer les digests d’image ni remonter un ancien état des données. Les deux définitions réutilisent le même volume externe PostgreSQL et le même secret monté en lecture seule. L’essai montre qu’on peut reprendre avec l’ancienne définition puis réactiver les protections. La recréation entraîne une interruption possible. L’essai ne démontre ni une restauration de base ni un retour arrière d’image ou de schéma.

## Limite de sécurité

L’accès à un démon Docker rootful peut encore conférer un contrôle étendu sur sa machine hôte. Les protections API et NGINX réduisent les privilèges des processus applicatifs. Elles ne protègent pas contre un opérateur disposant déjà de l’autorité du démon. Les alertes du digest actuel restent à traiter et les appels natifs ou protocoles non observés restent à caractériser. [Modèle de menace](THREAT_MODEL.md) · [Triage](TRIAGE.md)
