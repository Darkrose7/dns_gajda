#!/usr/bin/env bash
set -euo pipefail
: "${OBRAZ:?Missing OBRAZ}"
: "${TAG:?Missing TAG}"
: "${DNS_IP:?Missing environment variable DNS_IP}"
[[ "$TAG" =~ ^b[0-9]+-[0-9a-f]{7}$ ]] || { echo "Invalid unique tag: $TAG"; exit 1; }
export OBRAZ TAG DNS_IP
docker compose pull
docker compose up -d --force-recreate
bash .github/workflows/scripts/test-dns.sh
