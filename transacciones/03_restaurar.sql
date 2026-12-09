-- =====================================================================
-- 03_restaurar.sql
-- Deja préstamos, ejemplares y reservas como los carga la semilla, por
-- si una demostración de 02_niveles_aislamiento.sql se confirmó (COMMIT)
-- o quedó a medias.
--   psql -d biblioteca -f transacciones/03_restaurar.sql
--
-- No toca multas: el disparador T5 no deja borrarlas. Si se generaron
-- multas nuevas, lo más rápido es reconstruir la base completa
-- (ver README: "Cómo construir la base desde cero").
-- =====================================================================

BEGIN;

-- Préstamos creados durante las demos (la semilla llega hasta el 22),
-- solo si no tienen multas.
DELETE FROM prestamos p
WHERE p.id_prestamo > 22
  AND NOT EXISTS (SELECT 1 FROM multas m WHERE m.id_prestamo = p.id_prestamo);

-- Préstamos de la semilla que se hayan devuelto en una demo.
UPDATE prestamos SET fecha_devolucion_real = NULL
WHERE id_prestamo BETWEEN 15 AND 20
  AND fecha_devolucion_real IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM multas m WHERE m.id_prestamo = prestamos.id_prestamo);

-- Ejemplares agregados en las demos.
DELETE FROM ejemplares e
WHERE (e.id_libro, e.num_ejemplar) NOT IN (
        (1,1),(1,2),(1,3),(2,1),(2,2),(3,1),(4,1),(5,1),(5,2),
        (5,3),(6,1),(6,2),(7,1),(8,1),(8,2),(9,1),(10,1),(10,2))
  AND NOT EXISTS (SELECT 1 FROM prestamos p
                  WHERE p.id_libro = e.id_libro AND p.num_ejemplar = e.num_ejemplar);

-- Estado de cada ejemplar según la semilla.
UPDATE ejemplares e SET estado = s.estado
FROM (VALUES (1,1,'prestado'),  (1,2,'disponible'), (1,3,'baja'),
             (2,1,'disponible'),(2,2,'disponible'),
             (3,1,'disponible'),
             (4,1,'prestado'),
             (5,1,'prestado'),  (5,2,'prestado'),   (5,3,'reparacion'),
             (6,1,'disponible'),(6,2,'prestado'),
             (7,1,'disponible'),
             (8,1,'prestado'),  (8,2,'disponible'),
             (9,1,'disponible'),
             (10,1,'disponible'),(10,2,'reparacion'))
     AS s(id_libro, num_ejemplar, estado)
WHERE e.id_libro = s.id_libro AND e.num_ejemplar = s.num_ejemplar
  AND e.estado <> s.estado;

-- Reservas: se borran las nuevas y se restituye el estado de las 6 de la semilla.
DELETE FROM reservas WHERE id_reserva > 6;
UPDATE reservas r SET estado = s.estado
FROM (VALUES (1,'completada'),(2,'cancelada'),(3,'pendiente'),
             (4,'pendiente'), (5,'pendiente'),(6,'pendiente'))
     AS s(id_reserva, estado)
WHERE r.id_reserva = s.id_reserva AND r.estado <> s.estado;

COMMIT;

SELECT (SELECT COUNT(*) FROM prestamos)  AS prestamos,   -- 22
       (SELECT COUNT(*) FROM ejemplares) AS ejemplares,  -- 18
       (SELECT COUNT(*) FROM reservas)   AS reservas;    -- 6
