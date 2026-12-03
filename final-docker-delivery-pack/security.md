# Sécurité et vulnérabilités de D

Le [rapport brut](security/vulnerabilities.json), le [SBOM CycloneDX](security/sbom.cdx.json),
le [résumé Trivy](security/summary.md) et la [version du scanner](security/trivy-version.txt)
proviennent du run 47091991935. L’[inventaire](evidence-inventory.md) lie
le digest OCI du registre à la configuration exacte scannée.

Trivy 0.73.0 relève **0 CRITICAL et 61 HIGH**, dont **8** entrées
paquet–avis avec correctif indiqué et **53** sans version corrigée
indiquée. Le seuil CI bloque les CRITICAL et conserve les HIGH dans
les rapports. Une exécution réussie ne valide pas l’acceptation
institutionnelle de ces risques.

Priorité de traitement proposée pour les 8 entrées avec correctif :
`apt`, `libapt-pkg7.0`, `libpcre2-8-0`, `libssl3t64`, `libzstd1`,
`openssl`, `openssl-provider-legacy` et `zlib1g`. Revoir le pin Debian
de la base quand une base corrigée compatible est disponible, reconstruire,
scanner et vérifier un nouveau digest. Pour les 53 autres, suivre la base
éditeur et évaluer l’exposition réelle avant toute décision d’acceptation.
Les entrées peuvent désigner le même avis dans plusieurs paquets.
Aucun correctif n’a été appliqué au digest D dans cet audit.

| Risque | Contrôle et preuve | Résiduel |
| --- | --- | --- |
| Accès direct à PostgreSQL | Boucle locale NGINX seule et réseau data interne. La sonde frontale échoue, l’API atteint la base. [Phase 6B](../raceops/evidence/phase6b/runtime-demo.txt) | Les conteneurs autorisés sur data et les opérateurs Docker restent privilégiés. La sonde était locale. |
| Écriture ou privilèges dans l’API | PID 1 non-root, capacités zéro, NoNewPrivs, EROFS hors tmpfs, limites inspectées. [Phase 6B](../raceops/evidence/phase6b/runtime-demo.txt) | L’API peut écrire là où son métier l’exige, notamment par son compte PostgreSQL. Les restrictions de la base tiennent compte de son initialisation. |
| Fuite de secret | Fichier monté, ni source ni archive de sauvegarde dans le build. Recherche ciblée du secret de test dans l’image et les journaux. [Phase 6B](../raceops/evidence/phase6b/runtime-demo.txt) | La recherche ciblée ne garantit pas l’absence de tout secret. L’hôte et le contrôle du groupe restent dans la frontière de confiance. |
| Substitution et récupération | Déclenchement manuel, image testée identifiée par SHA et activée par digest pour le runbook GHCR. [Preuve D](../raceops/evidence/phase6c/registry-verification.txt), [retour manuel](../raceops/evidence/phase6d/README.md) | Le registre, le compte de publication et le poste opérateur sont de confiance. Le rollback n’annule pas une migration ou une écriture dans PostgreSQL. |
| Vulnérabilités d’infrastructure | Inventaire et politique appliqués à l’API du digest D. | NGINX, PostgreSQL, noyau, communications et exploitabilité de chaque avis sont hors de ce scan. |
