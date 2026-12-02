# TD06 — Déploiement d’un digest immuable et retour arrière

Les étapes 4 et 5 ont réussi le 2 décembre 2026. Le candidat D a été déployé puis remplacé par la version précédente P. Les journaux d’exécution indiquent Docker Engine 29.9.2 et Docker Compose v5.6.1 dans les contrôles locaux conservés hors Git (`final-local-checks.txt`).

## Identité et provenance

| Release | Référence immuable | Révision source et OCI |
| --- | --- | --- |
| D | `ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:77b06ba2b711285cf994065be4995580263e4d13ff275fd950e021758e4c76db` | `c4fcdddbb972c5350724fd280a6adb23db32fae3` |
| P | `ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e` | `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955` |

Le [run GitHub Actions 46461849733](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/46461849733) a conclu avec succès pour la révision de D. Les cinq sommes SHA-256 déclarées par l’artefact `release` ont été revérifiées. Le fichier `release.env` de cet artefact associe D au SHA source. Le journal de déploiement confirme le même digest au téléchargement et la même révision OCI dans le conteneur. [Précontrôle CI](step4-final-preflight.txt) · [Sommes](ci-run-46461849733/artifact-checksums.sha256) · [Identité CI](ci-run-46461849733/release.env) · [Déploiement](deploy.txt)

**Accès GHCR — RÉSOLU.** Le précontrôle avec une configuration Docker temporaire vide avait obtenu `unauthorized`. Selon le compte rendu d’exécution, la connexion privée temporaire a ensuite réussi et D a été inspecté par digest. Le précontrôle antérieur documente l’inspection du manifeste et les journaux de déploiement et de rollback montrent les accès réussis à D et P. Aucune trace de connexion contenant des identifiants n’est nécessaire au dossier. [Refus initial](step4-final-preflight.txt) · [Inspection](step4-self-review-preflight.txt) · [Téléchargement de D](deploy.txt) · [Téléchargement de P](rollback.txt)

## Analyse de sécurité et décision

Trivy 0.73.0 a produit un SBOM CycloneDX de 101 composants. Le rapport filtré pour D retient huit occurrences HIGH avec un correctif disponible, réparties entre cinq CVE. Les versions affectées héritées de la base Python épinglée restent présentes dans D. La provenance du scan non filtré dénombre également 53 occurrences HIGH sans correctif indiqué et zéro CRITICAL. Le téléchargement de la base Trivy est attesté au moment du scan. Le rapport non filtré est un artefact CI séparé. Le dossier local `release` contient son empreinte et les compteurs dans la provenance. [SBOM](ci-run-46461849733/sbom.cdx.json) · [Rapport filtré](ci-run-46461849733/vulnerabilities.json) · [Provenance](ci-run-46461849733/scanner-provenance.json)

Le 2 décembre 2026 à **16:44:13 UTC**, `gaetanflandin`, relecteur et déployeur, a accepté le risque résiduel pour ce seul laboratoire local. L’exception à la séparation des rôles s’appuie sur l’autorisation orale du professeur **rapportée par l’étudiant et non vérifiée indépendamment**. Le validateur a signalé cette exception et a renvoyé 0. Le succès CI vérifie la chaîne de livraison. L’acceptation humaine est consignée séparément et ne couvre aucun usage en production. [Politique CI](ci-run-46461849733/release-policy.json) · [Décision](APPROVAL.md) · [Validation](approval-verification.txt)

## Étape 4 — Déploiement et persistance sous D

P a été initialisé comme version active connue. Le déploiement a ensuite téléchargé D par digest et recréé l’API. Le contrat d’exécution a confirmé la révision de D, la santé des trois services, les contrôles de durcissement et la publication du seul proxy sur `127.0.0.1:8080`. Le smoke test et la régression sous D sont passés. La régression a créé l’item PostgreSQL **3**, `td06-regression-0b9ce6de5514411dbd2b1ab31787e21a`, horodaté **16:56:07 UTC**. L’API a renvoyé le même item avant et après sa recréation, avec D toujours actif. Les marqueurs TD03 1 et 2 sont restés identiques. [Initialisation](initialize-previous.txt) · [Déploiement](deploy.txt) · [Smoke D](after-smoke.txt) · [Régression D](after-regression.txt)

## Étape 5 — Échec contrôlé et retour à P

La même régression a été exécutée alors que D était actif, en attendant volontairement le SHA de P. L’assertion HTTP sur `/version` a comparé le SHA attendu `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955` au SHA observé `c4fcdddbb972c5350724fd280a6adb23db32fae3` et a renvoyé **1**. Le test s’est arrêté avant les écritures. D était toujours actif au début du rollback. [Écart HTTP initial](smoke-sha-mismatch.txt) · [Régression volontaire](regression-before-rollback.txt) · [Rollback](rollback.txt)

`bash scripts/rollback.sh "$P"` a récupéré P par digest et recréé l’API. Docker et le contrôle de version ont confirmé P et sa révision historique. Le smoke test et la même régression ont ensuite passé sous P. Les identifiants du proxy et de PostgreSQL correspondent entre les contrôles de déploiement, de régression et de rollback. Les marqueurs 1 et 2 ont été revérifiés. L’item 3 a été lu après le rollback avec le même nom et le même horodatage. L’exercice a conservé la base et ses volumes, sans restauration de sauvegarde. [Rollback](rollback.txt) · [Smoke P](after-rollback-smoke.txt) · [Régression P](regression-after-rollback.txt) · [Item 3](item3-after-rollback.json) · [Digest final](rolled-back-release.txt)

**État final enregistré.** P est actif. Les services `api`, `proxy` et `db` sont sains. Les racines de l’API et du proxy restent en lecture seule, sans capacités Linux effectives et avec `NoNewPrivs=1`. PostgreSQL garde `td03-pgdata` en écriture et le secret reste monté en lecture seule. Seul le proxy publie sur l’hôte. [Contrat final](rollback.txt)

Le compte rendu opérateur indique une sortie 0 pour le déploiement, les smoke tests, les régressions nominales et le rollback. Leurs journaux attestent les contrôles réussis, avec le code explicite réservé à la régression volontaire. Le journal autonome `active-release.txt` n’a pas été conservé. L’identité de D est vérifiable dans `deploy.txt` et `after-regression.txt`. Ce test démontre le retour à P avec les données existantes. Il ne valide ni une restauration de PostgreSQL ni la correction des vulnérabilités de D.
