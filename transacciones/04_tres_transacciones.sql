-- =====================================================================
-- 04_tres_transacciones.sql
-- Entrega 3 · Guion con TRES transacciones (las que pide la rúbrica):
--   T1  una que se CONFIRMA con COMMIT
--   T2  una que se DESHACE con ROLLBACK (y qué pasa si una sentencia falla)
--   T3  una con ROLLBACK TO SAVEPOINT que confirma solo una parte
--
--   psql -d biblioteca -v ON_ERROR_STOP=0 -f transacciones/04_tres_transacciones.sql
--
-- OJO: este guion SÍ cambia los datos (T1 y T3 hacen COMMIT). Por eso va
-- de ÚLTIMO en el orden del README. Para repetirlo, primero se ejecuta
-- transacciones/03_restaurar.sql, que deja los préstamos y ejemplares
-- como en la semilla.
-- Fecha de referencia de los datos: 28 de octubre de 2026.
-- =====================================================================

\echo '--- Antes: préstamos registrados (la semilla trae 22)'
SELECT COUNT(*) AS prestamos FROM prestamos;


-- =====================================================================
\echo '=== T1: se CONFIRMA. Daniela (socio 5) se lleva "Sistemas operativos modernos" (libro 9)'
-- =====================================================================
BEGIN;
    CALL sp_registrar_prestamo(9, 5, 2, NULL, '2026-10-28');
COMMIT;
-- QUÉ QUEDA: el préstamo de Daniela, el ejemplar 1 del libro 9 en
-- estado 'prestado' (lo cambió el disparador T2) y su fila en la
-- bitácora (T6). Después del COMMIT ya no se puede deshacer y lo ven
-- todas las sesiones.


-- =====================================================================
\echo '=== T2: se DESHACE. Ricardo (socio 8) pide "Delirio" (libro 7) y después falla una sentencia'
-- =====================================================================
BEGIN;
    CALL sp_registrar_prestamo(7, 8, 1, NULL, '2026-10-28');   -- funciona

    -- Esta sentencia FALLA: el libro 999 no existe (RAISE EXCEPTION).
    CALL sp_registrar_prestamo(999, 8, 1, NULL, '2026-10-28');

    -- Desde el error, la transacción quedó ABORTADA. Cualquier sentencia
    -- responde: "current transaction is aborted, commands ignored until
    -- end of transaction block". Ni siquiera un SELECT se ejecuta:
    SELECT COUNT(*) FROM prestamos;
ROLLBACK;
-- QUÉ QUEDA: nada. También se deshace el préstamo del libro 7, que sí
-- había funcionado: atomicidad, todo o nada. Si en vez de ROLLBACK se
-- escribe COMMIT, PostgreSQL responde ROLLBACK, porque una transacción
-- abortada ya no se puede confirmar.


-- =====================================================================
\echo '=== T3: ROLLBACK TO SAVEPOINT. Hernán (socio 10) pide tres libros; uno falla y se confirman los otros dos'
-- =====================================================================
BEGIN;
    CALL sp_registrar_prestamo(6, 10, 3, NULL, '2026-10-28');   -- libro 6: funciona

    SAVEPOINT antes_del_libro_4;
    CALL sp_registrar_prestamo(4, 10, 3, NULL, '2026-10-28');   -- libro 4: FALLA,
                                                                -- su único ejemplar está prestado
    ROLLBACK TO SAVEPOINT antes_del_libro_4;                    -- se deshace SOLO desde el savepoint
                                                                -- y la transacción vuelve a funcionar
    CALL sp_registrar_prestamo(10, 10, 3, NULL, '2026-10-28');  -- libro 10: funciona
COMMIT;
-- QUÉ QUEDA: los préstamos de los libros 6 y 10 para Hernán. Lo hecho
-- antes del SAVEPOINT se conserva, el intento del libro 4 no deja rastro
-- y, gracias al ROLLBACK TO SAVEPOINT, el COMMIT final sí confirma.


-- =====================================================================
\echo '--- Después: lo que quedó de las tres transacciones'
-- =====================================================================
SELECT p.id_prestamo, s.nombre AS socio, l.titulo, e.estado AS estado_ejemplar
FROM prestamos p
JOIN socios s     ON s.id_socio = p.id_socio
JOIN libros l     ON l.id_libro = p.id_libro
JOIN ejemplares e ON e.id_libro = p.id_libro AND e.num_ejemplar = p.num_ejemplar
WHERE p.fecha_prestamo = '2026-10-28'
  AND p.id_socio IN (5, 8, 10)
ORDER BY p.id_prestamo;
-- 3 filas: Daniela (libro 9) de T1 y Hernán (libros 6 y 10) de T3.
-- Ninguna de Ricardo (T2). Los id_prestamo saltan números porque las
-- secuencias no se devuelven con ROLLBACK; es normal.

SELECT COUNT(*) AS prestamos FROM prestamos;            -- 25 = 22 + 1 + 2
