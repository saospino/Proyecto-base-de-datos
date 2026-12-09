-- =====================================================================
-- 02_niveles_aislamiento.sql
-- Entrega 3 · Niveles de aislamiento con DOS sesiones simultáneas.
--
-- CÓMO SE USA: este archivo NO se ejecuta de una sola vez. Se abren dos
-- ventanas de psql (o dos pestañas "Query Tool" en pgAdmin) conectadas a
-- la base biblioteca, una se llama SESIÓN A y la otra SESIÓN B, y se
-- copian los pasos en el orden indicado (A1, B1, A2...).
-- Los resultados que aparecen en los comentarios se comprobaron en
-- PostgreSQL 16 con los datos de la semilla.
-- Si algo queda a medias, transacciones/03_restaurar.sql deja los datos
-- como estaban.
--
-- Anomalías y niveles (estándar SQL vs. PostgreSQL):
--
--   Anomalía               | READ UNCOMMITTED | READ COMMITTED | REPEATABLE READ | SERIALIZABLE
--   -----------------------+------------------+----------------+-----------------+-------------
--   Lectura sucia          | posible*         | no             | no              | no
--   Lectura no repetible   | posible          | POSIBLE        | no              | no
--   Lectura fantasma       | posible          | POSIBLE        | no**            | no
--   Anomalía de serialización (write skew) | posible | POSIBLE  | POSIBLE         | no
--
--   *  En PostgreSQL READ UNCOMMITTED se comporta como READ COMMITTED:
--      nunca hay lecturas sucias.
--   ** El estándar permite fantasmas en REPEATABLE READ; PostgreSQL no,
--      porque trabaja con una "foto" (snapshot) fija de los datos (MVCC).
--
-- Nivel por defecto en PostgreSQL: READ COMMITTED.
-- =====================================================================


-- #####################################################################
-- DEMO 1. LECTURA SUCIA (no ocurre en PostgreSQL)
-- Una transacción lee datos que otra todavía no ha confirmado.
-- #####################################################################

-- A1 ------------------------------------------------------------------
BEGIN;
UPDATE ejemplares SET estado = 'reparacion'
WHERE id_libro = 2 AND num_ejemplar = 1;           -- todavía SIN commit

-- B1 ------------------------------------------------------------------
BEGIN ISOLATION LEVEL READ UNCOMMITTED;
SELECT estado FROM ejemplares
WHERE id_libro = 2 AND num_ejemplar = 1;           -- 'disponible': B NO ve
COMMIT;                                            -- el cambio sin confirmar

-- A2 ------------------------------------------------------------------
ROLLBACK;                                          -- A se arrepiente: si B
                                                   -- hubiera leído 'reparacion'
                                                   -- habría usado un dato que
                                                   -- nunca existió


-- #####################################################################
-- DEMO 2. LECTURA NO REPETIBLE y FANTASMA con READ COMMITTED
-- Dentro de la MISMA transacción, la misma consulta da resultados
-- distintos porque otra sesión confirmó cambios en medio.
-- #####################################################################

-- A1 ------------------------------------------------------------------
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT num_ejemplar, estado FROM ejemplares
WHERE id_libro = 2 ORDER BY num_ejemplar;           -- (1, disponible) (2, disponible)

-- B1 ------------------------------------------------------------------
-- (sin BEGIN: cada sentencia se confirma sola)
UPDATE ejemplares SET estado = 'reparacion'
WHERE id_libro = 2 AND num_ejemplar = 2;           -- modifica una fila
INSERT INTO ejemplares (id_libro, num_ejemplar, estado)
VALUES (2, 3, 'disponible');                       -- inserta una fila nueva

-- A2 ------------------------------------------------------------------
SELECT num_ejemplar, estado FROM ejemplares
WHERE id_libro = 2 ORDER BY num_ejemplar;           -- (1, disponible) (2, reparacion)
                                                   -- (3, disponible)
-- ¡Cambió! El ejemplar 2 ya no está disponible (lectura NO REPETIBLE)
-- y apareció el ejemplar 3 que antes no existía (FANTASMA).
COMMIT;

-- B2: deshacer los cambios de B para la siguiente demo -----------------
DELETE FROM ejemplares WHERE id_libro = 2 AND num_ejemplar = 3;
UPDATE ejemplares SET estado = 'disponible' WHERE id_libro = 2 AND num_ejemplar = 2;


-- #####################################################################
-- DEMO 3. Los mismos pasos con REPEATABLE READ: no hay anomalías
-- A trabaja sobre una foto de los datos tomada en su primera consulta.
-- #####################################################################

-- A1 ------------------------------------------------------------------
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT num_ejemplar, estado FROM ejemplares
WHERE id_libro = 2 ORDER BY num_ejemplar;           -- (1, disponible) (2, disponible)

-- B1 ------------------------------------------------------------------
UPDATE ejemplares SET estado = 'reparacion'
WHERE id_libro = 2 AND num_ejemplar = 2;
INSERT INTO ejemplares (id_libro, num_ejemplar, estado)
VALUES (2, 3, 'disponible');

-- A2 ------------------------------------------------------------------
SELECT num_ejemplar, estado FROM ejemplares
WHERE id_libro = 2 ORDER BY num_ejemplar;           -- (1, disponible) (2, disponible)
-- Igual que antes: ni lectura no repetible ni fantasma.
COMMIT;

-- A3 (ya fuera de la transacción) --------------------------------------
SELECT num_ejemplar, estado FROM ejemplares
WHERE id_libro = 2 ORDER BY num_ejemplar;           -- (1, disponible) (2, reparacion)
                                                   -- (3, disponible): ahora sí
                                                   -- ve los cambios de B

