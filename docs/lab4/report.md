# Лабораторная работа № 4. Хранимые процедуры

**Вариант 15 · Степан Кельзин · дисциплина «Управление данными»**

## Исходные данные

Загружены 5 пилотов, 6 штурманов, 7 рейсов и 17 записей о полётах из [лабораторной № 3](../lab3/02_seed.sql). Схема `lab4_v15` создаётся при [установке](README.md). Для проверки отдельных ветвей добавляются учебные записи в транзакции с откатом. Скриншоты сделаны по фактическому выводу `psql` из [сценария примеров](examples.psql).

В приложении к лабораторной № 3 для каждой записи известен месяц полёта. В колонке типа `date` исходный месяц представлен первым числом условного 2000 года. Например, `2000-12-01` означает декабрь. При добавлении новых полётов можно указать полную дату. Коэффициенты сложности взяты из лабораторной № 3, где они рассчитаны по формуле `1 + (время рейса − 1) × 0,1`.

## 1. Последний вылет пилота

**Задание.** Реализовать хранимую процедуру, возвращающую текстовую строку с идентификатором, фамилией, датой, рейсом и числом часов за последний вылет пилота. Обработать ситуацию, когда пилот ещё не летал.

Процедура возвращает строку через параметр `OUT result`. Полёты пилота упорядочены по дате и номеру записи в обратном порядке. Например, у Ляпина две декабрьские записи, из которых выбирается № 12516. В исходнике указаны суммарные часы за несколько вылетов по одному рейсу, поэтому длительность одного вылета вычисляется как сумма часов записи, делённая на число вылетов. Для № 12516 это 16 ÷ 4 = 4 часа.

```sql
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
```

- Пилот 1 существует и летал. Возвращаются фамилия Ляпин, условная дата за декабрь, рейс «Хабаровск» и 4 часа за вылет.
- Пилот 6 существует и ещё не летал. Возвращаются идентификатор, фамилия Орлов и соответствующее сообщение.
- Пилота 999 нет. Возвращается сообщение об отсутствии пилота.

![Текст процедуры и результаты трёх вызовов CALL](results/01-last-flight.png)

## 2. Проверка допуска пилота

**Задание.** Добавить поле разряда лётчика и таблицу соответствия разрядов и коэффициентов сложности полётов. При вводе полёта проверять допуск пилота.

Учебная шкала допусков задаёт максимальную сложность для каждого разряда. Для разрядов 1, 2 и 3 пределы равны 1,100, 1,200 и 1,300 соответственно. Разряды исходных пилотов назначены так, чтобы покрыть уже выполненные ими рейсы. Пилот допускается при сложности рейса меньше или равной пределу. Проверка срабатывает также при изменении пилота или рейса в существующей записи.

```sql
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
```

Святов с разрядом 1 допускается к рейсу № 1 со сложностью 1,000 и к рейсу № 3 на границе допуска 1,100.

![Допуск при сложности ниже порога и на его границе](results/02-allowed.png)

Рейс № 4 со сложностью 1,300 отклоняется для пилота с разрядом 1. Отдельно проверены отсутствующий пилот и отсутствующий рейс. Все три попытки завершились ошибкой, число сохранённых записей равно нулю.

![Запрет полёта при превышении порога и отсутствующих ссылках](results/02-rejected.png)

## 3. Заполнение числа часов

**Задание.** Создать триггер, который при вводе строки в таблицу полётов вычисляет число часов, если оно не указано.

Триггер `BEFORE INSERT` при `NULL` умножает длительность одного вылета по рейсу на число вылетов. Здесь хранятся фактические часы. Коэффициент сложности применяется в представлении из пункта 4.

```sql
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
```

Если столбец пропущен, три вылета по четыре часа дают 12. При явно переданном `NULL` два вылета по три часа дают 6. Явно переданные 7,5 часа сохраняются.

![Часы при пропущенном столбце, NULL и явном значении](results/03-hours.png)

Явно переданный ноль отклоняется ограничением таблицы. Запись после ошибки отсутствует.

![Отклонение нулевого числа часов](results/03-rejected.png)

## 4. Представление с редактируемыми лимитами и пересчётом часов

**Задание.** Создать представление с номером записи, датой, фамилиями пилота и штурмана, лимитами часов, коэффициентом сложности, числом вылетов и числом часов. Обеспечить изменение лимита часов и пересчёт суммы часов.

В задании формула связи часов с лимитами не указана. Для этой работы учитываемые часы каждой записи равны минимуму из трёх величин.

```text
учитываемые часы = min(фактические часы × сложность, лимит пилота, лимит штурмана)
```

Произведение округляется до сотых. Сумма по нескольким полётам вычисляется через `SUM(total_hours)`. При обновлении лимита триггер `INSTEAD OF UPDATE` записывает его в таблицу сотрудника. Представление пересчитывает учитываемые часы во всех записях этого сотрудника при следующем чтении. `UPDATE … RETURNING` показывает результат для обновлённой строки сразу. Фактические часы полёта хранятся отдельно в `flight.flight_hours`.

```sql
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
```

Исходно у записи № 12500 учитывается 12 × 1,3 = 15,60 часа. Сумма по всем записям Ляпина равна 104,00.

![Все столбцы представления и исходная сумма часов](results/04-read.png)

При снижении лимита пилота до 10 часы записи № 12500 меняются с 15,60 до 10,00, а сумма по Ляпину снижается до 71,60. Запись № 12501 остаётся на 8,80, поскольку её расчёт уже ниже лимита.

![Пересчёт часов после изменения лимита пилота](results/04-pilot-limit.png)

При снижении лимита штурмана до 8 записи с Сидельниковым ограничиваются 8,00 часа. Сумма по Ляпину снижается до 66,80.

![Пересчёт часов после изменения лимита штурмана](results/04-navigator-limit.png)

Одним запросом можно изменить оба лимита. После повышения до 30 и 40 сумма возвращается к 104,00. В таблице полётов у записи № 12500 по-прежнему хранится 12 фактических часов.

![Изменение обоих лимитов, проверка базовых таблиц и итоговой суммы](results/04-both-limits.png)

Нулевой лимит, `NULL` и прямая запись в вычисляемое поле отклоняются. После ошибки при изменении сразу двух лимитов оба сохраняют прежние значения.

![Отклонённые обновления и проверка прежних значений](results/04-rejected.png)

Обновление на уже установленное значение возвращает ту же сумму часов. Для отсутствующего номера записи команда возвращает `UPDATE 0`.

![Повтор значения лимита и обновление отсутствующей записи](results/04-no-change.png)
