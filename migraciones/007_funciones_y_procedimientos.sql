-- =====================================================================
-- 007_funciones_y_procedimientos.sql
-- Entrega 3 · Procedimientos almacenados y funciones.
--
-- FUNCIÓN  (CREATE FUNCTION): devuelve un valor y se usa DENTRO de una
--          consulta (SELECT fn_deuda_socio(1);). No puede hacer COMMIT.
-- PROCEDIMIENTO (CREATE PROCEDURE): ejecuta una operación completa del
--          negocio y se invoca con CALL. Todo lo que hace es atómico:
--          si algo falla (RAISE EXCEPTION) se deshace la operación entera.
--
-- Convenciones (pedidas en la rúbrica):
--   * Todo procedimiento se ejecuta con CALL.
--   * Antes de actuar comprueba que EXISTA lo que recibe (socio, libro,
--     bibliotecario, préstamo, multa) y, si no, falla con RAISE EXCEPTION
--     y un mensaje claro.
--   * Ningún parámetro se llama como una columna: todos empiezan por p_
--     (p_id_socio, no id_socio). Así una consulta como
--     WHERE id_socio = p_id_socio nunca es ambigua.
--
-- Reglas del negocio que se centralizan aquí:
--   * Plazo de préstamo: 15 días.
--   * Tarifa de atraso: $1.000 por día.
--   * Máximo de préstamos activos: estudiante 3, docente 5.
--   * Un ejemplar apartado para una reserva lista para retiro solo
--     se le presta al socio que hizo esa reserva.
-- Todas las operaciones reciben la fecha como parámetro opcional
-- (DEFAULT CURRENT_DATE) para poder repetir las demostraciones con la
-- fecha de referencia de la semilla (28-oct-2026).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Parámetros del negocio como funciones constantes (IMMUTABLE): así no
-- se repiten "números mágicos" en procedimientos y disparadores.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_plazo_prestamo_dias() RETURNS INTEGER
LANGUAGE sql IMMUTABLE AS $$ SELECT 15 $$;

CREATE FUNCTION fn_tarifa_atraso_dia() RETURNS NUMERIC(10,2)
LANGUAGE sql IMMUTABLE AS $$ SELECT 1000.00::NUMERIC(10,2) $$;

CREATE FUNCTION fn_limite_prestamos(p_tipo_socio VARCHAR) RETURNS INTEGER
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE p_tipo_socio WHEN 'estudiante' THEN 3
                             WHEN 'docente'    THEN 5 END
$$;


-- ---------------------------------------------------------------------
-- F1. Días de retraso de un préstamo a una fecha dada (atributo DERIVADO:
--     no se guarda, se calcula). 0 si no hay retraso.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_dias_retraso(p_id_prestamo INTEGER,
                                p_fecha DATE DEFAULT CURRENT_DATE)
RETURNS INTEGER
LANGUAGE sql STABLE AS $$
    SELECT GREATEST(COALESCE(p.fecha_devolucion_real, p_fecha)
                    - p.fecha_devolucion_esperada, 0)
    FROM prestamos p
    WHERE p.id_prestamo = p_id_prestamo
$$;


-- ---------------------------------------------------------------------
-- F2. Deuda pendiente de un socio (suma de sus multas sin pagar).
--     Reunión prestamos ⋈ multas dentro de una función.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_deuda_socio(p_id_socio INTEGER) RETURNS NUMERIC(12,2)
LANGUAGE sql STABLE AS $$
    SELECT COALESCE(SUM(m.monto), 0)::NUMERIC(12,2)
    FROM prestamos p
    JOIN multas m ON m.id_prestamo = p.id_prestamo
    WHERE p.id_socio = p_id_socio
      AND m.estado = 'pendiente'
$$;


-- ---------------------------------------------------------------------
-- F3. Préstamos activos de un socio.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_prestamos_activos(p_id_socio INTEGER) RETURNS INTEGER
LANGUAGE sql STABLE AS $$
    SELECT COUNT(*)::INTEGER
    FROM prestamos
    WHERE id_socio = p_id_socio
      AND fecha_devolucion_real IS NULL
$$;


