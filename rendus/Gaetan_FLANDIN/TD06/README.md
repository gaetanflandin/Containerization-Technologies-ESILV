# TD06 — Gaetan FLANDIN

Étudiant : **Gaetan FLANDIN**

## CI, déploiement et rollback exacts

- [Consignes générales](../../../README.md), [workflow](../../../.github/workflows/container-delivery.yml), [politique CI](../../../scripts/validate-ci-policy.py) et [génération des preuves CI](../../../scripts/ci-release-evidence.py)
- [Déploiement](../../../scripts/deploy.sh), [rollback](../../../scripts/rollback.sh), [runbook partagé](../../../scripts/release-runbook.sh), [validation d’approbation](../../../scripts/verify-release-approval.py), [smoke](../../../scripts/smoke.sh) et [régression](../../../scripts/regression.sh)
- [Tests d’approbation](../../../tests/test_release_approval.py) et [tests de régression](../../../tests/test_regression_release.py)
- [Observations finales](../../../evidence/TD06/OBSERVATIONS.md), [release précédente](../../../evidence/TD06/previous-release.txt), [approbation](../../../evidence/TD06/APPROVAL.md) et [validation de l’exception](../../../evidence/TD06/approval-verification.txt)
- [Run CI 46461849733](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/46461849733), [artefact release](../../../evidence/TD06/ci-run-46461849733/) et [sommes SHA-256](../../../evidence/TD06/ci-run-46461849733/artifact-checksums.sha256)
- [Initialisation de P](../../../evidence/TD06/initialize-previous.txt), [déploiement D](../../../evidence/TD06/deploy.txt), [smoke D](../../../evidence/TD06/after-smoke.txt) et [régression D](../../../evidence/TD06/after-regression.txt)
- [Écart SHA volontaire](../../../evidence/TD06/regression-before-rollback.txt), [rollback](../../../evidence/TD06/rollback.txt), [smoke P](../../../evidence/TD06/after-rollback-smoke.txt), [régression P](../../../evidence/TD06/regression-after-rollback.txt), [item 3 après rollback](../../../evidence/TD06/item3-after-rollback.json) et [digest final](../../../evidence/TD06/rolled-back-release.txt)

Le rapport final identifie les traces historiques et les limites de l’audit. Pour rendre ces liens consultables sur GitHub, le dépôt de rendu doit inclure les scripts nouveaux et les preuves TD06 sélectionnées, que la règle générale `/evidence/` ignore actuellement.
