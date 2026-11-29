# Database rules

PostgreSQL 15+. The global rules in the [root AGENTS.md](../AGENTS.md) apply. This subsystem implements the [database contract](../contracts/database-api.md).

## Target layout

```text
database/
├── install_order.txt
├── schema.sql
├── seed_data.sql
├── rules/           triggers and constraints for BR1-BR8
├── transactions/    sp_deposit_parcel, commit demo, rollback demo
├── procedures/      the remaining contract procedures
├── concurrency/     session1.sql, session2.sql
├── analytics/       views, indexes, EXPLAIN ANALYZE evidence
├── security/        roles and grants
└── tests/           automated tests, run by scripts/db_test.sh
```

## Tests

- `*_test.sql` files hold only cases. The runner wraps each in `helpers.sql` and `footer.sql`, inside a transaction that is rolled back.
- Tests create their own stations, couriers and parcels, so changes to the seed data do not break them.
- Behaviour that needs two sessions goes into a `*_test.sh` script and synchronises with a lock, not with a delay.
- Run `scripts/db_reset.sh` before `scripts/db_test.sh`.

## Style

- SQL keywords in UPPERCASE, identifiers in `snake_case`.
- Schema in 3NF, with primary keys, foreign keys, check and unique constraints.
- Procedures are named `sp_<verb>_<noun>` and views `v_<subject>`.
- Shared functions are named `fn_<verb>_<noun>`. A `fn_require_...` function raises an `LK` code instead of returning false.
- Parameters start with `p_`, output parameters with `out_`, local variables with `v_`.

## Behaviour

- Lock contested rows with `SELECT ... FOR UPDATE` before reading their state.
- Lock in this order to prevent deadlocks: compartment, then parcel.
- Report business failures with `RAISE EXCEPTION` and an `LK` error code from the vocabulary.
- An outcome that must survive the call is a return value, not an exception. An exception would roll back the failed PIN counter.
- Procedures do not issue `COMMIT`. The caller owns the transaction boundary.
- Every status change and access attempt writes to `audit_event_log`, which is append-only. Triggers record status changes, compartment state changes and failed PIN attempts. Procedures record only door and access events.
- Follow `transactions/deposit_transaction.sql` when writing a procedure: lock, check, change, record.
- Procedure files contain no `GRANT` or `SECURITY DEFINER`. `security/roles.sql` applies them to the routines named in the contract. A new routine for an application is added to the contract and to that file together.
- Scripts are repeatable from an empty database.
- `install_order.txt` lists, in order, the files that `scripts/db_reset.sh` installs. A line may be a glob. Demo and test scripts stay out of it and are run by hand.
