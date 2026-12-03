# Phase 5A — Démonstration PostgreSQL

Exécution du 3 décembre 2026 sur la branche `feature/raceops`, avec
`bash raceops/scripts/recovery-demo.sh raceops-api:latest`.

Le projet `raceops-recovery-f12b789cb2437b86` a démarré avec PostgreSQL 16.15,
une base `raceops` en tmpfs et un proxy distinct sur `127.0.0.1:60792`.
Le POST a créé la fiche `1`. Une première lecture a confirmé sa présence
avant le dump. Le DELETE a renvoyé `204`, puis le GET a renvoyé `404` et
la liste était vide. Après vérification du SHA-256 et restauration,
`/healthz`, `/readyz` et la lecture de la fiche ont tous renvoyé `200`.
La réponse restaurée était identique à la réponse d’origine, y compris
`created_at=2026-12-03T09:56:22.095291+00:00`.

Archive locale ignorée par Git :
`raceops/backups/phase5a-f12b789cb2437b86/database.dump`.
SHA-256 vérifié :
`6d9412283e8c885141a1870fb14fea96ba09a73859b89d11f0703834733131d9`.

- [Journal complet de la démonstration](recovery-demo.txt)
- [État Docker avant](docker-before.txt), [après](docker-after.txt) et [comparaison](isolation-check.txt)
- [Tests Python](unit-tests.txt) et [contrôles locaux](local-checks.txt)

Les conteneurs et réseaux temporaires ont été retirés. Les deux stacks
existantes ont conservé leurs identifiants, heures de démarrage et états
de santé. L’inventaire des volumes Docker est identique avant et après.
