# Phase 6B — Panne PostgreSQL, SIGTERM et sécurité

Le 3 décembre 2026 à 10:52 UTC, le projet
`raceops-phase6b-245d8464e216dcf7` a exécuté l’image locale
`sha256:0a0a88efa9e619d2fa091d81d8c6a4bd2295e03834bc8cfb5429ddce74e89bdd`
(Phase 6A, `0.1.0+dirty`, SHA de base
`a47e1dc46754086363960a97ed1abf786d2b3424`). Docker client et serveur
29.9.2, Compose 5.6.1. Le proxy temporaire écoutait
`127.0.0.1:50789`.

- **Panne PostgreSQL.** Les deux sondes répondaient 200 avant l’arrêt.
  Le conteneur PostgreSQL est passé à `exited` avec le code 0.
  `/healthz` a répondu 200 avec `{"status":"ok"}` et
  `/readyz` 503 avec `{"error":"Service Unavailable","message":"PostgreSQL is unavailable."}`.
  Le même conteneur PostgreSQL a redémarré sur le même volume nommé.
  `/readyz` a répondu 200 et la fiche 1 a été relue à l’identique.
- **SIGTERM.** Le maître Gunicorn, PID 1, a reçu uniquement SIGTERM
  lorsque les deux sondes répondaient 200. La durée mesurée jusqu’à
  `docker wait` était de **0,485 s** pour un seuil de 15 s, code 0.
  Les journaux montrent la réception du signal, la sortie des deux
  workers et l’arrêt du maître. Aucun SIGKILL ni repli par `docker stop`
  n’a été utilisé pour l’API. Le test s’est déroulé sans requête longue
  ou en cours au moment du signal.
- **Sécurité.** UID/GID 10001, capacités effectives, permises et bornées
  à zéro pour Gunicorn, `NoNewPrivs=1`. Écritures dans `/app` et
  `/var/tmp` refusées avec EROFS, écriture dans `/tmp` réussie.
  Seul le proxy publiait un port, sur la boucle locale. Le réseau
  PostgreSQL était interne et la sonde frontale a atteint l’API,
  mais sa connexion TCP directe à PostgreSQL a expiré. L’API a joint
  PostgreSQL sur le réseau privé. Limites en MiB, CPU et PID relevées
  pour les trois services. Le mot de passe éphémère n’a été trouvé ni
  dans les métadonnées et couches de l’image, ni dans les journaux
  capturés. Le chemin du secret était absent hors montage. Cette
  recherche est ciblée sur la valeur générée pour ce test.
- **Port 8080.** Le modèle Compose avec `RACEOPS_PROXY_PORT=8080`
  est valide. TD06 publiait déjà 8080 sur cet hôte, donc la vérification
  réelle a utilisé un port dynamique. Le défaut RaceOps reste 8081
  et la publication reste liée à la boucle locale.

[Journal horodaté des trois démonstrations](runtime-demo.txt),
[contrôle des ports](port-convention.txt), [contrôles locaux](local-checks.txt)
et [smoke test complémentaire](isolated-smoke.txt).

Les [conteneurs actifs avant](docker-before.txt) et
[après](docker-after.txt) sont identiques. Les listes de volumes
[avant](volumes-before.txt) et [après](volumes-after.txt) montrent une
seule addition, le volume isolé dédié à la démonstration. Ce volume
de données fictives a été conservé, et les conteneurs et réseaux
temporaires ont été retirés. Voir la [comparaison](isolation-check.txt).

La publication GHCR historique reste distincte. Aucun rollback entre
digests GHCR n’a été tenté.
