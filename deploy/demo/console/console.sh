#!/usr/bin/env bash
# docker compose for the console, with the demonstration's .env:
#
#   deploy/demo/console/console.sh up -d --build
#   deploy/demo/console/console.sh logs -f console
#   deploy/demo/console/console.sh down
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec docker compose --project-directory "$HERE" --env-file "$HERE/../.env" -f "$HERE/compose.yml" "$@"
