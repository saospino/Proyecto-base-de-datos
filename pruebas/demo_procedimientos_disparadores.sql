-- =====================================================================
-- demo_procedimientos_disparadores.sql
-- Entrega 3 · Recorrido completo por los procedimientos (007) y los
-- disparadores (008), con la fecha de referencia de la semilla
-- (28-oct-2026). Se ejecuta con:
--
--   psql -d biblioteca -v ON_ERROR_STOP=0 -f pruebas/demo_procedimientos_disparadores.sql
--
-- Todo va dentro de UNA transacción que termina en ROLLBACK, así que la
-- demostración se puede repetir cuantas veces se quiera sin dañar los
-- datos. Los casos que DEBEN fallar se protegen con un SAVEPOINT: el
-- error deshace solo ese paso (ROLLBACK TO SAVEPOINT) y la demostración
-- sigue. Es también un ejemplo práctico de control de transacciones.
-- =====================================================================

\set fecha '''2026-10-28'''
\echo '================ INICIO DE LA DEMOSTRACIÓN ================'
BEGIN;

-- ---------------------------------------------------------------------
\echo '--- 1. Préstamo normal: Mariana (socio 3) pide "El amor en los tiempos del cólera" (libro 2)'
-- ---------------------------------------------------------------------
CALL sp_registrar_prestamo(2, 3, 1, NULL, :fecha);
-- El disparador T2 cambió el estado del ejemplar:
SELECT id_libro, num_ejemplar, estado FROM ejemplares WHERE id_libro = 2 ORDER BY num_ejemplar;

-- ---------------------------------------------------------------------
\echo '--- 2. Devolución tardía: préstamo 15 (Valentina, vencía el 21-oct). T3 genera la multa'
-- ---------------------------------------------------------------------
CALL sp_registrar_devolucion(15, :fecha);
SELECT id_multa, id_prestamo, monto, motivo, estado FROM multas WHERE id_prestamo = 15;
SELECT id_libro, num_ejemplar, estado FROM ejemplares WHERE id_libro = 1 AND num_ejemplar = 1;

-- ---------------------------------------------------------------------
\echo '--- 3. Valentina tiene deuda: T1 bloquea un préstamo nuevo (DEBE FALLAR)'
-- ---------------------------------------------------------------------
SAVEPOINT paso3;
CALL sp_registrar_prestamo(3, 1, 1, NULL, :fecha);
ROLLBACK TO SAVEPOINT paso3;

-- ---------------------------------------------------------------------
\echo '--- 4. Valentina paga la multa y ya puede volver a pedir'
-- ---------------------------------------------------------------------
SELECT id_multa AS multa_valentina FROM multas WHERE id_prestamo = 15 AND motivo = 'atraso' \gset
CALL sp_pagar_multa(:multa_valentina, :fecha);
SELECT fn_deuda_socio(1) AS deuda_valentina;

-- ---------------------------------------------------------------------
\echo '--- 5. Devolución del préstamo 16 (libro 4, un solo ejemplar). T3 avisa a la reserva más antigua (reserva 3, de Mariana)'
-- ---------------------------------------------------------------------
CALL sp_registrar_devolucion(16, :fecha);
SELECT id_reserva, id_libro, id_socio, fecha_reserva, estado
FROM reservas WHERE id_libro = 4 ORDER BY id_reserva;

-- ---------------------------------------------------------------------
\echo '--- 6. Daniela (socio 5) quiere el libro 4, pero el ejemplar está apartado para Mariana (DEBE FALLAR)'
-- ---------------------------------------------------------------------
SAVEPOINT paso6;
CALL sp_registrar_prestamo(4, 5, 2, NULL, :fecha);
ROLLBACK TO SAVEPOINT paso6;

-- ---------------------------------------------------------------------
\echo '--- 7. Mariana retira su reserva: préstamo creado y reserva completada'
-- ---------------------------------------------------------------------
CALL sp_registrar_prestamo(4, 3, 2, NULL, :fecha);
SELECT id_reserva, id_socio, estado FROM reservas WHERE id_reserva = 3;

-- ---------------------------------------------------------------------
\echo '--- 8. Reserva válida: Valentina reserva el libro 4 (ya no hay ejemplares libres)'
-- ---------------------------------------------------------------------
CALL sp_crear_reserva(4, 1, NULL, :fecha);

-- ---------------------------------------------------------------------
\echo '--- 9. Devolución con daño: préstamo 17 (libro 5). El ejemplar pasa a reparación'
-- ---------------------------------------------------------------------
CALL sp_registrar_devolucion(17, :fecha, TRUE, 30000);
SELECT id_libro, num_ejemplar, estado FROM ejemplares WHERE id_libro = 5 ORDER BY num_ejemplar;
SELECT id_multa, id_prestamo, monto, motivo, estado FROM multas WHERE id_prestamo = 17;

-- ---------------------------------------------------------------------
\echo '--- 10. Límite de préstamos: Valentina (estudiante, máximo 3) pide tres libros más; el tercero DEBE FALLAR'
-- ---------------------------------------------------------------------
SELECT fn_prestamos_activos(1) AS activos_antes;
CALL sp_registrar_prestamo(3, 1, 1, NULL, :fecha);
CALL sp_registrar_prestamo(7, 1, 1, NULL, :fecha);
SAVEPOINT paso10;
CALL sp_registrar_prestamo(9, 1, 1, NULL, :fecha);
ROLLBACK TO SAVEPOINT paso10;
SELECT fn_prestamos_activos(1) AS activos_despues;

-- ---------------------------------------------------------------------
\echo '--- 11. Lo que quedó en la auditoría durante la demostración (T6)'
-- ---------------------------------------------------------------------
SELECT id_auditoria, tabla, operacion, id_registro,
       datos_antes   ->> 'estado'                AS estado_antes,
       datos_despues ->> 'estado'                AS estado_despues,
       datos_despues ->> 'fecha_devolucion_real' AS devolucion
FROM auditoria
WHERE id_auditoria > 35          -- las 35 primeras filas son de la semilla
ORDER BY id_auditoria;

ROLLBACK;
\echo '================ FIN: ROLLBACK, la base quedó como estaba ================'