-- =====================================================================
-- SP1. sp_registrar_prestamo
-- Presta el primer ejemplar disponible de un libro.
--   CALL sp_registrar_prestamo(2, 3, 1, NULL, '2026-10-28');
-- El último parámetro (INOUT) devuelve el id del préstamo creado.
-- =====================================================================
CREATE PROCEDURE sp_registrar_prestamo(
    p_id_libro          INTEGER,
    p_id_socio          INTEGER,
    p_id_bibliotecario  INTEGER,
    INOUT p_id_prestamo INTEGER DEFAULT NULL,
    p_fecha             DATE    DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql AS $$
DECLARE
    v_tipo          VARCHAR(20);
    v_activos       INTEGER;
    v_num_ejemplar  SMALLINT;
    v_libres        INTEGER;
    v_reserva_propia INTEGER;
BEGIN
    -- 1. El socio existe. FOR UPDATE bloquea su fila hasta el final de la
    --    transacción: dos préstamos simultáneos al mismo socio se atienden
    --    uno después del otro y el conteo del paso 2 siempre es correcto
    --    (ver transacciones/03_serializable_write_skew.sql).
    SELECT tipo_socio INTO v_tipo
    FROM socios WHERE id_socio = p_id_socio
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El socio % no existe', p_id_socio;
    END IF;

    -- 1b. El libro y el bibliotecario existen (mensaje claro en vez del
    --     error genérico de clave foránea).
    IF NOT EXISTS (SELECT 1 FROM libros WHERE id_libro = p_id_libro) THEN
        RAISE EXCEPTION 'El libro % no existe en el catálogo', p_id_libro;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM bibliotecarios WHERE id_bibliotecario = p_id_bibliotecario) THEN
        RAISE EXCEPTION 'El bibliotecario % no existe', p_id_bibliotecario;
    END IF;

    -- 2. Límite de préstamos activos según el tipo de socio.
    v_activos := fn_prestamos_activos(p_id_socio);
    IF v_activos >= fn_limite_prestamos(v_tipo) THEN
        RAISE EXCEPTION 'El socio % (%) ya tiene % préstamos activos; el máximo es %',
            p_id_socio, v_tipo, v_activos, fn_limite_prestamos(v_tipo);
    END IF;

    -- (La regla "no prestar a quien tiene multas pendientes" la hace
    --  cumplir el disparador trg_prestamos_validar, porque debe valer
    --  también para un INSERT directo que no pase por este procedimiento.)

    -- 3. ¿El socio tiene una reserva de este libro lista para retiro?
    SELECT id_reserva INTO v_reserva_propia
    FROM reservas
    WHERE id_libro = p_id_libro AND id_socio = p_id_socio
      AND estado = 'disponible_para_retiro';

    -- 4. Ejemplares libres = disponibles − apartados para reservas de OTROS
    --    socios que ya están listas para retiro.
    SELECT (SELECT COUNT(*) FROM ejemplares
             WHERE id_libro = p_id_libro AND estado = 'disponible')
         - (SELECT COUNT(*) FROM reservas
             WHERE id_libro = p_id_libro AND estado = 'disponible_para_retiro'
               AND id_socio <> p_id_socio)
    INTO v_libres;

    IF v_libres <= 0 THEN
        RAISE EXCEPTION 'No hay ejemplares disponibles del libro %; el socio puede reservarlo con sp_crear_reserva',
            p_id_libro;
    END IF;

    -- 5. Se toma el primer ejemplar disponible y se bloquea su fila.
    SELECT num_ejemplar INTO v_num_ejemplar
    FROM ejemplares
    WHERE id_libro = p_id_libro AND estado = 'disponible'
    ORDER BY num_ejemplar
    LIMIT 1
    FOR UPDATE;

    -- 6. Se registra el préstamo. El disparador trg_prestamos_estado_ejemplar
    --    cambia el ejemplar a 'prestado'.
    INSERT INTO prestamos (id_libro, num_ejemplar, id_socio, id_bibliotecario,
                           fecha_prestamo, fecha_devolucion_esperada)
    VALUES (p_id_libro, v_num_ejemplar, p_id_socio, p_id_bibliotecario,
            p_fecha, p_fecha + fn_plazo_prestamo_dias())
    RETURNING id_prestamo INTO p_id_prestamo;

    -- 7. Si venía a retirar su reserva, esta queda completada.
    IF v_reserva_propia IS NOT NULL THEN
        UPDATE reservas SET estado = 'completada'
        WHERE id_reserva = v_reserva_propia;
    END IF;

    RAISE NOTICE 'Préstamo % creado: libro %, ejemplar %, devolver a más tardar el %',
        p_id_prestamo, p_id_libro, v_num_ejemplar, p_fecha + fn_plazo_prestamo_dias();
END;
$$;


