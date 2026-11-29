#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib/database.sh"

require_docker

suffix="$(date +%H%M%S)$$"
station="TR-${suffix}"
courier="30000000-0000-0000-0000-$(printf '%012d' "$((10#${suffix} % 1000000000000))")"

sql() {
    run_psql -d "${database_name}" -qtA "$@"
}

sql >/dev/null <<SQL
INSERT INTO stations (station_id, name, address, latitude, longitude) VALUES ('${station}', 'Race', 'Race', 52.2, 21.0);
INSERT INTO compartments (compartment_id, station_id, tier)
SELECT '${station}-' || number, '${station}', 'MEDIUM' FROM generate_series(1, 3) AS number;
INSERT INTO couriers (courier_id, full_name, phone_number, shift_status) VALUES ('${courier}', 'Race', 'race-${suffix}', 'ON_DUTY');
INSERT INTO customers (full_name, phone_number, email) VALUES
('Race sender', 'race-s-${suffix}', 's-${suffix}@race.pl'),
('Race recipient', 'race-r-${suffix}', 'r-${suffix}@race.pl');
INSERT INTO parcels (tracking_number, sender_id, recipient_id, target_station_id, weight_kg, width_cm, height_cm, depth_cm)
SELECT 'RACE-' || number || '-${suffix}', sender.customer_id, recipient.customer_id, '${station}', 1, 10, 5, 10
FROM generate_series(1, 3) AS number, customers AS sender, customers AS recipient
WHERE sender.email = 's-${suffix}@race.pl' AND recipient.email = 'r-${suffix}@race.pl';
INSERT INTO courier_assignments (tracking_number, courier_id, purpose)
SELECT tracking_number, '${courier}', 'DELIVERY' FROM parcels WHERE target_station_id = '${station}';
UPDATE parcels SET status = 'ASSIGNED_TO_COURIER' WHERE target_station_id = '${station}';
UPDATE parcels SET status = 'IN_TRANSIT' WHERE target_station_id = '${station}';
SQL

deposit_call() {
    echo "CALL sp_deposit_parcel('RACE-$1-${suffix}', '${station}-$2', '${courier}', TRUE, NULL);"
}

expect_loser() {
    local case_name="$1" first_call="$2" second_call="$3" expected_code="$4"
    local signal="$((RANDOM + 1))" first_session second_output

    sql >/dev/null <<SQL &
BEGIN;
${first_call}
SELECT pg_advisory_lock(${signal});
SELECT pg_sleep(2);
COMMIT;
SQL
    first_session=$!

    second_output="$(sql 2>&1 <<SQL || true
\set VERBOSITY verbose
DO \$\$
BEGIN
    FOR attempt IN 1..400 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND objid = ${signal});
        PERFORM pg_sleep(0.05);
    END LOOP;
END
\$\$;
${second_call}
SQL
)"
    wait "${first_session}"

    if ! grep -q "${expected_code}" <<<"${second_output}"; then
        echo "FAIL ${case_name}: ${second_output}" >&2
        exit 1
    fi
    echo "pass: ${case_name}"
}

expect_loser "two parcels, one compartment" "$(deposit_call 1 1)" "$(deposit_call 2 1)" "LK001"
expect_loser "one parcel, two compartments" "$(deposit_call 3 2)" "$(deposit_call 3 3)" "LK005"
