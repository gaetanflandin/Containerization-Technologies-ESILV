# TD06 — Étape 1. Release de référence et procédures

## Release P

P est l’image API dont le bon fonctionnement a été vérifié avant de préparer une autre release. `docker inspect` a confirmé que le service réel `api` utilise exactement la référence de `release.env` et du scan TD05. L’image locale et le conteneur concordent. Les labels OCI indiquent la version `2.0.0` et la révision `07bbc1e7d9ea169bcb9bbb2ccb227d7ccb57f955`. La référence complète et son horodatage UTC sont dans [previous-release.txt](previous-release.txt). Un digest de registre fixe le contenu à télécharger. Un tag peut être déplacé vers une autre image. [Inspection de référence](step1-baseline.txt)

Le smoke test, la régression et le contrat runtime ont réussi. Les trois routes répondent HTTP 200. Les témoins TD03 ont conservé leurs identifiants, noms et dates de création. Seul NGINX publie `127.0.0.1:8080`. [Smoke](before-smoke.txt) · [Régression](before-regression.txt) · [Contrat runtime](before-runtime-contract.txt)

## Déploiement et retour arrière prévus

`scripts/deploy.sh IMAGE` et `scripts/rollback.sh IMAGE` exigent un seul argument GHCR en minuscules, avec `@sha256:` et 64 caractères hexadécimaux. La validation est la première étape. Le tag mutable a été refusé avec le code **64** dans les deux scripts, sans création d’état. Le retour arrière exige que le digest fourni corresponde exactement à la release précédente enregistrée. [Syntaxe](step1-syntax.txt) · [Rejet au déploiement](mutable-rejected.txt) · [Rejet au retour arrière](rollback-mutable-rejected.txt)

Lors d’une exécution valide sur l’hôte de déploiement, un verrou sérialise les opérations. Le fichier ignoré `deploy/state/releases` contient `current` et `previous`, écrits ensemble par remplacement atomique. L’état initial ne peut être créé que lorsque P est présent et vérifié. `deploy/state/pending` enregistre l’opération, le digest courant, le précédent, la cible, la phase et l’heure UTC. Un échec de pull est archivé. En cas d’échec d’activation, le script tente de réutiliser l’image locale précédemment active et contrôle sa remise en service. Il renvoie un échec pour l’opération initiale même si la récupération réussit. Une interruption ou un échec de récupération laisse le marqueur en attente. Une nouvelle exécution s’arrête alors pour permettre une comparaison entre l’état sur disque et le conteneur réel.

Le précontrôle vérifie le modèle Compose, les montages, les labels des volumes et les protections TD05. L’activation prévue fait un `docker pull` de la référence exacte, puis cible uniquement `api` avec `--no-build --no-deps`. Un digest déjà actif et vérifié évite la recréation. Après une activation, le contrat vérifie le digest, les labels OCI, la santé et les protections effectives. La régression vérifie les données en lecture seule. Les volumes externes restent en place. PostgreSQL garde `td03-pgdata` en écriture et le secret reste monté en lecture seule dans l’API et la base. Les tests acceptent explicitement la référence à vérifier, tout en conservant les valeurs de référence des usages précédents.

## Portée de cette étape

La syntaxe, le rejet d’arguments invalides, le précontrôle Compose et les vérifications en lecture seule ont été exécutés. Après ces contrôles, les trois conteneurs ont les mêmes identifiants et heures de démarrage, et les deux volumes les mêmes métadonnées. Aucun script de déploiement ou de rollback n’a été lancé avec un digest valide. Le pull, l’activation et la récupération sur erreur restent à démontrer aux étapes suivantes. L’accès distant à GHCR avait été refusé lors des prérequis et n’a pas été retesté ici. [Comparaison finale](step1-runtime-after.txt)
