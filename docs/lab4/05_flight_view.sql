CREATE VIEW flight_register AS
SELECT f.flight_id, f.flight_date,
       p.surname AS pilot_surname, n.surname AS navigator_surname,
       p.hour_limit AS pilot_hour_limit, n.hour_limit AS navigator_hour_limit,
       r.difficulty_factor, f.departure_count,
       least(round(f.flight_hours * r.difficulty_factor, 2),
             p.hour_limit, n.hour_limit) AS total_hours
FROM flight AS f
JOIN pilot AS p USING (pilot_id)
JOIN navigator AS n USING (navigator_id)
JOIN route AS r USING (route_id);

CREATE FUNCTION update_flight_register_limits() RETURNS trigger
LANGUAGE plpgsql
SET search_path = lab4_v15, pg_temp
AS $$
DECLARE
    crew record;
BEGIN
    IF ROW(NEW.flight_id, NEW.flight_date, NEW.pilot_surname, NEW.navigator_surname,
           NEW.difficulty_factor, NEW.departure_count, NEW.total_hours)
       IS DISTINCT FROM
       ROW(OLD.flight_id, OLD.flight_date, OLD.pilot_surname, OLD.navigator_surname,
           OLD.difficulty_factor, OLD.departure_count, OLD.total_hours) THEN
        RAISE EXCEPTION 'Через представление можно изменять только лимиты часов.'
            USING ERRCODE = 'feature_not_supported';
    END IF;

    SELECT pilot_id, navigator_id INTO STRICT crew
    FROM flight
    WHERE flight_id = OLD.flight_id
    FOR SHARE;

    IF NEW.pilot_hour_limit IS DISTINCT FROM OLD.pilot_hour_limit THEN
        UPDATE pilot SET hour_limit = NEW.pilot_hour_limit
        WHERE pilot_id = crew.pilot_id
          AND hour_limit IN (OLD.pilot_hour_limit, NEW.pilot_hour_limit);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Лимит пилота уже изменился.'
                USING ERRCODE = 'serialization_failure';
        END IF;
    END IF;

    IF NEW.navigator_hour_limit IS DISTINCT FROM OLD.navigator_hour_limit THEN
        UPDATE navigator SET hour_limit = NEW.navigator_hour_limit
        WHERE navigator_id = crew.navigator_id
          AND hour_limit IN (OLD.navigator_hour_limit, NEW.navigator_hour_limit);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Лимит штурмана уже изменился.'
                USING ERRCODE = 'serialization_failure';
        END IF;
    END IF;

    SELECT * INTO NEW FROM flight_register WHERE flight_id = OLD.flight_id;
    RETURN NEW;
END;
$$;

CREATE TRIGGER update_flight_register_limits
INSTEAD OF UPDATE ON flight_register
FOR EACH ROW EXECUTE FUNCTION update_flight_register_limits();
