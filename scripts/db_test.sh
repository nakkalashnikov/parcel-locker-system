#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/database.sh"

require_docker

tests_directory="${database_directory}/tests"

for test_file in "${tests_directory}"/*_test.sql; do
    echo "== $(basename "${test_file}")"
    cat "${tests_directory}/helpers.sql" "${test_file}" "${tests_directory}/footer.sql" |
        run_psql -d "${database_name}" -q -o /dev/null
done

for test_script in "${tests_directory}"/*_test.sh; do
    echo "== $(basename "${test_script}")"
    bash "${test_script}"
done

echo "All database tests passed"
