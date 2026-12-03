# RaceOps — dossier de livraison Docker, assemblage audité

Gaëtan Flandin et Kristen GRU · ESILV Containerization Technologies 2026–2027
Audit du 3 décembre 2026 · Branche `feature/raceops` · Source release historique `a47e1dc46754086363960a97ed1abf786d2b3424`

**État du rendu : BLOCKED.** Le brief et le barème officiels sont accessibles
localement. La spécification finale à laquelle le brief renvoie, le valideur
institutionnel et les modèles officiels ne figurent pas dans les ressources
examinées. Le présent dossier sert à préparer la revue technique.

## Documents du cours retrouvés

Dans `/mnt/c/Users/fland/Desktop/Annee_4/Containerization Technologies/Docker_DevOps_Foundations_ESILV_2026-2027_DVL_final/` :

| Document | Apport |
| --- | --- |
| `reading/3_project/PROJECT_BRIEF.html` | Contrat d’exécution, démonstrations obligatoires, approbation écrite pour une application alternative, règles de preuve et porte statique indépendante. Le dépôt attendu est un répertoire `final-docker-delivery-pack/` conforme à `FINAL_DOCKER_DELIVERY_PACK.md`. |
| `reading/3_project/PROJECT_RUBRIC.html` | Barème équipe sur 100, image multi-stage non-root, scan associé au digest exact, exposition et moindre privilège, reprise, traçabilité, contributions et déclaration d’IA. |
| `lab_portal/TD06.html` | Déploiement/repli par digest, contrôles de version, reprise de l’état connu, SBOM de l’image effectivement vérifiée et transfert d’architecture vers Kubernetes. |
| `project_portal/index.html` | Vue intégrée du système et des preuves attendues. |

Le dépôt, son historique local, les ressources du cours décompressées, les
index des archives ZIP disponibles et les répertoires accessibles de cours
et de téléchargements Windows/WSL ont été recherchés. Les ressources LMS
ou messages non synchronisés localement n’ont pas été consultés.
Les schémas du manifeste et des fiches de test restent inconnus. Le
script de contrôle de secrets du dépôt ne remplace pas le valideur
institutionnel extérieur au dépôt.

## Structure du dossier

```text
final-docker-delivery-pack/
├── README.md
├── architecture.md
├── claims-index.md
├── contributions-et-ia.md
├── evidence-inventory.md
├── runbook.md
├── security.md
├── evidence/
│   ├── SHA256SUMS
│   └── release-d/
│       ├── registry-metadata.txt
│       ├── source-sha.txt
│       └── unit-tests.txt
└── security/
    ├── sbom.cdx.json
    ├── summary.md
    ├── trivy-version.txt
    └── vulnerabilities.json
```

[Architecture et transfert Kubernetes](architecture.md), [procédures et tests](runbook.md),
[risques et vulnérabilités](security.md), [contributions et IA](contributions-et-ia.md),
[index des affirmations](claims-index.md) et [inventaire des preuves](evidence-inventory.md).

**Dépendance de packaging.** Ce dossier se lit dans le dépôt complet.
Les liens vers `../raceops/` et `../.github/workflows/raceops-ci.yml`
désignent les définitions et preuves versionnées à remettre avec lui.
Une archive du seul dossier perdrait ces cibles. Les rapports du digest D
qui expirent sont conservés ici une fois. Les journaux historiques et le
code restent à leur emplacement d’origine. Adapter l’assemblage au
schéma institutionnel lorsqu’il sera fourni. Exclure les sauvegardes,
identifiants d’accès, secrets et états Docker locaux.

## Corrections locales Phase 6A

Le build multi-stage et `/version` ont passé les tests locaux. Le journal
5C décrit toujours l’image GHCR historique. Le nouveau test utilise une
image `0.1.0+dirty` construite sur l’arbre local modifié. Un nouveau
commit, une validation CI, un scan et une publication seront nécessaires
pour inscrire ces corrections dans une release. Voir les
[preuves de la phase 6A](../raceops/evidence/phase6a/README.md).

## Démonstrations locales Phase 6B

La [preuve Phase 6B](../raceops/evidence/phase6b/README.md) couvre la
panne réelle de PostgreSQL, l’arrêt de Gunicorn par SIGTERM et les
contrôles négatifs de sécurité. Le modèle Compose en boucle locale sur
8080 a été validé. Le test réel a utilisé un port dynamique, car TD06
occupe 8080 sur cet hôte. Ces preuves portent toujours sur l’image
locale Phase 6A, sans publication.

## Publication et retour manuel Phase 6D

Le run `47091991935` a publié la release D sur le SHA
`f4e5e040f1d7c2a6236b26c33bc606402ca7578e`.
La [vérification indépendante Phase 6C](../raceops/evidence/phase6c/registry-verification.txt)
prouve son identité GHCR et son comportement. Le
[retour manuel Phase 6D](../raceops/evidence/phase6d/README.md)
prouve P → D → P avec des digests immuables sur des commandes distinctes,
la même fiche PostgreSQL et les mêmes conteneurs PostgreSQL et NGINX.
La phase 5B reste le test distinct d’une image volontairement défectueuse.

## Convention 8080 vérifiée en CI

Le [run 47096320746](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/47096320746) a validé
`127.0.0.1:8080` avec l’image CI du SHA
`909871970f4b43a0f3afe7b9fc1a46416419966e`. Cette image n’a pas
été publiée et D conserve son identité GHCR documentée ci-dessus.
L’[audit](claims-index.md) compte 15 PASS, 0 FAIL, 3 BLOCKED et
0 NOT VERIFIED. Les trois blocages restent institutionnels ou documentaires.

## Avant remise

1. Obtenir par le canal du cours `FINAL_DOCKER_DELIVERY_PACK.md`, la version
   institutionnelle du valideur, les modèles ou schémas des fiches et du
   manifeste, le délai de dépôt et l’approbation écrite de RaceOps comme
   application alternative.
2. Vérifier l’accès de l’enseignant au dépôt, à GHCR et aux rapports.
   Les pièces essentielles de D et les journaux 6C, 6D et 6F sont
   référencés. Le SHA source et le digest de D restent ceux de son build.
3. Conserver les preuves du retour indépendant par digest et du port
   8080. Rejouer ces contrôles sur l’hôte institutionnel si les fiches
   l’exigent.
4. Faire valider les contributions et la déclaration d’usage de l’IA
   par les deux étudiants et par le format demandé. Le runbook, le
   registre de risques et le transfert Kubernetes documentaire sont
   préparés dans ce dossier.
5. Compléter le manifeste et les fiches du modèle officiel et synchroniser
   leurs identifiants avec l’index. Vérifier les chemins et sommes, puis
   exécuter le valideur institutionnel sur la livraison assemblée avant
   le rejeu sur hôte de cours sans identifiants et la remise.

L’audit a consulté GitHub et GHCR en lecture seule et téléchargé les petits
artefacts GitHub dans un emplacement temporaire pour les examiner. Aucun
nouveau test d’exécution Docker, déploiement ou changement de service
Docker n’a été réalisé pendant la préparation de ce dossier.
