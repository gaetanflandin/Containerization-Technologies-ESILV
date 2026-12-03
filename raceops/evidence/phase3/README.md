# RaceOps — Durcissement Docker

Vérification locale du 3 décembre 2026 sur la branche `feature/raceops`.

## Audit et changements

| Contrôle | Phase 2 | Phase 3 |
| --- | --- | --- |
| Images et réseau | Digests du cours, proxy sur `127.0.0.1:8081`, réseau PostgreSQL interne | Configuration conservée |
| Identité | Gunicorn et NGINX non-root via leurs images | Identités Compose explicites, PostgreSQL vérifié sous `70:70` après son entrypoint |
| Privilèges | Profils Docker par défaut | `no-new-privileges` et suppression des capacités par défaut. PostgreSQL récupère cinq capacités pour l’initialisation et le changement d’identité |
| Écritures | Racines inscriptibles, volume PostgreSQL dédié | Racines en lecture seule, tmpfs bornés, volume PostgreSQL en lecture-écriture |
| Ressources | Limites Docker par défaut | Mémoire, CPU et nombre de processus limités par service |
| Secret | Répertoire privé, fichier `0444` monté en lecture seule | Répertoire `0700`, fichier `0440`, groupe supplémentaire pour l’API, lecture par l’entrypoint PostgreSQL |

Les contrôles ont repris les principes de `compose.yaml` et de
`scripts/verify_runtime_contract.sh` du cours. Le premier lancement de NGINX
avec une racine en lecture seule a échoué à la création de
`/var/cache/nginx/client_temp`. Le proxy a démarré après l’ajout d’un tmpfs
borné à cet emplacement.

## Vérification Docker et API

- [Démarrage et états](compose-up.txt) et [inspection Docker et CRUD](runtime-and-crud.txt).
- [Démarrage de PostgreSQL à vide](postgres-fresh-init.txt) avec les mêmes restrictions, un stockage temporaire en mémoire et un conteneur sans réseau.
- Lecture de l’équipement existant avant l’application des changements et après recréation de l’API. [Avant](existing-equipment-before.json), [après](existing-equipment-after.json).
- Identifiants et états de `docker-delivery` relevés en lecture seule. [Avant](docker-delivery-before.txt), [après](docker-delivery-after.txt).
- [12 tests unitaires](unit-tests.txt).

## Analyse de l’image API

Trivy 0.73.0, l’image épinglée du cours, a analysé une archive
`docker image save` de l’image utilisée par le conteneur API. Le scanner
a téléchargé sa base depuis le miroir public et a terminé avec le code 0
pour les deux commandes. L’export CycloneDX 1.7 recense 101 composants.

```text
trivy image --input /scan/api.tar --scanners vuln --format json
trivy image --input /scan/api.tar --format cyclonedx
```

| Gravité | Version corrigée indiquée | Aucune version corrigée indiquée |
| --- | ---: | ---: |
| Critique | 0 | 0 |
| Élevée | 8 | 53 |
| Moyenne | 62 | 80 |
| Faible | 12 | 87 |
| Inconnue | 3 | 9 |
| Total | 85 | 229 |

Les 314 lignes correspondent à des couples paquet–avis. Debian 13.7 en
représente 307, dont 78 avec une version corrigée indiquée. Les 7 lignes
Python concernent Flask 3.1.2 (1, version corrigée 3.1.3) et pip 25.0.1
(6, avec différentes versions corrigées). Les versions installées, les
identifiants, les états et les composants Debian concernés figurent dans
les deux inventaires.

- [Image inspectée](api-image-id.txt), [version Trivy](trivy-version.txt) et [codes de sortie](trivy-exit-status.txt).
- [Rapport JSON complet](vulnerabilities.json), [correction indiquée](fix-available.tsv), [aucune correction indiquée](no-fix-listed.tsv) et [journal du scan](vulnerabilities.stderr.txt).
- [SBOM CycloneDX](sbom.cdx.json) et [journal de l’export](sbom.stderr.txt).

Le scan concerne les paquets détectés dans l’image API et dépend de la
base Trivy au moment de l’exécution. Une cellule sans version corrigée
signifie que le scanner n’en a pas indiqué pour cette ligne. Les images
NGINX et PostgreSQL, l’hôte et l’exploitabilité dans ce déploiement sont hors
du périmètre du scan. Aucun changement de version n’a été appliqué à la
suite de l’inventaire.

## Périmètre du durcissement

Le mot de passe est un secret local sur l’hôte et le contrôle suppose que le
répertoire privé et le groupe du fichier sont administrés sur cet hôte.
PostgreSQL conserve un démarrage privilégié le temps de préparer ses
répertoires et son rôle de connexion est celui initialisé par l’image
officielle. L’API locale est accessible en HTTP sur la boucle locale.
