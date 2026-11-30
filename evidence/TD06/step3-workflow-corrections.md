# TD06 — Corrections CI des étapes 2 et 3

## Validation technique et décision humaine

Les consignes communiquées imposent une CI réussie avant une décision indépendante sur le digest exact. Le job `release-candidate` vérifie désormais le SHA du checkout, la référence immuable et le run de provenance. Il télécharge par ID l’artefact du job de scan du même run. Il compare la provenance et les empreintes à la sortie du job de scan, relit les JSON et vérifie la version de Trivy ainsi que la preuve de téléchargement de sa base. Il n’envoie l’artefact `release` qu’après validation et contrôle SHA-256. Toute preuve manquante ou incohérente fait échouer le job.

La sortie technique enregistre `evidence_validation=PASS`, `risk_acceptance=UNDECIDED`, `approval_status=NOT_APPROVED` et `deployment_authorized=false`. La recherche publique n’a pas fourni de seuil supplémentaire d’acceptation des vulnérabilités. Rien n’est décidé à partir des seuls nombres d’alertes. L’approbation reste bloquée jusqu’à un run réussi pour la version corrigée, une décision documentée sur les résultats et l’intervention d’un reviewer autorisé distinct du déployeur. Aucun `APPROVAL.md` n’a été créé. [Workflow](../../.github/workflows/container-delivery.yml) · [Validation et emballage](../../scripts/ci-release-evidence.py)

## Paquet et traceabilité

`release` contient `release.env` avec les champs `image` et `git_sha`, `artifact-checksums.sha256`, `sbom.cdx.json`, le rapport filtré `vulnerabilities.json`, `scanner-provenance.json` et `release-policy.json`. La sélection conserve les lignes HIGH ou CRITICAL ayant une version corrigée signalée et préserve intégralement leurs champs. Le scan Trivy reste non filtré à la source. L’artefact distinct `candidate-inspection` garde `vulnerabilities-unfiltered.json`, les journaux et leurs empreintes. Un résultat filtré vide signifierait qu’aucune entrée ne satisfait le filtre. Le rapport complet reste nécessaire pour évaluer les autres risques.

Le build unique, son lien au SHA complet, la confirmation du digest dans GHCR et la garde de publication sur `coursework` restent en place. Les PR restent en lecture seule. Seul le job de publication détient `packages: write`. Le téléchargement de preuves du même run utilise la version officielle signée de `actions/download-artifact` épinglée au SHA complet `9000827ccba6bdab643e8b6fd33ac0654aef8333`, avec erreur en cas d’empreinte de transfert discordante. Les deux artefacts sont conservés 14 jours. [Action officielle](https://github.com/actions/download-artifact/releases/tag/v8.0.2)

## Vérifications locales

- Le venv d’un conteneur jetable basé sur l’image Python du cours a installé les dépendances avec leurs empreintes. Compilation, **9 tests pytest** et validateur verrouillé ont renvoyé `0`. [Python](step3-corrections-python.txt)
- Validation Compose, syntaxe Bash des scripts et des commandes du workflow et `git diff --check` ont réussi. Huit variants temporaires ont été rejetés avec le code `1`, dont un téléchargement non épinglé, un ID d’artefact incorrect, une vérification d’empreintes retirée et une publication depuis une PR. [Contrôles](step3-corrections-local.txt) · [Tests négatifs](step3-corrections-policy-negative.txt)
- Sur une **copie temporaire** des fichiers historiques, l’assemblage des cinq fichiers et la vérification de leurs empreintes ont réussi. Un run discordant, un tag mutable et un SBOM modifié ont chacun été refusés. Le rapport complet historique a **312 occurrences**. Le filtre a préservé les **8 lignes HIGH corrigibles**, soit **5 CVE distinctes**, et aucune CRITICAL. Chaque ligne correspond exactement à l’original. Le paquet d’essai ne provient pas de GitHub et a été supprimé après le test. [Essai de l’artefact](step3-corrections-artifact-test.txt)

## État historique et suite

`candidate.txt` et les fichiers CI originaux sont conservés. Le digest `sha256:34f306e9edfab6be9eac498c81f7592a3cc7e9b4221c45bd423363afe19e7dbd` reste lié au SHA `ce6f5a163d4e59a9084367f56030f95f95b188ce` et au run **46452925107**, dont la conclusion enregistrée est `failure`. Un futur commit de correction aura son propre SHA. Un nouveau build incorporera cette révision dans l’image et devra donner lieu à un nouveau digest observé, un nouveau scan et une nouvelle décision. Le digest historique n’est pas réattribué. **P** reste active et les trois services sont sains. Aucun commit, push, run, déploiement ni rollback n’a été exécuté pour cette correction. [État final](step3-corrections-state.txt)
