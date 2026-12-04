-- Операционный фильтр выгрузки покрытия для расчёта нормативов.
-- Правило: пересечение 1-2 точки — связка исключается из покрытия;
-- 3 и более — держится как реальная подчинённость.
-- Порог эмпирический, обоснование: 02-data-quality.md, кейс о покрытии.
--
-- Имена обезличены: coverage — привязки точек к позициям,
-- points — справочник точек, employees — справочник сотрудников
-- (supervisor_code — код позиции руководителя уровня SPV).
--
-- Известные ограничения (см. 02-data-quality.md,
-- «Технические ограничения и риски контролей»):
--   * COUNT(DISTINCT ...) OVER (...) на части версий ClickHouse считает
--     дубликаты: сверяй агрегаты с GROUP BY-альтернативой;
--   * уникальность employees по position_code предполагается,
--     дедупликации перед LEFT JOIN нет;
--   * SPV берётся из иерархии сотрудников, а в детекторе — из покрытия:
--     два источника могут расходиться не из-за порога.

WITH coverage_stats AS (
    -- Пары «SPV — агентский супервайзер» с пересечением >= 3 точек:
    -- реальная подчинённость, не срезается.
    SELECT
        e.supervisor_code  AS spv_code,
        c2.position_code   AS aspv_code,
        COUNT(DISTINCT c1.pos_code) AS overlap_points
    FROM employees e
    INNER JOIN coverage c1
        ON e.position_code = c1.position_code
    INNER JOIN coverage c2
        ON c1.pos_code = c2.pos_code
    INNER JOIN points p
        ON c1.pos_code = p.code
    WHERE e.role_group = 'field_executive'
      AND c2.job_function_name IN ('agency_supervisor')
      AND c1.position_code != c2.position_code
      AND p.status = 'Active'
    GROUP BY e.supervisor_code, c2.position_code
    HAVING COUNT(DISTINCT c1.pos_code) >= 3   -- 3 и более: держать
)
SELECT
    e.supervisor_code AS spv_code,
    c2.position_code  AS aspv_code,
    COUNT(DISTINCT c1.pos_code) OVER (PARTITION BY e.supervisor_code) AS points_per_spv,
    CASE
        WHEN c2.position_code IS NOT NULL
        THEN COUNT(DISTINCT c1.pos_code) OVER (PARTITION BY c2.position_code)
    END AS points_per_aspv,
    COUNT(DISTINCT CASE WHEN c2.employee_name <> '' THEN c2.employee_name END)
        OVER (PARTITION BY e.supervisor_code) AS aspv_per_spv
FROM employees e
INNER JOIN coverage c1
    ON e.position_code = c1.position_code
LEFT JOIN (
    SELECT pos_code, position_code, employee_name
    FROM coverage
    WHERE job_function_name IN ('agency_supervisor')
) c2
    ON c1.pos_code = c2.pos_code
LEFT JOIN points p
    ON c1.pos_code = p.code
LEFT JOIN coverage_stats cs
    ON e.supervisor_code = cs.spv_code
   AND c2.position_code  = cs.aspv_code
WHERE e.role_group = 'field_executive'
  AND p.status = 'Active'
  -- Тело фильтра: отбрасываются строки, где к точке прикреплён агентский
  -- супервайзер, а пара не попала в coverage_stats (пересечение 1-2 точки).
  -- Точка со случайным пересечением исключается из выгрузки целиком,
  -- включая ссылки подчинённых уровней: это текущее поведение фильтра.
  AND (cs.spv_code IS NOT NULL OR c2.position_code IS NULL);
