-- =====================================================================
-- pruebas_disparadores.sql
-- Entrega 3 · Cada sentencia DEBE ser rechazada por un disparador (T) o
-- por un procedimiento (SP). Igual que pruebas_restricciones.sql, se
-- ejecuta con
--   psql -d biblioteca -v ON_ERROR_STOP=0 -f pruebas/pruebas_disparadores.sql
-- para ver el mensaje de cada rechazo. Ninguna deja datos en la base.
-- =====================================================================

-- D1. INSERT directo (sin procedimiento) de un préstamo para Julián
--     (socio 4), que tiene dos multas pendientes.  -> T1 trg_prestamos_validar
INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                       fecha_prestamo, fecha_devolucion_esperada)
VALUES (2, 1, 4, 1, '2026-10-28', '2026-11-12');

-- D2. Prestar un ejemplar que está en reparación (libro 5, ejemplar 3).
--                                                  -> T1 trg_prestamos_validar
INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                       fecha_prestamo, fecha_devolucion_esperada)
VALUES (5, 3, 3, 1, '2026-10-28', '2026-11-12');

-- D3. Prestar un ejemplar dado de baja (libro 1, ejemplar 3).
--                                                  -> T1 trg_prestamos_validar
INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                       fecha_prestamo, fecha_devolucion_esperada)
VALUES (1, 3, 3, 1, '2026-10-28', '2026-11-12');

-- D4. Reservar un libro que tiene ejemplares disponibles (libro 2).
--                                                  -> T4 trg_reservas_validar
INSERT INTO reservas (id_libro, id_socio, fecha_reserva) VALUES (2, 3, '2026-10-28');

-- D5. Reservar un libro que el socio ya tiene prestado (Valentina, libro 5).
--                                                  -> T4 trg_reservas_validar
INSERT INTO reservas (id_libro, id_socio, fecha_reserva) VALUES (5, 1, '2026-10-28');

-- D6. Modificar una multa que ya está pagada (multa 1). -> T5 trg_multas_proteger
UPDATE multas SET monto = 1000 WHERE id_multa = 1;

-- D7. Borrar una multa (multa 3, pendiente).      -> T5 trg_multas_proteger
DELETE FROM multas WHERE id_multa = 3;

-- D8. Pagar dos veces la misma multa.             -> SP3 sp_pagar_multa
CALL sp_pagar_multa(1, '2026-10-28');

-- D9. Devolver un préstamo que ya fue devuelto.   -> SP2 sp_registrar_devolucion
CALL sp_registrar_devolucion(1, '2026-10-28');

-- D10. Devolución con daño sin indicar el monto.  -> SP2 sp_registrar_devolucion
CALL sp_registrar_devolucion(17, '2026-10-28', TRUE);

-- D11. Pedir un libro sin ejemplares disponibles (libro 5). -> SP1
CALL sp_registrar_prestamo(5, 3, 1, NULL, '2026-10-28');

-- D12. Préstamo para un socio que no existe.      -> SP1
CALL sp_registrar_prestamo(2, 999, 1, NULL, '2026-10-28');


-- D13. Préstamo de un libro que no existe.        -> SP1
CALL sp_registrar_prestamo(999, 3, 1, NULL, '2026-10-28');

-- D14. Préstamo registrado por un bibliotecario que no existe. -> SP1
CALL sp_registrar_prestamo(2, 3, 99, NULL, '2026-10-28');

-- D15. Reserva de un socio que no existe.         -> SP4 sp_crear_reserva
CALL sp_crear_reserva(5, 999, NULL, '2026-10-28');

-- ---------------------------------------------------------------------
-- Contraprueba: después de todos los rechazos, nada cambió.
-- Debe mostrar 22 préstamos, 7 multas y 6 reservas, como en la semilla.
-- ---------------------------------------------------------------------
SELECT (SELECT COUNT(*) FROM prestamos) AS prestamos,
       (SELECT COUNT(*) FROM multas)    AS multas,
       (SELECT COUNT(*) FROM reservas)  AS reservas;
