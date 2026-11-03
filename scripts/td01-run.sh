
#!/usr/bin/env bash
set -euo pipefail

# Charger les paramètres du cours
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/course-env.sh"

# Créer et démarrer le conteneur web
docker run --detach \
  --name td01-web \
  --platform "$COURSE_IMAGE_PLATFORM" \
  --label course.lab=TD01 \
  --label course.environment=course-lab \
  --restart no \
  --publish 127.0.0.1:8080:8080 \
  "$NGINX_IMAGE"
