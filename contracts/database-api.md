# Database contract

This is the only interface between the database, the C++ station and the Java hub. See [ADR-0001](../docs/adr/0001-database-as-source-of-truth.md). Shared names are defined in [domain_vocabulary.json](domain_vocabulary.json).

Status: approved direction, implementation in progress. The open issues say what is still missing. Change the document first if the implementation needs something different.

## Roles

| Role | Used by | Can |
| :--- | :--- | :--- |
| `locker_owner` | Migrations and database demos | Owns all objects |
| `station_app` | C++ station | Execute station procedures, read station views |
| `hub_app` | Java hub | Execute hub procedures, read hub views |

Application roles have no direct `INSERT`, `UPDATE` or `DELETE` on tables. Procedures run as `SECURITY DEFINER` with a fixed `search_path`.

`database/security/roles.sql` applies this to every routine and view named in this document once it exists, matching by name. Procedure files do not set security options or grants themselves. After changing a procedure, reinstall with `scripts/db_reset.sh`, because `CREATE OR REPLACE` removes the security option. A routine that is not listed there cannot be called by an application.

## Station procedures

| Procedure | Input | Output | Rules |
| :--- | :--- | :--- | :--- |
| `sp_reserve_compartment` | `p_tracking_number`, `p_compartment_id`, `p_courier_id` | none | BR1, BR2, BR4 |
| `sp_deposit_parcel` | `p_tracking_number`, `p_compartment_id`, `p_courier_id`, `p_door_closed_confirmed` | `out_pin_expiry` | BR1-BR4, BR6 |
| `sp_verify_pickup_pin` | `p_tracking_number`, `p_pin` | `out_outcome`, `out_compartment_id` | BR3, BR6 |
| `sp_confirm_pickup` | `p_tracking_number`, `p_door_closed_confirmed` | none | BR6, BR8 |
| `sp_collect_returned_parcel` | `p_tracking_number`, `p_courier_id`, `p_door_closed_confirmed` | none | BR4, BR6 |
| `sp_record_door_event` | `p_compartment_id`, `p_event_type` | none | BR6 |

## Hub procedures

| Procedure | Input | Output | Rules |
| :--- | :--- | :--- | :--- |
| `sp_register_parcel` | Sender, recipient, target station, dimensions, weight, refrigeration flag | `out_tracking_number` | |
| `sp_assign_courier` | `p_tracking_number`, `p_courier_id`, `p_purpose` | none | BR4 |
| `sp_start_transit` | `p_tracking_number`, `p_courier_id` | none | BR4 |
| `sp_redirect_to_fallback` | `p_tracking_number` | `out_fallback_station_id` | BR5 |
| `sp_sweep_expired_parcels` | none | `out_expired_count` | BR7 |
| `sp_release_security_lock` | `p_tracking_number` | `out_pin_expiry` | BR3 |
| `sp_claim_notifications` | `p_batch_size` | Claimed rows with recipient name, phone and email | Outbox |
| `sp_complete_notification` | `p_notification_id` | none | Outbox |
| `sp_fail_notification` | `p_notification_id` | none | Outbox |

## Views

| View | Read by | Shows |
| :--- | :--- | :--- |
| `v_station_compartments` | Station | Compartments of a station, with tier, state and capacity taken from `compartment_tier_specs` |
| `v_station_parcels` | Station | Parcels expected at or stored in a station, without PIN data |
| `v_station_tier_capacity` | Hub | Free compartments per station and tier |
| `v_parcel_tracking` | Hub | Current status and location of parcels, without PIN data |
| `v_daily_occupancy_rate` | Hub | Occupancy per station and day |
| `v_courier_performance` | Hub | Deliveries and timing per courier |

## Shared database functions

Procedures call these instead of repeating the checks.

| Function | Result | Used by |
| :--- | :--- | :--- |
| `fn_parcel_fits_compartment(p_tracking_number, p_compartment_id)` | True or false | Procedures that search for a compartment |
| `fn_require_parcel_fits(p_tracking_number, p_compartment_id)` | Raises `LK008`, `LK001` or `LK002` | Reservation and deposit |
| `fn_require_compartment_available(p_tracking_number, p_compartment_id)` | Raises `LK001` unless the compartment is free, or reserved for this parcel, at the active target station | Reservation and deposit |
| `fn_require_courier_access(p_tracking_number, p_courier_id, p_purpose)` | Raises `LK003` or `LK004` | Every procedure a courier triggers |
| `fn_issue_pickup_pin(p_tracking_number)` | The expiry time. Revokes the active PIN, stores the new hash and writes `PIN_ISSUED` to the outbox | Deposit and release of a security lock |
| `fn_matches_pickup_pin(p_pin, p_pin_hash)` | True or false | PIN verification |
| `fn_station_distance_km(p_station_id, p_other_station_id)` | Kilometres between two stations | Redirection to a fallback station |

## Errors

Business failures use `RAISE EXCEPTION` with a code from `error_codes` in the vocabulary as the SQLSTATE. Adapters translate the code into a typed exception and never match on message text:

| Code | C++ | Java |
| :--- | :--- | :--- |
| `LK001` | `CompartmentOccupiedException` | `CompartmentUnavailableException` |
| `LK002` | `DimensionExceededException` | `ParcelDoesNotFitException` |
| `LK003`, `LK004` | `CourierAccessDeniedException` | `CourierAccessDeniedException` |
| `LK005` | `InvalidParcelTransitionException` | `InvalidParcelTransitionException` |
| `LK006` | `HardwareFaultException` | Not applicable |
| `LK007` | Not applicable | `LockerFullException` |
| `LK008` | `ParcelNotFoundException` | `ParcelNotFoundException` |
| `LK009` | Not applicable | Not applicable |

