# Inventaire provisoire des preuves

## Identité de la release historique Phase 5C

- Source Git complète `a47e1dc46754086363960a97ed1abf786d2b3424`.
- Run GitHub Actions `47086211155`, tentative 1, événement `workflow_dispatch` sur `feature/raceops`. `validate` a réussi le 3 décembre 2026 à 10:28:36Z et `publish` à 10:29:14Z.
- Image `ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2`.
- Index OCI `sha256:fe7c09cffe0ea1ddad30062cfa52a498c1d546b9a1a539c28766ca556c2823d2`, manifeste Linux amd64 `sha256:91207f2c9ad82683dd909bae87c21d4b11ae6c033dfc4ba218ec3d0080d7dfea`.
- Lors de cet audit, la configuration référencée par le manifeste Linux amd64 et `Metadata.ImageID` du rapport Trivy CI ont donné le même digest `sha256:95f27b2826e0b95e9d6821c4eac68fa32c52b05b6d3ea43468aebbf80f644d48`. Le scan porte sur l’archive du candidat avant publication. Le rapprochement de la configuration attribue ce scan à l’image publiée pour cette plateforme. Le digest d’index, le digest de manifeste et celui de configuration désignent des objets OCI distincts.

## Preuves référencées dans le dépôt

| Preuve | Disponibilité et contexte UTC | SHA-256 du fichier |
| --- | --- | --- |
| [Tests unitaires historiques](../raceops/evidence/phase3/unit-tests.txt) | Suivi. 12 tests. Le rapport du run final atteste séparément de 12 tests réussis. | `f249d6235e2cdfdb44bab50f54f7fe70c03ac4c274dcd0757f0b807bfee73cde` |
| [Inspection et CRUD Phase 3](../raceops/evidence/phase3/runtime-and-crud.txt) | Suivi. Audit du 3 décembre 2026. Horodatage UTC précis et versions des outils non consignés dans ce fichier. | `1898acf97326be00ecb74026d93007c3ea0816b71b5d7e5b91c4148e8098e499` |
| [Versions et triage Phase 3](../raceops/evidence/phase3/README.md), [SBOM](../raceops/evidence/phase3/sbom.cdx.json), [rapport](../raceops/evidence/phase3/vulnerabilities.json) | Suivis. Trivy 0.73.0, CycloneDX 1.7. Pièces historiques distinctes du run final. | SBOM `296e857edf593f04f7cb2b718bfef9b33e2c2e2ad79630b1873143ee94be2b0d` · rapport `f6df5920e73abd9c4eab791f83790c3f25e9d7bba9cd424d1208d8dd192e7eb4` |
| [Backup/restore Phase 5A](../raceops/evidence/phase5a/recovery-demo.txt) et [index](../raceops/evidence/phase5a/README.md) | Suivis. Backup 09:56:23Z, restore 09:56:24Z le 3 décembre 2026, PostgreSQL 16.15. Le checksum de la sauvegarde figure dans le journal. L’archive de données reste exclue. | Journal `ec3af96f2d9a0ac3624e2c3f0e0b5a0084c6a9c1a93a4404777d389535717a78` |
| [Panne et rollback Phase 5B](../raceops/evidence/phase5b/release-demo.txt) et [index](../raceops/evidence/phase5b/README.md) | Suivis. 10:00:24–10:01:42Z le 3 décembre 2026. Docker 29.9.2, Compose 5.6.1, images locales. | Journal `2cb67c667d87a152972a76246e215e26eaeaef3c16d1e06cf0eb886b2f453034` |
| [Vérification Phase 5C](../raceops/evidence/phase5c/registry-verification.txt) | Présent localement et non suivi à la date de l’audit. 3 décembre 2026 à 10:36:51Z. Versions Docker, Compose et Buildx non consignées dans ce journal. | `ab77bb500a2dcf40e6b73f5e5240f973542999e84e85d5e51732f2fda1cb7fb5` |

