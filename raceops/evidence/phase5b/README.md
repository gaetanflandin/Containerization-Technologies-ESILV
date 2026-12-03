# Phase 5B — Déploiement et retour arrière

Démonstration du 3 décembre 2026 avec `bash raceops/scripts/release-demo.sh`.
Projet `raceops-release-a4601749402b4275`, client et serveur Docker 29.9.2,
Docker Compose 5.6.1. PostgreSQL utilisait un tmpfs et NGINX publiait
`127.0.0.1:50997`.

| Image | Identifiant Docker local |
| --- | --- |
| A, saine | `sha256:cf6cf0be40658f0d7331d127022557b63b4d19b01dc69807702bd5d2fc92e634` |
| B, fixture défectueuse | `sha256:ea93c92130c3057ead38e09638e7f64a066d8c84f71d0d6ce09614f3994b4c8e` |
| C, saine | `sha256:2335170a300297d8b2c400bfb8eed24d1e0fb43d7962701c14a71ce8c52d3d60` |

| Scénario | Observation et code |
| --- | --- |
| A → B → A | B répond HTTP 200 sur `/healthz` et HTTP 503 sur `/readyz`. Docker relève trois sondes en échec et classe B `unhealthy`. L’activation de B sort avec `1`. Le retour à A sort avec `0` et le script avec `20`. |
| A → C | L’image C est active, les trois services sont sains et les deux sondes HTTP répondent 200. Code `0`. |
| C → B → C, proxy isolé arrêté en cours d’opération | L’API C redémarre avec des sondes locales à 200. La disponibilité via NGINX ne peut pas être vérifiée. Le script sort avec `21` et le journal reproduit le marqueur d’opération avant nettoyage. |
| Appel concurrent puis nouvel appel après le retour non vérifié | Les deux appels sont refusés avec le code `75`, respectivement par le verrou et par le marqueur d’opération. |

Après le retour vérifié à A, le conteneur API était différent et exécutait
exactement le même ID d’image A. PostgreSQL et NGINX avaient les mêmes
identifiants de conteneur. La réponse de la fiche `1` était identique
champ par champ, avec `created_at=2026-12-03T10:00:46.153041+00:00`.
Le journal complet contient les horodatages UTC, les IDs et les codes relevés.

- [Journal complet](release-demo.txt)
- [Contrôles locaux](local-checks.txt) et [12 tests Python](unit-tests.txt)
- [État Docker avant](docker-before.txt), [après](docker-after.txt) et [comparaison](isolation-check.txt)

Le script de démonstration a terminé avec le code `0` après vérification
des résultats attendus. Les conteneurs et réseaux temporaires ont été
retirés. Les deux stacks existantes et l’inventaire des volumes concordent
avant et après. Les images de test sont locales. Aucun digest de manifeste
GHCR n’a été utilisé dans cette exécution.
