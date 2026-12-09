-- =====================================================================
-- 01_transacciones_acid.sql
-- Entrega 3 · Transacciones en UNA sola sesión.
--   psql -d biblioteca -v ON_ERROR_STOP=0 -f transacciones/01_transacciones_acid.sql
--
-- Una transacción es un grupo de operaciones que se trata como una sola
-- unidad. Propiedades ACID:
--   A Atomicidad   : se hace todo o no se hace nada.
--   C Consistencia : al terminar se cumplen todas las restricciones
--                    (PK, FK, CHECK, disparadores).
--   I Aislamiento  : las transacciones simultáneas no se estorban
--                    (ver 02_niveles_aislamiento.sql).
--   D Durabilidad  : lo confirmado con COMMIT sobrevive a una caída del
--                    servidor (PostgreSQL lo escribe antes en el WAL).
--
-- Comandos: BEGIN (inicia), COMMIT (confirma), ROLLBACK (deshace),
--           SAVEPOINT x / ROLLBACK TO SAVEPOINT x (deshace solo una parte).
-- En psql, cada sentencia suelta es su propia transacción (autocommit).
-- Este script termina siempre en ROLLBACK: no cambia los datos.
-- =====================================================================

\echo '--- Nivel de aislamiento por defecto de PostgreSQL'
SHOW default_transaction_isolation;                     -- read committed


-- ---------------------------------------------------------------------
\echo '--- A. ATOMICIDAD: préstamo + error en la misma transacción = nada se guarda'
-- ---------------------------------------------------------------------
SELECT COUNT(*) AS prestamos_antes FROM prestamos;      -- 22

BEGIN;
    CALL sp_registrar_prestamo(2, 3, 1, NULL, '2026-10-28');   -- se ejecuta bien
    -- Error a propósito: el ejemplar 9 del libro 2 no existe (FK).
    INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                           fecha_prestamo, fecha_devolucion_esperada)
    VALUES (2, 9, 3, 1, '2026-10-28', '2026-11-12');
    -- Desde aquí la transacción quedó ABORTADA: cualquier sentencia da
    -- "current transaction is aborted, commands ignored until end of
    -- transaction block". La única salida es ROLLBACK.
    SELECT 1;
ROLLBACK;

SELECT COUNT(*) AS prestamos_despues FROM prestamos;    -- 22: el préstamo
SELECT estado FROM ejemplares                           -- que sí funcionó
WHERE id_libro = 2 AND num_ejemplar = 1;                -- también se deshizo
                                                        -- (sigue 'disponible')


-- ---------------------------------------------------------------------
\echo '--- B. SAVEPOINT: deshacer solo una parte'
-- ---------------------------------------------------------------------
BEGIN;
    CALL sp_registrar_prestamo(2, 3, 1, NULL, '2026-10-28');   -- paso 1: queda
    SAVEPOINT antes_del_segundo;
    CALL sp_registrar_prestamo(5, 3, 1, NULL, '2026-10-28');   -- paso 2: falla
                                                               -- (libro 5 sin ejemplares)
    ROLLBACK TO SAVEPOINT antes_del_segundo;                   -- vuelve al punto
    CALL sp_registrar_prestamo(3, 3, 1, NULL, '2026-10-28');   -- paso 3: queda

    SELECT id_prestamo, id_libro, id_socio
    FROM prestamos WHERE id_socio = 3 AND fecha_devolucion_real IS NULL;
                                                        -- 2 préstamos: libros 2 y 3
ROLLBACK;   -- en un caso real aquí iría COMMIT
-- Nota: los id_prestamo "saltan" (23, 25, 26...) porque las secuencias
-- (SERIAL) NO se deshacen con ROLLBACK: así dos sesiones nunca reciben
-- el mismo número. Es normal y no afecta la integridad.


-- ---------------------------------------------------------------------
\echo '--- C. CONSISTENCIA: el estado del ejemplar acompaña al préstamo dentro de la transacción'
-- ---------------------------------------------------------------------
BEGIN;
    CALL sp_registrar_prestamo(7, 5, 2, NULL, '2026-10-28');
    -- Dentro de la transacción ya se ven los dos cambios (préstamo y
    -- ejemplar 'prestado'); otra sesión todavía NO los ve hasta el COMMIT.
    SELECT p.id_prestamo, e.estado
    FROM prestamos p
    JOIN ejemplares e ON e.id_libro = p.id_libro AND e.num_ejemplar = p.num_ejemplar
    WHERE p.id_socio = 5 AND p.fecha_devolucion_real IS NULL;
ROLLBACK;


-- ---------------------------------------------------------------------
\echo '--- D. Elegir el nivel de aislamiento de una transacción'
-- ---------------------------------------------------------------------
BEGIN ISOLATION LEVEL SERIALIZABLE;
    SHOW transaction_isolation;                         -- serializable
ROLLBACK;

BEGIN;
    SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;    -- debe ser lo primero
    SHOW transaction_isolation;                         -- repeatable read
ROLLBACK;

\echo '--- Fin: todo terminó en ROLLBACK, la base está igual que al principio'
