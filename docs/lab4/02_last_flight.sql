-- Для исходных строк известен только месяц. Первое число 2000 года условное.
ALTER TABLE flight ADD COLUMN flight_date date;

UPDATE flight
SET flight_date = make_date(2000, flight_month, 1);

ALTER TABLE flight
    ALTER COLUMN flight_date SET NOT NULL,
    DROP COLUMN flight_month;

CREATE PROCEDURE last_pilot_flight(IN p_pilot_id integer, OUT result text)
LANGUAGE plpgsql
SET search_path = lab4_v15, pg_temp
AS $$
DECLARE
    pilot_surname text;
    last_date date;
    last_destination text;
    last_hours numeric;
BEGIN
    SELECT p.surname, last_flight.flight_date,
           last_flight.destination, last_flight.hours_per_departure
    INTO pilot_surname, last_date, last_destination, last_hours
    FROM pilot AS p
    LEFT JOIN LATERAL (
        SELECT f.flight_date, r.destination,
               round(f.flight_hours / f.departure_count, 2) AS hours_per_departure
        FROM flight AS f
        JOIN route AS r USING (route_id)
        WHERE f.pilot_id = p.pilot_id
        ORDER BY f.flight_date DESC, f.flight_id DESC
        LIMIT 1
    ) AS last_flight ON true
    WHERE p.pilot_id = p_pilot_id;

    IF NOT FOUND THEN
        result := format('Пилот с идентификатором %s не найден.',
                         coalesce(p_pilot_id::text, 'NULL'));
    ELSIF last_date IS NULL THEN
        result := format('Пилот %s, %s: вылетов пока нет.',
                         p_pilot_id, pilot_surname);
    ELSE
        result := format('Пилот %s, %s: дата %s, рейс «%s», часов за вылет %s.',
                         p_pilot_id, pilot_surname, to_char(last_date, 'YYYY-MM-DD'),
                         last_destination, last_hours);
    END IF;
END;
$$;
