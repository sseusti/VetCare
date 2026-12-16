CREATE FUNCTION fill_flight_hours() RETURNS trigger
LANGUAGE plpgsql
SET search_path = lab4_v15, pg_temp
AS $$
BEGIN
    SELECT NEW.departure_count * duration_hours INTO NEW.flight_hours
    FROM route
    WHERE route_id = NEW.route_id;

    RETURN NEW;
END;
$$;

CREATE TRIGGER fill_flight_hours
BEFORE INSERT ON flight
FOR EACH ROW
WHEN (NEW.flight_hours IS NULL)
EXECUTE FUNCTION fill_flight_hours();
