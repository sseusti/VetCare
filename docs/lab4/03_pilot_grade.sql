CREATE TABLE pilot_grade (
    grade smallint PRIMARY KEY CHECK (grade > 0),
    max_difficulty numeric(6, 3) NOT NULL CHECK (max_difficulty > 0)
);

INSERT INTO pilot_grade (grade, max_difficulty)
VALUES (1, 1.1), (2, 1.2), (3, 1.3);

ALTER TABLE pilot ADD COLUMN grade smallint REFERENCES pilot_grade (grade);

UPDATE pilot
SET grade = CASE pilot_id
    WHEN 3 THEN 2
    WHEN 4 THEN 1
    ELSE 3
END;

ALTER TABLE pilot ALTER COLUMN grade SET NOT NULL;

CREATE FUNCTION check_flight_pilot() RETURNS trigger
LANGUAGE plpgsql
SET search_path = lab4_v15, pg_temp
AS $$
DECLARE
    pilot_grade_number smallint;
    allowed_difficulty numeric;
    route_difficulty numeric;
BEGIN
    SELECT p.grade, g.max_difficulty
    INTO pilot_grade_number, allowed_difficulty
    FROM pilot AS p
    JOIN pilot_grade AS g USING (grade)
    WHERE p.pilot_id = NEW.pilot_id
    FOR SHARE OF p, g;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Пилот % не найден.', NEW.pilot_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    SELECT difficulty_factor INTO route_difficulty
    FROM route
    WHERE route_id = NEW.route_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Рейс % не найден.', NEW.route_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF route_difficulty > allowed_difficulty THEN
        RAISE EXCEPTION 'Пилот % (разряд %) не допущен к рейсу %: сложность %, максимум %.',
                        NEW.pilot_id, pilot_grade_number, NEW.route_id,
                        route_difficulty, allowed_difficulty
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER check_flight_pilot
BEFORE INSERT OR UPDATE OF pilot_id, route_id ON flight
FOR EACH ROW EXECUTE FUNCTION check_flight_pilot();
