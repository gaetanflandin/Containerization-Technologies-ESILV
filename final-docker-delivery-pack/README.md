# RaceOps — dossier préliminaire de livraison Docker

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

## Structure actuelle

```text
final-docker-delivery-pack/
├── README.md
├── claims-index.md
└── evidence-inventory.md
```

[Index provisoire des affirmations](claims-index.md) et
[inventaire des preuves](evidence-inventory.md). Les documents du cours
restent à leur emplacement local. Les liens relatifs vers les définitions
et preuves RaceOps fonctionnent depuis ce dépôt. Si l’enseignant exige un
répertoire autonome, intégrer les pièces autorisées selon sa structure et
revalider les chemins. Les sauvegardes, identifiants d’accès, secrets et
états Docker locaux sont exclus.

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

## Avant remise

1. Obtenir par le canal du cours `FINAL_DOCKER_DELIVERY_PACK.md`, la version
   institutionnelle du valideur, les modèles ou schémas des fiches et du
   manifeste, le délai de dépôt et l’approbation écrite de RaceOps comme
   application alternative.
2. Préserver les rapports exacts CI et les métadonnées de release avant
   l’expiration des artefacts. Ajouter le journal local Phase 5C à la
   sélection du rendu, en conservant son empreinte et en traitant les
   espaces de sortie du terminal au niveau Git si nécessaire.
3. Valider un nouveau commit propre, construire, scanner et vérifier
   son digest GHCR. Rejouer les tests utiles sur cet artefact et vérifier
   l’écoute sur 8080 sur un hôte de cours jetable où ce port est libre.
   Enchaîner ensuite le rollback indépendant par digest sur des références
   approuvées, en documentant le retour à l’état sain et l’intégrité des
   données.
4. Finaliser les pièces de communication attendues, dont le runbook, la
   justification des risques, les contributions des deux étudiants,
   la déclaration d’usage de l’IA et le transfert Kubernetes
   d’architecture. Le projet de cours exclut le déploiement Kubernetes.
5. Compléter le manifeste et les fiches du modèle officiel et synchroniser
   leurs identifiants avec l’index. Vérifier les chemins et sommes, puis
   exécuter le valideur institutionnel sur la livraison assemblée avant
   le rejeu sur hôte de cours sans identifiants et la remise.

L’audit a consulté GitHub et GHCR en lecture seule et téléchargé les petits
artefacts GitHub dans un emplacement temporaire pour les examiner. Aucun
nouveau test d’exécution Docker, déploiement ou changement de service
Docker n’a été réalisé pendant la préparation de ce dossier.