-- =====================================================================
-- SP2. sp_registrar_devolucion
-- Registra la devolución. Si p_con_dano es TRUE se genera la multa por
-- daño y el ejemplar pasa a reparación.
--   CALL sp_registrar_devolucion(15, '2026-10-28');
--   CALL sp_registrar_devolucion(17, '2026-10-28', TRUE, 30000);
-- La multa por ATRASO no se calcula aquí: la genera el disparador
-- trg_prestamos_devolucion, para que se cobre siempre, incluso si
-- alguien registra la devolución con un UPDATE directo.
-- =====================================================================
CREATE PROCEDURE sp_registrar_devolucion(
    p_id_prestamo  INTEGER,
    p_fecha        DATE          DEFAULT CURRENT_DATE,
    p_con_dano     BOOLEAN       DEFAULT FALSE,
    p_monto_dano   NUMERIC(10,2) DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_prestamo prestamos%ROWTYPE;
BEGIN
    SELECT * INTO v_prestamo
    FROM prestamos WHERE id_prestamo = p_id_prestamo
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El préstamo % no existe', p_id_prestamo;
    END IF;
    IF v_prestamo.fecha_devolucion_real IS NOT NULL THEN
        RAISE EXCEPTION 'El préstamo % ya fue devuelto el %',
            p_id_prestamo, v_prestamo.fecha_devolucion_real;
    END IF;
    IF p_con_dano AND (p_monto_dano IS NULL OR p_monto_dano <= 0) THEN
        RAISE EXCEPTION 'Una devolución con daño necesita el monto de la multa';
    END IF;

    -- Si viene dañado, el ejemplar pasa a reparación ANTES de registrar la
    -- devolución: así el disparador no lo marca como disponible ni avisa
    -- a una reserva por un ejemplar que no se puede prestar.
    IF p_con_dano THEN
        UPDATE ejemplares SET estado = 'reparacion'
        WHERE id_libro = v_prestamo.id_libro
          AND num_ejemplar = v_prestamo.num_ejemplar;
    END IF;

    -- Dispara trg_prestamos_devolucion: ejemplar disponible, multa por
    -- atraso si corresponde y aviso a la siguiente reserva.
    UPDATE prestamos
    SET fecha_devolucion_real = p_fecha
    WHERE id_prestamo = p_id_prestamo;

    IF p_con_dano THEN
        INSERT INTO multas (id_prestamo, monto, motivo, fecha_generacion)
        VALUES (p_id_prestamo, p_monto_dano, 'dano', p_fecha);
    END IF;

    RAISE NOTICE 'Devolución del préstamo % registrada el %. Deuda actual del socio: $%',
        p_id_prestamo, p_fecha, fn_deuda_socio(v_prestamo.id_socio);
END;
$$;


-- =====================================================================
-- SP3. sp_pagar_multa
--   CALL sp_pagar_multa(3, '2026-10-28');
-- =====================================================================
CREATE PROCEDURE sp_pagar_multa(
    p_id_multa  INTEGER,
    p_fecha     DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado
    FROM multas WHERE id_multa = p_id_multa
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La multa % no existe', p_id_multa;
    END IF;
    IF v_estado = 'pagada' THEN
        RAISE EXCEPTION 'La multa % ya está pagada', p_id_multa;
    END IF;

    UPDATE multas
    SET estado = 'pagada', fecha_pago = p_fecha
    WHERE id_multa = p_id_multa;

    RAISE NOTICE 'Multa % pagada el %', p_id_multa, p_fecha;
END;
$$;


-- =====================================================================
-- SP4. sp_crear_reserva
-- Solo se puede reservar un libro que no tiene ejemplares disponibles
-- (eso lo valida el disparador trg_reservas_validar).
--   CALL sp_crear_reserva(5, 3, NULL, '2026-10-28');
-- =====================================================================
CREATE PROCEDURE sp_crear_reserva(
    p_id_libro         INTEGER,
    p_id_socio         INTEGER,
    INOUT p_id_reserva INTEGER DEFAULT NULL,
    p_fecha            DATE    DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql AS $$
DECLARE
    v_posicion INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM libros WHERE id_libro = p_id_libro) THEN
        RAISE EXCEPTION 'El libro % no existe en el catálogo', p_id_libro;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM socios WHERE id_socio = p_id_socio) THEN
        RAISE EXCEPTION 'El socio % no existe', p_id_socio;
    END IF;

    -- Las reglas "solo si no hay ejemplares libres" y "no si ya lo tiene
    -- prestado" las valida el disparador trg_reservas_validar (T4).
    INSERT INTO reservas (id_libro, id_socio, fecha_reserva)
    VALUES (p_id_libro, p_id_socio, p_fecha)
    RETURNING id_reserva INTO p_id_reserva;

    SELECT COUNT(*) INTO v_posicion
    FROM reservas
    WHERE id_libro = p_id_libro AND estado = 'pendiente'
      AND id_reserva <= p_id_reserva;

    RAISE NOTICE 'Reserva % creada. Posición en la fila del libro %: %',
        p_id_reserva, p_id_libro, v_posicion;
END;
$$;
