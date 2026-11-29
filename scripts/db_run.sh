#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/database.sh"

if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
    echo "Usage: scripts/db_run.sh <file.sql>" >&2
    exit 1
fi

require_docker
run_psql -d "${database_name}" <"$1"
