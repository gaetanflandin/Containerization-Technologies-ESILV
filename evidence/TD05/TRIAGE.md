# TD05 — Triage des alertes HIGH et CRITICAL

Le scan vérifié contient **61 occurrences HIGH**, **0 CRITICAL** et **18 identifiants distincts** parmi ces occurrences. La version corrigée ci-dessous est celle indiquée par le JSON du scan. Une cellule « aucune signalée » indique que le rapport ne renseigne aucune version corrigée. [Rapport source](vulnerabilities.json) · [Empreintes](scanner-artifacts.sha256)

**Responsable de chaque décision** — mainteneur du projet de cours (Gaëtan Flandin, rôle proposé). **Revue de chaque décision** — 6 décembre 2026 au plus tard, ou dès qu’un correctif est publié ou que le périmètre change. Toute acceptation temporaire proposée expire à cette date et vaut uniquement pour l’expérience locale. À l’échéance, réévaluer avant de prolonger ou d’élargir l’usage.

La colonne « atteignabilité » distingue la présence d’un paquet du chemin vulnérable. Les conclusions portent sur les routes et les réglages examinés, avec une atteignabilité inconnue pour les appels transitifs non établis. Le triage ne repose sur aucun essai d’exploitation. [Sources et sondes en lecture seule](step5-triage-context.txt) · [Modèle de menace](THREAT_MODEL.md) · [Contrôles actifs](step5-return-runtime.txt)

Pour toute reconstruction proposée, sélectionner une base épinglée ou des dépendances verrouillées contenant la correction, **scanner le nouveau digest** et rejouer les smoke tests et la régression avant promotion. L’image actuelle est conservée à cette étape. Les restrictions runtime réduisent certaines voies d’accès. Un processus API compromis pourrait encore utiliser son accès légitime à PostgreSQL.

## Décisions par avis

Chaque ligne s’applique à toutes les occurrences du même identifiant listées ensuite, avec le responsable et l’échéance ci-dessus.