Les dossiers [Phase 3](../raceops/evidence/phase3/README.md),
[Phase 5A](../raceops/evidence/phase5a/README.md) et
[Phase 5B](../raceops/evidence/phase5b/README.md) indexent les contrôles
complémentaires et les relevés d’isolation. Le journal 5C doit être
inclus explicitement dans le futur rendu. Une archive du seul répertoire
préliminaire ne contiendrait ni les journaux liés, ni les définitions et
scripts du répertoire RaceOps. Vérifier les chemins finaux selon le
format institutionnel.

## Artefacts du run

Les artefacts suivants ont été consultés ou téléchargés en lecture seule
depuis le run `47086211155`. Le rapport Trivy a été daté du
3 décembre 2026 à 10:28:23Z et le SBOM du même jour à 10:28:30Z.
Trivy 0.73.0 et CycloneDX 1.7, avec 101 composants. Le résumé a déclaré
0 CRITICAL et 61 HIGH, dont 8 avec version corrigée mentionnée.

| Artefact | Accessibilité constatée le 3 décembre 2026 | SHA-256 des fichiers téléchargés |
| --- | --- | --- |
| `raceops-release-a47e1dc46754086363960a97ed1abf786d2b3424-1` (ID 15709016107) | Téléchargé dans un espace temporaire. Expire le 3 mars 2027 à 10:27:23Z. | `release.env` · `a9707ccd46aec84d3481da28fb2ac403ce45e33e22efa1e99f7ab62fa69b56df` |
| `raceops-ci-a47e1dc46754086363960a97ed1abf786d2b3424-1` (ID 15708356738) | Téléchargé dans un espace temporaire. Expire le 17 décembre 2026 à 10:28:31Z. | `sbom.cdx.json` · `83a744562a116838f1842b58fae62204d75402851a6bd23a59c46a76d313efb8` · `vulnerabilities.json` · `c05c3dbb5af266369ddc334c1b699c881c08a69dd230772568ea44655d5b8885` · `summary.md` · `ce9066a12c83a1d86e640e9c68390ff6c3eb755e5afbfbbe8d5d40ec38d7ece3` |
| `raceops-candidate-a47e1dc46754086363960a97ed1abf786d2b3424-1` (ID 15708142344) | Présent à l’inventaire distant, expire le 6 décembre 2026 à 10:28:32Z. L’archive Docker de 50,7 Mo est restée dans GitHub Actions. | Aucun téléchargement effectué pendant l’audit. |

Avant leur expiration, conserver les rapports CI utiles et `release.env`
dans des emplacements approuvés pour le rendu. Confirmer l’accès de
l’enseignant au dépôt, aux artefacts et à GHCR par les canaux du cours.
Le [guide de release](../raceops/RELEASE.md) décrit le téléchargement.


## Correctifs locaux Phase 6A

Build Linux amd64 le 3 décembre 2026 de 10:46:37Z à 10:47:19Z,
Docker 29.9.2, Compose 5.6.1. Le tag local correspond à l’ID
`sha256:0a0a88efa9e619d2fa091d81d8c6a4bd2295e03834bc8cfb5429ddce74e89bdd`.
La version `0.1.0+dirty` et le SHA de base apparaissent dans le label
OCI et la réponse `/version`. Les fichiers 6A sont locaux et non
suivis à ce stade. Le SHA de base est aussi celui de la release
historique, mais celle-ci n’incorpore pas les correctifs 6A.

- [local-checks.txt](../raceops/evidence/phase6a/local-checks.txt) · `880712ebf9bb1e519117e7347c21b708efc301312d22f1ac3b133d2ea0f1d9ec`
- [docker-smoke.txt](../raceops/evidence/phase6a/docker-smoke.txt) · `e9b741bd2a717b347296c3a3f15c0c4b98f6a686d0681f819664d358696e0072`
- [isolation-check.txt](../raceops/evidence/phase6a/isolation-check.txt) · `9da3ba87aafd45cf0eaa2caf38fa4f95596910f12a615400b3677fd44f50d042`


## Démonstrations locales Phase 6B

