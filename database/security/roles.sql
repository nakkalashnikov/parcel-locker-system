DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'station_app') THEN
        CREATE ROLE station_app LOGIN PASSWORD 'station_app_dev_password';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hub_app') THEN
        CREATE ROLE hub_app LOGIN PASSWORD 'hub_app_dev_password';
    END IF;
END
$$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, station_app, hub_app;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, station_app, hub_app;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA public FROM PUBLIC, station_app, hub_app;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON ROUTINES FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO station_app, hub_app;

DO $$
DECLARE
    v_grant   RECORD;
    v_routine REGPROCEDURE;
BEGIN
    FOR v_grant IN
        SELECT role_name, routine_name
        FROM (VALUES
            ('station_app', 'sp_reserve_compartment'),
            ('station_app', 'sp_deposit_parcel'),
            ('station_app', 'sp_verify_pickup_pin'),
            ('station_app', 'sp_confirm_pickup'),
            ('station_app', 'sp_collect_returned_parcel'),
            ('station_app', 'sp_record_door_event'),
            ('hub_app', 'sp_register_parcel'),
            ('hub_app', 'sp_assign_courier'),
            ('hub_app', 'sp_start_transit'),
            ('hub_app', 'sp_redirect_to_fallback'),
            ('hub_app', 'sp_sweep_expired_parcels'),
            ('hub_app', 'sp_release_security_lock'),
            ('hub_app', 'sp_claim_notifications'),
            ('hub_app', 'sp_complete_notification'),
            ('hub_app', 'sp_fail_notification')
        ) AS routine_grants (role_name, routine_name)
    LOOP
        FOR v_routine IN
            SELECT oid::REGPROCEDURE
            FROM pg_proc
            WHERE pronamespace = 'public'::REGNAMESPACE AND proname = v_grant.routine_name
        LOOP
            EXECUTE format('ALTER ROUTINE %s SECURITY DEFINER SET search_path = public, pg_temp', v_routine);
            EXECUTE format('GRANT EXECUTE ON ROUTINE %s TO %I', v_routine, v_grant.role_name);
        END LOOP;
    END LOOP;
END
$$;

DO $$
DECLARE
    v_grant RECORD;
BEGIN
    FOR v_grant IN
        SELECT role_name, view_name
        FROM (VALUES
            ('station_app', 'v_station_compartments'),
            ('station_app', 'v_station_parcels'),
            ('hub_app', 'v_station_tier_capacity'),
            ('hub_app', 'v_parcel_tracking'),
            ('hub_app', 'v_daily_occupancy_rate'),
            ('hub_app', 'v_courier_performance')
        ) AS view_grants (role_name, view_name)
        JOIN pg_views ON pg_views.schemaname = 'public' AND pg_views.viewname = view_grants.view_name
    LOOP
        EXECUTE format('GRANT SELECT ON %I TO %I', v_grant.view_name, v_grant.role_name);
    END LOOP;
END
$$;
