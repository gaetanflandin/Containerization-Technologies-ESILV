# Architecture RaceOps et transfert Kubernetes

## Topologie actuelle

```text
Hôte 127.0.0.1:8081 (8080 configurable, port dynamique en essai)
  → NGINX :8080 [edge]
      → Gunicorn/Flask :8000 [edge, data]
          → PostgreSQL :5432 [data, réseau interne]
```

[Compose](../raceops/compose.yaml) orchestre les trois conteneurs. Seul
le proxy publie un port. [NGINX](../raceops/nginx.conf) relaie les routes
HTTP. Le [Dockerfile multi-stage](../raceops/Dockerfile) produit une API
Gunicorn exécutée sous UID/GID 10001, et la [définition SQL](../raceops/schema.sql)
initialise la base. PostgreSQL conserve son volume nommé en exploitation.
Les relectures GHCR isolées utilisent du tmpfs, tandis que le test d’arrêt
réel du moteur a utilisé un volume nommé jetable dédié.

`/healthz` vérifie le processus API. `/readyz` dépend de PostgreSQL.
`/version` associe la version et le SHA à l’image D. P garde son contrat
historique de santé et de lecture et son identité OCI.

## Transfert d’architecture vers Kubernetes

| Compose | Cible conceptuelle et contrôle à transférer |
| --- | --- |
| Proxy publié en loopback | Route Ingress ou accès privé selon l’environnement approuvé. Accès de revue via un tunnel ou port-forward local. Éviter la publication directe de l’API ou de PostgreSQL. |
| API immuable | Deployment avec l’image D par digest. Probes liveness sur `/healthz`, readiness sur `/readyz`, délai de démarrage et période de terminaison adaptés aux observations réelles. |
| Réseaux edge/data | Services internes et NetworkPolicies, ingress vers l’API depuis le proxy, egress API vers PostgreSQL, aucune route PostgreSQL depuis le frontal. Confirmer l’application des politiques par le CNI. |
| PostgreSQL et volume | Service privé et stockage persistant géré par StatefulSet ou service approuvé. Une politique de sauvegarde et une restauration restent nécessaires lors d’une perte de PVC. |
| Secret fichier et restrictions | Secret projeté en lecture seule, configuration non sensible séparée, UID/GID, rootfs RO, `allowPrivilegeEscalation: false`, retrait des capacités de l’API, `emptyDir` borné pour le tmpfs et limites. Vérifier les besoins d’init PostgreSQL séparément. |
| Santé Compose et retour arrière | Ordonnancement et disponibilité gérés par les probes et le contrôleur. Vérifier le retour de l’API vers un digest connu, distinct de la restauration de données. Le budget SIGTERM sert de point de départ à un test avec requêtes actives. |

Le [contrôle 8080 sur GitHub Actions](evidence-inventory.md#port-loopback-8080--preuve-ci-phase-6f)
a confirmé la publication sur boucle locale et l’absence de ports hôte
pour l’API et PostgreSQL avec une image de CI distincte de D.

Le transfert est documentaire. Aucun cluster, manifeste Kubernetes ou
test Kubernetes n’a été réalisé dans ce projet.