Vérifications du 3 décembre 2026 à 10:52 UTC avec Docker client/serveur
29.9.2, Compose 5.6.1 et l’ID d’image local Phase 6A ci-dessus.
PostgreSQL a réellement été arrêté et redémarré sur le volume distinct
`raceops-phase6b-245d8464e216dcf7_db-data`. Le proxy temporaire a pris
`127.0.0.1:50789`. Le journal atteste les codes HTTP, les écritures
interdites, l’isolation réseau, l’UID de Gunicorn et son arrêt en 0,485 s
après SIGTERM. Le smoke test supplémentaire a utilisé PostgreSQL en
tmpfs et confirmé le CRUD ainsi que la persistance après recréation de l’API.

Ces fichiers sont locaux et non suivis. La vérification de 8080 est
statique, le proxy TD06 ayant déjà publié ce port. Aucune valeur
d’accès, archive d’image ou archive de données n’est jointe.

- [runtime-demo.txt](../raceops/evidence/phase6b/runtime-demo.txt) · `cadcaa69a6b6a9496f825b799bcbea79b8b9d758ab9888d58f852d452fafbe69`
- [isolated-smoke.txt](../raceops/evidence/phase6b/isolated-smoke.txt) · `5ebde29cd6dddc68495935d2e36c3d22a4031573ffe99663e2ef67207900d808`
- [port-convention.txt](../raceops/evidence/phase6b/port-convention.txt) · `38099df4827bf095ca8b3ed0ec161f8f5322395a0d63b756e0d2b250373d64f9`
- [local-checks.txt](../raceops/evidence/phase6b/local-checks.txt) · `d3c3d8a4ee7641f6dc5928a857871c171b4dedd604c0de502915e8e67981212e`
- [isolation-check.txt](../raceops/evidence/phase6b/isolation-check.txt) · `dc0fd3c4a38270ef146f17ebdba0c89ff2c977c15fac4722bc0b605be1048d9b`


## Nouvelle release et retour manuel Phase 6D

Le run `47091991935`, tentative 1, a réussi la validation et la
publication sur `f4e5e040f1d7c2a6236b26c33bc606402ca7578e`.
L’image D est
`ghcr.io/gaetanflandin/containerization-technologies-esilv/raceops-api@sha256:dcef538ed96e477d5dad7c15fce5f859347b3d298398370666d27b80911b5992`.
L’artefact GitHub Actions `raceops-ci-f4e5e040f1d7c2a6236b26c33bc606402ca7578e-1`
(ID 15712500940) expire le 17 décembre 2026 à 11:03:14Z. L’artefact de
release (ID 15712965046) expire le 3 mars 2027 à 11:02:22Z. Archiver les
rapports et métadonnées selon le format institutionnel.

Les [preuves Phase 6D](../raceops/evidence/phase6d/README.md) attestent
le retour manuel entre les deux références GHCR, le 3 décembre 2026
à 11:15–11:16Z, avec Docker 29.9.2 et Compose 5.6.1. Les fichiers ci-dessous
sont présents localement et non suivis à la date de la vérification.

- [phase6c/registry-verification.txt](../raceops/evidence/phase6c/registry-verification.txt) · `31e7486b3059725718e669f0a2f96ed8081d0df15ed6b1fad67bac2ceaccb68e`
- [phase6d/init.txt](../raceops/evidence/phase6d/init.txt) · `2026d2da7cf8a95e67148fe32d33d3775aca2ed8c31be006e6c55475e4f6884b`
- [phase6d/deploy.txt](../raceops/evidence/phase6d/deploy.txt) · `51b296088d7c26eae048c0986d2186b2b3404676521a2a2cc238e2d2e3f13b4b`
- [phase6d/rollback.txt](../raceops/evidence/phase6d/rollback.txt) · `411d2b1c9a0268f533cf74a8b910a4e22f6d4990ebde51b3ecfdfce2e6bcc001`
- [phase6d/cleanup.txt](../raceops/evidence/phase6d/cleanup.txt) · `f9f273aa91ef29b40b4610ece550a5b8f63f2d8bea65fbd12267413bdbabcdfb`
- [phase6d/isolation-check.txt](../raceops/evidence/phase6d/isolation-check.txt) · `3f514eaf3e25c90782c88df51b0695b4d16689cbeecaad293713e5263bd84b47`

