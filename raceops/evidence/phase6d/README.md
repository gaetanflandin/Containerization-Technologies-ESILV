# Phase 6D — Retour manuel entre deux digests GHCR

Exécution du 3 décembre 2026 à 11:15–11:16 UTC sur Docker client/serveur
29.9.2 et Compose 5.6.1. Projet jetable
`raceops-digest-rollback-5d936979d74a09c4`.
Les journaux contiennent les commandes, signatures d’identité et réponses
HTTP. Le [README RaceOps](../../README.md#phase-6d--retour-manuel-indépendant-par-digest-ghcr)
décrit les commandes séparées de rejeu.

| Release | Référence GHCR | Révision OCI |
| --- | --- | --- |
| P | `ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2` | `a47e1dc46754086363960a97ed1abf786d2b3424` |
| D | `ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:dcef538ed96e477d5dad7c15fce5f859347b3d298398370666d27b80911b5992` | `f4e5e040f1d7c2a6236b26c33bc606402ca7578e` |

| Étape | Observation | Code |
| --- | --- | --- |
| [Initialiser P](init.txt) | Digest et révision vérifiés. Les trois services sont sains. Santé et disponibilité HTTP 200, création HTTP 201 puis lecture HTTP 200 de la fiche 1. | 0 |
| [Activer D](deploy.txt) | Digest et révision vérifiés. Le conteneur API exécute D. Santé et disponibilité HTTP 200, `/version` HTTP 200 avec version 0.1.0 et le SHA de D. | 0 |
| [Exécuter le retour manuel vers P](rollback.txt) | P revérifiée par son digest original. L’API exécute P et répond de nouveau par son contrat historique. `/version` n’est pas demandée pour P ; la révision est vérifiée dans les labels OCI. | 0 |
| [Nettoyer la répétition](cleanup.txt) | Conteneurs et réseaux temporaires retirés. | 0 |

La fiche 1 a conservé exactement le même JSON avant et après chaque
transition, y compris `created_at=2026-12-03T11:15:42.553724+00:00`.
Seule l’API a été recréée. PostgreSQL et NGINX ont gardé leurs IDs et
leurs dates de démarrage. Le stockage de cette répétition était en tmpfs.
Les inventaires Docker [avant](docker-before.txt) et [après](docker-after.txt)
sont identiques, y compris le volume de test retenu de la phase 6B.
Voir la [comparaison](isolation-check.txt) et les
[contrôles statiques](local-checks.txt).

La démonstration suppose un schéma identique dans P et D et un accès
local autorisé à GHCR. Elle couvre un retour manuel vers une release
saine après activation d’une autre release saine. Le retour automatique
après détection d’une image locale défectueuse reste démontré en
[phase 5B](../phase5b/README.md). Les données n’ont pas été restaurées
depuis une sauvegarde et le tmpfs ne survit pas à la suppression du
conteneur PostgreSQL.