| Avis | Domaine | Atteignabilité dans ce projet | Entrée possible et impact | Décision proposée | Risque résiduel |
| --- | --- | --- | --- | --- | --- |
| CVE-2026-109518 | APT | Aucun appel APT dans les routes examinées. L’étape builder installe les dépendances Python via pip. L’usage hors de ce chemin est inconnu. | Un téléchargement de paquets dans un environnement intercepté pourrait faire installer du code non prévu. | Reconstruire sur une base épinglée corrigée | La présence d’APT reste un risque pour une maintenance qui lancerait une installation. |
| CVE-2026-76642 | Montage local | Aucune opération de montage dans les routes examinées. API non-root, capacités retirées, aucun accès au démon Docker. | Un processus local déjà compromis pourrait chercher un contexte de montage privilégié et altérer les montages. | Atténuer. Conserver les restrictions de montage et de privilèges, vérifier le correctif amont à la revue | Un contexte plus privilégié ou un changement de politique réintroduit le risque. |
| CVE-2026-78408 | Espaces de noms | Aucun usage de nsenter dans les routes examinées. Aucun espace de noms hôte configuré pour l’API. | Un accès préalable à un outil de changement d’espace de noms avec privilèges pourrait perturber l’isolation des cgroups. | Atténuer. Conserver l’absence d’espaces de noms hôte et de capacités | Le contrôle du démon Docker reste hors de cette frontière. |
| CVE-2026-78409 | Résolution de montage | Aucune opération de montage n’a été observée sur le chemin API. Les montages applicatifs sont préparés par Compose. | Une opération de montage privilégiée sur un chemin contrôlable pourrait sortir du sous-arbre prévu. | Atténuer. Conserver les montages déclarés et l’absence de capacités | Une configuration future acceptant des chemins non fiables demanderait une nouvelle analyse. |
| CVE-2026-78410 | Montage bind | Aucun montage bind déclenché par les routes. NoNewPrivs est actif dans l’API. | Un acteur local disposant d’un chemin modifiable et d’un montage privilégié pourrait rediriger l’accès vers un autre emplacement. | Atténuer. Maintenir NoNewPrivs et contrôler les montages hôte | Le risque subsiste pour une exécution en dehors de ces restrictions. |
| CVE-2026-54369 | ACL | Aucun appel ACL dans les sources examinées. Usage transitif et accessibilité des fonctions vulnérables inconnus. | Un acteur local contrôlant un chemin traité par une opération ACL dotée de privilèges pourrait affecter les permissions de fichiers. | Atténuer. Conserver les chemins d’écriture limités et les droits non-root | Les tmpfs restent modifiables et les dépendances transitives ne sont pas entièrement caractérisées. |
| CVE-2025-69720 | Terminfo | Gunicorn et les routes ne lancent pas infocmp dans les sources examinées. Aucun scénario non interactif atteignant l’outil n’a été établi. | Le traitement d’une entrée terminfo non fiable par cet outil pourrait entraîner une exécution de code. | Accepter temporairement pour le labo local, sans usage de fichiers terminfo non fiables | Un accès shell ou un outil de diagnostic ajouté peut atteindre ce composant. |
| CVE-2026-103111 | Expressions régulières | L’API reçoit du texte JSON. Aucun passage d’une expression fournie par le client à l’API JIT de PCRE2 n’a été trouvé. Usage transitif inconnu. | Un client pourrait provoquer une corruption mémoire si une fonction future transmet des expressions non fiables au JIT. | Reconstruire sur une base épinglée corrigée | Le paquet reste installé et l’inventaire des appels natifs n’est pas exhaustif. |
| CVE-2026-119373 | SQLite FTS5 | Les routes de données utilisent psycopg et PostgreSQL. Aucun chemin vers FTS5 n’est établi. | Des entrées de recherche contrôlées dans un futur usage FTS5 pourraient arrêter le processus. | Accepter temporairement pour le labo local, sans ajout de fonctionnalité SQLite | Une dépendance ou un outil futur pourrait rendre FTS5 accessible. |
| CVE-2026-119374 | SQLite, index | Aucun import de base SQLite ou traitement d’index dans les routes examinées. Usage indirect inconnu. | Un fichier SQLite non fiable traité par la fonction affectée pourrait corrompre la mémoire et permettre une exécution de code. | Accepter temporairement pour le labo local, sans traiter de bases SQLite externes | Un import ajouté ultérieurement change immédiatement le périmètre accepté. |
| CVE-2026-119379 | SQLite, réplication | Les données de l’API sont dans PostgreSQL. Aucun chemin SQLite de traitement de changements n’a été identifié. | Un flux de réplication SQLite non fiable pourrait corrompre la mémoire dans un futur usage du module de sessions. | Accepter temporairement pour le labo local, sans appliquer de changements SQLite externes | L’usage transitif demeure inconnu. |
| CVE-2026-107494 | OpenSSL QUIC | OpenSSL est disponible dans Python. Le seul port publié sert HTTP via NGINX et Gunicorn. Aucun flux QUIC de l’API n’est établi. | Un pair QUIC malveillant pourrait épuiser la mémoire du processus exposé à ce protocole. | Atténuer. Garder QUIC désactivé sur ce chemin et maintenir les limites mémoire | L’activation du protocole ou un autre consommateur de la bibliothèque réouvre le risque. |
| CVE-2026-124709 | OpenSSL QUIC | OpenSSL est disponible dans Python. Le chemin observé utilise HTTP sur TCP et PostgreSQL. Aucun serveur QUIC n’est établi dans l’API. | Un pair QUIC malveillant pourrait provoquer une fuite de mémoire et dégrader la disponibilité. | Atténuer. Maintenir les limites et éviter toute activation QUIC avant réévaluation | Ces limites bornent le processus mais ne garantissent pas sa disponibilité. |
| CVE-2026-84782 | OpenSSL DTLS | OpenSSL est disponible dans Python. Aucun endpoint DTLS dans le modèle ni dans les routes examinées. Usage transitif de DTLS inconnu. | Un pair DTLS pourrait provoquer une divulgation si ce chemin de négociation était activé. | Reconstruire sur une base épinglée corrigée | Une utilisation future de DTLS resterait concernée tant que le digest actuel est en service. |
| CVE-2026-16742 | systemd-homed | Le démarrage API exécute Gunicorn et aucun service homed n’est déclaré dans Compose. | Un utilisateur local géré par homed pourrait obtenir des groupes non autorisés dans un environnement qui l’utilise. | Accepter temporairement pour le labo local sans homed | La présence des bibliothèques ne caractérise pas tous les usages hors du périmètre testé. |
| CVE-2026-124851 | Zstandard | Aucune décompression Zstandard explicite dans les routes examinées. Bibliothèque installée, usage indirect inconnu. | Le traitement de données compressées non fiables par le composant pourrait divulguer le contenu d’un tampon. | Reconstruire sur une base épinglée corrigée | La présence du paquet expose tout éventuel consommateur indirect. |
| CVE-2026-9538 | Archives Perl | Aucune route ne traite d’archive tar et Gunicorn ne lance pas Perl dans la configuration examinée. | Un fichier tar non fiable traité par Archive::Tar pourrait épuiser la mémoire. | Accepter temporairement pour le labo local, sans traitement d’archives externes dans le runtime | Un outil de maintenance qui utiliserait Perl sur un fichier externe peut réintroduire le risque. |
| CVE-2026-85091 | zlib | Python confirme zlib 1.3.1. Aucun chemin de production de fichiers gzip par les routes n’a été établi. Les appels natifs effectifs restent inconnus. | Une écriture gzip atteignant le chemin affecté pourrait corrompre la mémoire du processus. | Reconstruire sur une base épinglée corrigée | La bibliothèque reste disponible dans un runtime qui traite des entrées HTTP. |