## Behaviour both sides rely on

- **Transactions.** Procedures do not commit. Every application call is its own transaction, and a raised error undoes all of it.
- **Rollback demo.** `sp_deposit_parcel` checks the door sensor after all its writes and raises `LK006` when `p_door_closed_confirmed` is not true. That undoes the parcel status, the compartment state, the courier assignment, the PIN, the notification and the audit rows. The demo scripts wrap the call in explicit `BEGIN` and `COMMIT`.
- **Deposit.** The parcel must be `IN_TRANSIT`. The compartment must be at the target station, which is active, and either `AVAILABLE` or reserved for this parcel. A successful deposit completes the active `DELIVERY` assignment.
- **Reservation.** A reserved compartment has state `RESERVED` and the parcel's `compartment_id` points to it. `sp_reserve_compartment` must set both.
- **Lock order.** Every procedure locks the compartment row first and the parcel row second, with `FOR UPDATE`.
- **Audit.** Triggers write `STATUS_CHANGED`, `COMPARTMENT_STATE_CHANGED` and `PIN_ATTEMPT_FAILED` rows, so procedures never insert them. Procedures insert only door and access events. The log is append-only: changing or deleting rows raises `LK009`.
- **Choosing a compartment.** The station picks a candidate through polymorphic `canAccommodate`, then calls `sp_reserve_compartment`. On `LK001` it tries the next candidate. This is the "receive an alternate compartment" case of BR2.
- **Fit.** BR1 is strict: a parcel whose dimension or weight exactly equals the compartment's limit is rejected, in all three languages. Dimensions are compared axis by axis, without rotating the parcel. A parcel that requires refrigeration fits only a `REFRIGERATED` compartment. Other parcels may use any compartment that fits.
- **Wrong PIN.** `sp_verify_pickup_pin` returns an outcome and does not raise. A raised error would also undo the failed attempt counter.
- **Counting attempts.** On a wrong PIN the procedure only adds one to `pickup_pins.failed_attempts`. A trigger records `PIN_ATTEMPT_FAILED` and, at three, moves the parcel to `SECURITY_LOCKED`. On a right PIN the procedure sets the counter back to zero, so only consecutive failures count. For a locked parcel it returns `SECURITY_LOCKED` without counting. It locks the compartment and the parcel before it touches the PIN.
- **PIN delivery.** The database generates the PIN and stores only its hash in `pickup_pins`. `sp_deposit_parcel` writes the PIN to `notification_outbox` in the same transaction, so a rolled-back deposit never notifies anyone. The station never sees the PIN. `sp_complete_notification` erases it from the outbox after sending.
- **One active PIN.** A parcel has at most one `ACTIVE` PIN. Releasing a security lock marks the old PIN `REVOKED` and inserts a new one.
- **Fallback distance.** Distance between stations is never stored. `fn_station_distance_km` computes it from coordinates, a trigger rejects a `station_fallbacks` pair further apart than 3 km, and `sp_redirect_to_fallback` picks the nearest pair that has a free compartment of the needed tier.
- **Claiming notifications.** `sp_claim_notifications` uses `FOR UPDATE SKIP LOCKED`, so parallel hub workers never claim the same notification at the same time. It returns rows, so it is a function and is called with `SELECT`. A claim older than five minutes is treated as abandoned and handed out again, so delivery is at least once.
- **Failed delivery.** `sp_fail_notification` puts a claimed notification back in the queue. After the fifth attempt it marks it `FAILED` and erases the PIN.

## Schema changes this contract needs

These go into issue #3:

- Add `compartment_tier_specs`, one row per tier with the maximum weight and the three dimensions. `compartments` keeps only its tier and refers to this table, so the dimensions are not repeated for every compartment (third normal form).
- Add `courier_assignments` with purpose and status, and at most one active assignment per parcel and purpose. Remove `parcels.courier_id`. BR7 needs a delivery courier and a return courier for one parcel.
- Add `station_fallbacks`, an associative table of designated station pairs. Each direction is its own row. It has no distance column, see "Fallback distance" above. BR5 needs it.
- Add `pickup_pins` with the PIN hash, a status (`ACTIVE`, `USED`, `EXPIRED`, `REVOKED`), issue and expiry time and the failed attempt counter. The PIN columns leave `parcels`.
- Add `parcel_status_transitions`, the allowed pairs of statuses as data, filled from `parcel_status_transitions` in the vocabulary.
- Add `parcels.requires_refrigeration` and `parcels.stored_at`. The C++ `Parcel` has the first and the table does not. The second is when the parcel entered its compartment, and the 72-hour sweep counts from it.
- Replace `couriers.is_on_duty` with `shift_status`, matching BR4.
- Add `RETURNED` to `parcel_status`. Without it, a returned parcel never leaves its compartment.
- Add `notification_outbox` with kind, status, attempt counter and payload.
- Turn `audit_event_log.event_type` into the enum `audit_event_type` and add `actor_role`.
- Make `CREATE TYPE` repeatable, so the schema can be reinstalled from a clean script.

## Decisions on lock and expiry

- A `SECURITY_LOCKED` parcel is returned after 72 hours like any other stored parcel. `sp_sweep_expired_parcels` covers both `STORED_IN_LOCKER` and `SECURITY_LOCKED`, counted from the moment the parcel entered its compartment.
- `sp_release_security_lock` revokes the old PIN and issues a new one with a new 72-hour window. The new PIN goes through `notification_outbox` like the first one. The new PIN starts with zero failed attempts. The return deadline is not extended.

## Open questions

1. Is `pgcrypto` hashing acceptable for BR3, which says "encrypted"? Hashing is the safer design, but the PIN sits readable in the outbox until it is sent.
2. BR8 mentions a biometric or mobile token. The contract covers only the PIN so far.
