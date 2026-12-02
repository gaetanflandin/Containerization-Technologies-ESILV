# TD06 — Approbation pour le laboratoire local

Le 2 décembre 2026, l’étudiant a rapporté que le professeur l’autorise oralement à réaliser lui-même la revue de cette release de laboratoire. Cette exception lève la séparation des rôles pour le digest et le run ci-dessous. L’étudiant a confirmé son acceptation du risque résiduel pour ce digest et pour ce laboratoire local uniquement. Aucun document signé du professeur n’est enregistré.

```text
candidate=ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:77b06ba2b711285cf994065be4995580263e4d13ff275fd950e021758e4c76db
source_sha=c4fcdddbb972c5350724fd280a6adb23db32fae3
run_url=https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/46461849733
previous=ghcr.io/gaetanflandin/containerization-technologies-esilv/delivery-api@sha256:c2c67d067dce4fc17e93a31265f6cb88eef3ebb2332c3f3fa14d17c6df389e9e
reviewer=gaetanflandin
deployer=gaetanflandin
approval_method=instructor-authorized self-review
authorization_source=oral authorization reported by the student on December 2, 2026
separation_of_duties=WAIVED
risk_acceptance=ACCEPTED
decided_at_utc=2026-12-02T16:44:13Z
decision=APPROVED
scan_disposition=Acceptation locale pour ce seul exercice des 8 occurrences HIGH corrigibles non corrigées issues de la base Python épinglée : CVE-2026-109518, CVE-2026-103111, CVE-2026-84782, CVE-2026-124851, CVE-2026-85091. Aucune autorisation de production.
rollback_trigger=Échec du smoke test, écart de digest ou de révision OCI/HTTP, échec de la régression CRUD/persistance ou du contrat de durcissement
reason=Exercice local autorisé par le professeur selon le témoignage de l’étudiant, avec constats documentés, release P vérifiée et retour arrière contrôlé.
```

## Revue technique avant décision

Le rapport filtré contient huit occurrences HIGH corrigibles sur cinq CVE. Les huit paquets ont été retrouvés aux mêmes versions installées dans l’image Python de base épinglée du cours, via `dpkg-query`. Ils restent présents dans D et les correctifs indiqués par le rapport restent à appliquer dans une future image.

| Avis | Paquets concernés |
| --- | --- |
| CVE-2026-109518 | `apt`, `libapt-pkg7.0` |
| CVE-2026-103111 | `libpcre2-8-0` |
| CVE-2026-84782 | `libssl3t64`, `openssl`, `openssl-provider-legacy` |
| CVE-2026-124851 | `libzstd1` |
| CVE-2026-85091 | `zlib1g` |

L’origine dans la base explique la présence des paquets. Elle ne démontre pas l’atteignabilité des voies vulnérables et ne supprime pas le risque. Le contexte local, l’accès via le proxy en boucle locale et les protections du conteneur limitent l’exposition et certains effets d’une compromission. Les bibliothèques restent disponibles dans le runtime. Le retour à P relève de la récupération opérationnelle et ne garantit pas la correction de ces vulnérabilités.

En cas d’échec de validation, consigner le code de sortie et le digest réellement actif. Vérifier si le runbook a déjà rétabli P. S’il reste un marqueur d’opération, réconcilier l’état avant toute nouvelle invocation. Lorsque l’état le permet, utiliser le rollback du runbook vers P, garder les volumes TD03 et rejouer les contrôles d’identité, de santé et de persistance.

La décision relève d’une auto-revue. La séparation entre relecteur et déployeur est levée pour cet exercice selon l’autorisation orale rapportée par l’étudiant.

[Rapport filtré](ci-run-46461849733/vulnerabilities.json) · [Politique CI](ci-run-46461849733/release-policy.json) · [Précontrôle](step4-self-review-preflight.txt)