## Occurrences individuelles

Le chemin JSON utilise des indices partant de zéro. Les occurrences d’un avis partagé entre plusieurs paquets sont conservées séparément pour permettre la vérification.

| Chemin dans le rapport | Gravité | Avis | Paquet | Installée | Corrigée selon Trivy |
| --- | --- | --- | --- | --- | --- |
| `Results[0].Vulnerabilities[0]` | HIGH | CVE-2026-109518 | `apt` | `3.0.3` | `3.0.4` |
| `Results[0].Vulnerabilities[3]` | HIGH | CVE-2026-76642 | `bsdutils` | `1:2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[4]` | HIGH | CVE-2026-78408 | `bsdutils` | `1:2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[5]` | HIGH | CVE-2026-78409 | `bsdutils` | `1:2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[6]` | HIGH | CVE-2026-78410 | `bsdutils` | `1:2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[25]` | HIGH | CVE-2026-54369 | `libacl1` | `2.3.2-2+b1` | Aucune signalée |
| `Results[0].Vulnerabilities[27]` | HIGH | CVE-2026-109518 | `libapt-pkg7.0` | `3.0.3` | `3.0.4` |
| `Results[0].Vulnerabilities[30]` | HIGH | CVE-2026-76642 | `libblkid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[31]` | HIGH | CVE-2026-78408 | `libblkid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[32]` | HIGH | CVE-2026-78409 | `libblkid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[33]` | HIGH | CVE-2026-78410 | `libblkid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[100]` | HIGH | CVE-2026-76642 | `liblastlog2-2` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[101]` | HIGH | CVE-2026-78408 | `liblastlog2-2` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[102]` | HIGH | CVE-2026-78409 | `liblastlog2-2` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[103]` | HIGH | CVE-2026-78410 | `liblastlog2-2` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[108]` | HIGH | CVE-2026-76642 | `libmount1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[109]` | HIGH | CVE-2026-78408 | `libmount1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[110]` | HIGH | CVE-2026-78409 | `libmount1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[111]` | HIGH | CVE-2026-78410 | `libmount1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[114]` | HIGH | CVE-2025-69720 | `libncursesw6` | `6.5+20250216-2` | Aucune signalée |
| `Results[0].Vulnerabilities[124]` | HIGH | CVE-2026-103111 | `libpcre2-8-0` | `10.46-1~deb13u2` | `10.46-1~deb13u3` |
| `Results[0].Vulnerabilities[132]` | HIGH | CVE-2026-76642 | `libsmartcols1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[133]` | HIGH | CVE-2026-78408 | `libsmartcols1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[134]` | HIGH | CVE-2026-78409 | `libsmartcols1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[135]` | HIGH | CVE-2026-78410 | `libsmartcols1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[138]` | HIGH | CVE-2026-119373 | `libsqlite3-0` | `3.46.1-7+deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[139]` | HIGH | CVE-2026-119374 | `libsqlite3-0` | `3.46.1-7+deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[140]` | HIGH | CVE-2026-119379 | `libsqlite3-0` | `3.46.1-7+deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[152]` | HIGH | CVE-2026-107494 | `libssl3t64` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[153]` | HIGH | CVE-2026-124709 | `libssl3t64` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[154]` | HIGH | CVE-2026-84782 | `libssl3t64` | `3.5.7-1~deb13u2` | `3.5.7-1~deb13u3` |
| `Results[0].Vulnerabilities[186]` | HIGH | CVE-2026-16742 | `libsystemd0` | `257.13-1~deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[192]` | HIGH | CVE-2025-69720 | `libtinfo6` | `6.5+20250216-2` | Aucune signalée |
| `Results[0].Vulnerabilities[194]` | HIGH | CVE-2026-16742 | `libudev1` | `257.13-1~deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[200]` | HIGH | CVE-2026-76642 | `libuuid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[201]` | HIGH | CVE-2026-78408 | `libuuid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[202]` | HIGH | CVE-2026-78409 | `libuuid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[203]` | HIGH | CVE-2026-78410 | `libuuid1` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[206]` | HIGH | CVE-2026-124851 | `libzstd1` | `1.5.7+dfsg-1` | `1.5.7+dfsg-1+deb13u1` |
| `Results[0].Vulnerabilities[207]` | HIGH | CVE-2026-76642 | `login` | `1:4.16.0-2+really2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[208]` | HIGH | CVE-2026-78408 | `login` | `1:4.16.0-2+really2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[209]` | HIGH | CVE-2026-78409 | `login` | `1:4.16.0-2+really2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[210]` | HIGH | CVE-2026-78410 | `login` | `1:4.16.0-2+really2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[217]` | HIGH | CVE-2026-76642 | `mount` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[218]` | HIGH | CVE-2026-78408 | `mount` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[219]` | HIGH | CVE-2026-78409 | `mount` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[220]` | HIGH | CVE-2026-78410 | `mount` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[223]` | HIGH | CVE-2025-69720 | `ncurses-base` | `6.5+20250216-2` | Aucune signalée |
| `Results[0].Vulnerabilities[225]` | HIGH | CVE-2025-69720 | `ncurses-bin` | `6.5+20250216-2` | Aucune signalée |
| `Results[0].Vulnerabilities[227]` | HIGH | CVE-2026-107494 | `openssl` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[228]` | HIGH | CVE-2026-124709 | `openssl` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[229]` | HIGH | CVE-2026-84782 | `openssl` | `3.5.7-1~deb13u2` | `3.5.7-1~deb13u3` |
| `Results[0].Vulnerabilities[254]` | HIGH | CVE-2026-107494 | `openssl-provider-legacy` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[255]` | HIGH | CVE-2026-124709 | `openssl-provider-legacy` | `3.5.7-1~deb13u2` | Aucune signalée |
| `Results[0].Vulnerabilities[256]` | HIGH | CVE-2026-84782 | `openssl-provider-legacy` | `3.5.7-1~deb13u2` | `3.5.7-1~deb13u3` |
| `Results[0].Vulnerabilities[285]` | HIGH | CVE-2026-9538 | `perl-base` | `5.40.1-6+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[296]` | HIGH | CVE-2026-76642 | `util-linux` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[297]` | HIGH | CVE-2026-78408 | `util-linux` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[298]` | HIGH | CVE-2026-78409 | `util-linux` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[299]` | HIGH | CVE-2026-78410 | `util-linux` | `2.41.5-0+deb13u1` | Aucune signalée |
| `Results[0].Vulnerabilities[302]` | HIGH | CVE-2026-85091 | `zlib1g` | `1:1.3.dfsg+really1.3.1-1+b1` | `1:1.3.dfsg+really1.3.1-1+deb13u1` |
