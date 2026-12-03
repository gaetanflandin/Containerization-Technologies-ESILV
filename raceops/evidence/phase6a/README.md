# Phase 6A — Vérification locale du contrat de version

Test du 3 décembre 2026 avec Docker 29.9.2, Compose 5.6.1
et Python 3.12.3 pour les tests unitaires.

- [Vérifications locales](local-checks.txt) : 14 tests réussis, contrôle de
  la syntaxe Python et Bash, actionlint, validation Compose et
  `git diff --check`.
- [Build local sans cache et smoke test](docker-smoke.txt) : la version
  HTTP et les labels OCI coïncident, Gunicorn PID 1 tourne sous
  UID/GID 10001, santé/readiness/CRUD réussissent et la fiche PostgreSQL
  subsiste après recréation de l’API. PostgreSQL et NGINX conservent leurs
  conteneurs dans le projet de test et celui-ci est retiré après le test.
- [Avant](docker-before.txt), [après](docker-after.txt) et
  [comparaison](isolation-check.txt) : les stacks actives et l’inventaire
  des volumes sont identiques.

Le build Linux amd64 utilise l’arbre de travail modifié basé sur
`a47e1dc46754086363960a97ed1abf786d2b3424`. La réponse `/version` et le
label de version OCI indiquent tous deux `0.1.0+dirty`. Le SHA est la
révision de base, et ni l’image locale ni son ID ne constituent une
nouvelle release GHCR. La [preuve GHCR Phase 5C](../phase5c/registry-verification.txt)
reste rattachée à l’ancien artefact.
