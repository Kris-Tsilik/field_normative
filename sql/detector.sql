-- Детектор кандидат-пар позиций со случайным пересечением покрытия.
-- Выводит пары для ревизии, а не итоговое множество ошибок:
-- список шире операционного среза (см. 02-data-quality.md, кейс о покрытии).
--
-- Порог: пересечение <= 3 точек. Порог эмпирический, обоснование и статус:
-- 02-data-quality.md, кейс о покрытии.
--
-- Имена обезличены: coverage — привязки точек к позициям,
-- points — справочник точек, employees — справочник сотрудников.
--
-- Известные ограничения (см. 02-data-quality.md,
-- «Технические ограничения и риски контролей»):
--   * пары выводятся симметрично: (A, B) и (B, A) отдельными строками;
--   * ролевого фильтра нет: это широкий скрининг, в список попадают
--     и иерархические пары с малым пересечением.

WITH active_points AS (
    SELECT code
    FROM points
    WHERE status = 'Active'
),
overlap_counts AS (
    SELECT
        c1.position_code AS position_a,
        c2.position_code AS position_b,
        COUNT(DISTINCT c1.pos_code) AS overlap_points
    FROM coverage c1
    INNER JOIN active_points ap
        ON c1.pos_code = ap.code
    INNER JOIN coverage c2
        ON c1.pos_code = c2.pos_code
    WHERE c1.position_code != c2.position_code
    GROUP BY c1.position_code, c2.position_code
    HAVING overlap_points <= 3          -- порог эмпирический: кандидаты на ревизию
)
SELECT
    c1.pos_code,
    c1.position_code AS position_a,
    e1.employee_name AS name_a,
    c2.position_code AS position_b,
    e2.employee_name AS name_b,
    p.area,
    p.sales_channel
FROM coverage c1
INNER JOIN points p
    ON c1.pos_code = p.code
INNER JOIN coverage c2
    ON c1.pos_code = c2.pos_code
INNER JOIN overlap_counts oc
    ON c1.position_code = oc.position_a
   AND c2.position_code = oc.position_b
LEFT JOIN employees e1
    ON c1.position_code = e1.position_code   -- уникальность position_code предполагается
LEFT JOIN employees e2
    ON c2.position_code = e2.position_code
WHERE p.status = 'Active'
ORDER BY position_a, position_b, c1.pos_code;
