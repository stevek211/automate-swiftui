#!/bin/zsh
# Uploads the lookup program to Railway. Copies only the files it needs, so keys and downloads can't go along.
set -e; cd "$(dirname "$0")"; D=$(mktemp -d)
cp Dockerfile .dockerignore requirements.txt brands.json alerts.py common.py columns.py build_guides.py check_schedule.py find_guide.py find_schedule.py find_unofficial.py read_guide.py read_items.py lookup_service.py "$D"
cd "$D"; ls -A
railway up --ci --path-as-root . -p 48822067-d0ef-4cdd-950c-666fa7ba65ee -e production -s car-lookups
rm -rf "$D"