-- B2: deshacer ---------------------------------------------------------
DELETE FROM ejemplares WHERE id_libro = 2 AND num_ejemplar = 3;
UPDATE ejemplares SET estado = 'disponible' WHERE id_libro = 2 AND num_ejemplar = 2;


-- #####################################################################
-- DEMO 4. ACTUALIZACIÓN PERDIDA (lost update)
-- Dos sesiones modifican la misma fila; con READ COMMITTED gana el
-- último y el cambio del primero se pierde sin aviso.
-- #####################################################################

-- 4a. Con READ COMMITTED -----------------------------------------------
-- A1
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT estado FROM ejemplares
WHERE id_libro = 2 AND num_ejemplar = 2;           -- 'disponible'
-- B1 (un bibliotecario reporta el ejemplar para reparación)
UPDATE ejemplares SET estado = 'reparacion'
WHERE id_libro = 2 AND num_ejemplar = 2;
-- A2 (otro bibliotecario, con el dato viejo, lo da de baja)
UPDATE ejemplares SET estado = 'baja'
WHERE id_libro = 2 AND num_ejemplar = 2;           -- UPDATE 1, sin error
COMMIT;                                            -- queda 'baja': el cambio
                                                   -- de B se PERDIÓ
-- B2: deshacer
UPDATE ejemplares SET estado = 'disponible' WHERE id_libro = 2 AND num_ejemplar = 2;

-- 4b. Con REPEATABLE READ ----------------------------------------------
-- A1
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT estado FROM ejemplares
WHERE id_libro = 2 AND num_ejemplar = 2;           -- 'disponible'
-- B1
UPDATE ejemplares SET estado = 'reparacion'
WHERE id_libro = 2 AND num_ejemplar = 2;
-- A2
UPDATE ejemplares SET estado = 'baja'
WHERE id_libro = 2 AND num_ejemplar = 2;
-- ERROR: could not serialize access due to concurrent update
-- PostgreSQL detecta que A iba a pisar un cambio que no vio.
ROLLBACK;                                          -- A debe reintentar
-- B2: deshacer
UPDATE ejemplares SET estado = 'disponible' WHERE id_libro = 2 AND num_ejemplar = 2;


-- #####################################################################
-- DEMO 5. ANOMALÍA DE SERIALIZACIÓN (write skew) y SERIALIZABLE
-- Regla del negocio: un estudiante tiene máximo 3 préstamos activos.
-- Valentina (socio 1) tiene 2. Dos bibliotecarios, al mismo tiempo,
-- revisan que tenga menos de 3 y le prestan un libro cada uno.
-- Ninguna fila se modifica dos veces, por eso REPEATABLE READ no lo
-- detecta.
-- #####################################################################

-- 5a. Con REPEATABLE READ (la regla se rompe) ---------------------------
-- A1
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT COUNT(*) FROM prestamos
WHERE id_socio = 1 AND fecha_devolucion_real IS NULL;    -- 2 (< 3, se puede)
-- B1
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT COUNT(*) FROM prestamos
WHERE id_socio = 1 AND fecha_devolucion_real IS NULL;    -- 2 (< 3, se puede)
-- A2
INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                       fecha_prestamo, fecha_devolucion_esperada)
VALUES (2, 1, 1, 1, '2026-10-28', '2026-11-12');
-- B2
INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                       fecha_prestamo, fecha_devolucion_esperada)
VALUES (3, 1, 1, 2, '2026-10-28', '2026-11-12');
-- A3
COMMIT;
-- B3
COMMIT;                                            -- también se confirma
-- Comprobación (cualquier sesión):
SELECT COUNT(*) FROM prestamos
WHERE id_socio = 1 AND fecha_devolucion_real IS NULL;    -- 4: ¡regla rota!
-- Deshacer: ejecutar transacciones/03_restaurar.sql

-- 5b. Con SERIALIZABLE (PostgreSQL detecta el conflicto) -----------------
-- Mismos pasos A1..B3 cambiando REPEATABLE READ por SERIALIZABLE.
-- A3: COMMIT;  -> se confirma
-- B3: COMMIT;  -> ERROR: could not serialize access due to read/write
--                 dependencies among transactions
-- Valentina queda con 3 préstamos: el resultado es el mismo que si las
-- dos transacciones se hubieran ejecutado una después de la otra.
-- La aplicación debe capturar el error (SQLSTATE 40001) y reintentar.
-- Deshacer: ejecutar transacciones/03_restaurar.sql


-- #####################################################################
-- DEMO 6. La solución del proyecto: bloqueo explícito en el procedimiento
-- sp_registrar_prestamo hace SELECT ... FROM socios ... FOR UPDATE.
-- Con el nivel por defecto (READ COMMITTED) la segunda sesión ESPERA a
-- que la primera termine, y entonces cuenta bien.
-- #####################################################################

-- A1
BEGIN;
CALL sp_registrar_prestamo(2, 1, 1, NULL, '2026-10-28');  -- ok, Valentina queda con 3
-- B1
BEGIN;
CALL sp_registrar_prestamo(3, 1, 2, NULL, '2026-10-28');  -- se queda ESPERANDO
                                                          -- (bloqueada por A)
-- A2
COMMIT;
-- B (se desbloquea sola):
-- ERROR: El socio 1 (estudiante) ya tiene 3 préstamos activos; el máximo es 3
-- B2
ROLLBACK;
-- Deshacer: ejecutar transacciones/03_restaurar.sql
--
-- Resumen para la sustentación:
--   * READ COMMITTED + bloqueo FOR UPDATE en el punto crítico: es lo que
--     usamos; no hay que reintentar y la regla se cumple.
--   * SERIALIZABLE también protege la regla, sin bloqueos explícitos,
--     pero la aplicación tiene que reintentar las transacciones que
--     fallen con el error 40001.