## Rapports D conservés en phase 6E

Rapport Trivy horodaté le 3 décembre 2026 à 11:03:10Z, SBOM CycloneDX
1.7 à 11:03:14Z. Le manifeste Linux amd64 référencé par l’index D est
`sha256:953d0fa32a2ca059ca8215e5025febe6d4db649717a85fdea85353bfd0d22e27`.
La configuration OCI dans ce manifeste est
`sha256:42bb2fc340a91bcb289eedfcee9b4896e3eed1a7ab37c4ca013824325b39fe78`,
exactement la valeur `Metadata.ImageID` du rapport d’analyse D.
Cette égalité localise le scan sur le composant publié pour cette
plateforme. Le digest d’index D reste la référence de déploiement.

Les [rapports D](security.md) et la [preuve de 14 tests CI](evidence/release-d/unit-tests.txt)
ont été téléchargés et conservés sans transformation. Le
[relevé de release](evidence/release-d/registry-metadata.txt) reprend
les champs publics de `release.env` et le numéro du run, en omettant
l’URL du dépôt. Les révisions P et D ont déjà été recoupées avec les
runs 47086211155 et 47091991935, respectivement.
Les artefacts non copiés restent soumis aux dates d’expiration ci-dessus.
Les rapports de P restent référencés avec leur date d’expiration dans
la section historique. Le [relevé SHA-256](evidence/SHA256SUMS) associe
les fichiers archivés, les preuves historiques et les origines
réutilisées du dépôt à leurs empreintes respectives.

## Port loopback 8080 — preuve CI Phase 6F

Le [run 47096320746](https://github.com/gaetanflandin/Containerization-Technologies-ESILV/actions/runs/47096320746) est un push sur
`feature/raceops` au SHA `909871970f4b43a0f3afe7b9fc1a46416419966e`.
Le job `validate` et l’étape 8080 ont réussi. Le job `publish` a été ignoré.
L’artefact (ID 15714135273) expire le 17 décembre 2026 à 11:29:54Z.
Le journal, les fichiers d’identité, les tests et le résumé sélectionnés
ont été comparés à l’artefact GitHub téléchargé. Les journaux sont conservés sans transformation.

| Mesure | Résultat observé |
| --- | --- |
| Fenêtre UTC | 2026-12-03T11:29:08Z – 2026-12-03T11:29:33Z |
| Outils | Docker client et serveur 29.4.2, Compose 5.1.3 |
| Projet Compose | `raceops-ci-043056c66c488ff1` |
| Image CI | `raceops-ci:909871970f4b43a0f3afe7b9fc1a46416419966e`, ID local `sha256:ebbeb3bfc7ca5aba2d8a6e3c57a2eabe40fbba8a957b05906e0ea3907d8f1638`, révision OCI `909871970f4b43a0f3afe7b9fc1a46416419966e`, version `0.1.0` |
| Publication runtime | Proxy `8080/tcp` sur `127.0.0.1:8080`. Aucun binding hôte API ou PostgreSQL. |
| HTTP | `/healthz`, `/readyz`, `/version` à 200. Version et révision conformes aux labels. Liste et lecture à 200, création à 201, modification à 200, statut invalide à 400, suppression à 204 puis lecture à 404. |
| Sorties | `smoke_exit_code=0`, `cleanup_exit_code=0`, `workflow_smoke_exit_code=0`. Conteneurs et réseaux temporaires retirés. |
| Preuve primaire | [port-8080.txt](../raceops/evidence/phase6f/raceops-ci-909871970f4b43a0f3afe7b9fc1a46416419966e-1/port-8080.txt) · SHA-256 `c2d32f56661a8edf9af6b2c1d83f156470b4c6b79b8e8805f9fbf1515c89d697` |

Ce résultat concerne une image construite sur le runner, sans publication
GHCR. D reste l’image du SHA
`f4e5e040f1d7c2a6236b26c33bc606402ca7578e`, digest de registre
`sha256:dcef538ed96e477d5dad7c15fce5f859347b3d298398370666d27b80911b5992`.
