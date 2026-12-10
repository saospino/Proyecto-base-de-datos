-- =====================================================================
-- 008_disparadores.sql
-- Entrega 3 · Disparadores (triggers).
--
-- Un disparador es una función que el servidor ejecuta SOLO cuando
-- ocurre un evento (INSERT, UPDATE o DELETE) sobre una tabla. Sirve
-- para reglas que deben cumplirse SIEMPRE, venga el cambio de un
-- procedimiento, de una aplicación o de un INSERT escrito a mano.
--
--   BEFORE ... FOR EACH ROW : puede revisar o cambiar NEW, o cancelar
--                             la operación con RAISE EXCEPTION.
--   AFTER  ... FOR EACH ROW : la fila ya quedó escrita; se usa para
--                             efectos en otras tablas (estado del
--                             ejemplar, multas, auditoría).
--   WHEN (condición)        : el disparador solo se ejecuta si se cumple.
--
-- Disparadores de este archivo:
--   T1 trg_prestamos_validar          BEFORE INSERT  prestamos
--   T2 trg_prestamos_estado_ejemplar  AFTER  INSERT  prestamos
--   T3 trg_prestamos_devolucion       AFTER  UPDATE  prestamos
--   T4 trg_reservas_validar           BEFORE INSERT  reservas
--   T5 trg_multas_proteger            BEFORE UPDATE/DELETE multas
--   T6 trg_auditoria_*                AFTER  INSERT/UPDATE/DELETE
--                                     prestamos, multas, reservas
--
-- ---------------------------------------------------------------------
-- JUSTIFICACIÓN DE CADA DISPARADOR (pedida en la rúbrica)
--
-- ¿Por fila o por sentencia?
--   Todos son FOR EACH ROW. Cada regla depende de los datos de UNA fila
--   concreta (este préstamo, este socio, esta multa) y necesita NEW/OLD.
--   Un disparador FOR EACH STATEMENT se ejecuta una sola vez por sentencia
--   y no ve las filas, así que no podría saber qué socio o qué ejemplar
--   revisar. Además, con FOR EACH ROW un INSERT de varias filas valida
--   cada una por separado.
--
-- ¿Hay que aplazarlo (DEFERRABLE INITIALLY DEFERRED)?
--   No, ninguno. Aplazar solo se puede con un CONSTRAINT TRIGGER (AFTER) y
--   sirve cuando una regla puede incumplirse a mitad de la transacción y
--   solo debe revisarse en el COMMIT (por ejemplo, dos filas que se
--   referencian entre sí y se insertan una tras otra). Nuestras reglas
--   deben cumplirse en cada sentencia:
--     * T1, T4, T5 tienen que rechazar ANTES de escribir, para que el
--       procedimiento reciba el error en el acto y no siga trabajando con
--       un préstamo inválido. Un BEFORE no se puede aplazar.
--     * T2, T3 y T6 deben dejar el estado del ejemplar, la multa y la
--       bitácora al día de inmediato, porque la siguiente sentencia de la
--       misma transacción (por ejemplo, otro préstamo) los lee.
--
--   Disparador                    Cuándo                      Nivel     Aplazado
--   T1 trg_prestamos_validar      BEFORE INSERT prestamos,    fila      no
--                                 solo préstamos activos
--   T2 trg_prestamos_estado_...   AFTER INSERT prestamos,     fila      no
--                                 solo préstamos activos
--   T3 trg_prestamos_devolucion   AFTER UPDATE OF fecha_      fila      no
--                                 devolucion_real, de NULL a
--                                 una fecha
--   T4 trg_reservas_validar       BEFORE INSERT reservas,     fila      no
--                                 solo reservas pendientes
--   T5 trg_multas_proteger        BEFORE UPDATE OR DELETE     fila      no
--                                 multas
--   T6 trg_auditoria_*            AFTER INSERT/UPDATE/DELETE  fila      no
--                                 (bitácora) en prestamos,
--                                 multas y reservas
--
-- La semilla (datos/semilla.sql) se carga DESPUÉS de este archivo y es
-- compatible con todos los disparadores: los préstamos históricos ya
-- traen fecha_devolucion_real, así que T1 y T2 no actúan sobre ellos.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Tabla de auditoría: quién cambió qué y cuándo, en las tablas de
-- circulación. Se llena exclusivamente desde el disparador T6.
-- ---------------------------------------------------------------------
CREATE TABLE auditoria (
    id_auditoria    BIGSERIAL,
    tabla           VARCHAR(30)  NOT NULL,
    operacion       VARCHAR(10)  NOT NULL,
    id_registro     INTEGER      NOT NULL,
    datos_antes     JSONB,
    datos_despues   JSONB,
    usuario_bd      VARCHAR(63)  NOT NULL DEFAULT current_user,
    fecha_hora      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT pk_auditoria PRIMARY KEY (id_auditoria),
    CONSTRAINT ck_auditoria_operacion
        CHECK (operacion IN ('INSERT', 'UPDATE', 'DELETE')),
    -- INSERT no tiene "antes"; DELETE no tiene "después".
    CONSTRAINT ck_auditoria_datos CHECK (
        (operacion = 'INSERT' AND datos_antes IS NULL AND datos_despues IS NOT NULL)
     OR (operacion = 'UPDATE' AND datos_antes IS NOT NULL AND datos_despues IS NOT NULL)
     OR (operacion = 'DELETE' AND datos_antes IS NOT NULL AND datos_despues IS NULL)
    )
);

CREATE INDEX idx_auditoria_tabla_registro ON auditoria (tabla, id_registro);


-- =====================================================================
-- T1. Antes de registrar un préstamo activo:
--     a) el ejemplar no puede estar en reparación ni dado de baja;
--     b) el socio no puede tener multas pendientes.
-- =====================================================================
CREATE FUNCTION fn_trg_prestamos_validar() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_estado VARCHAR(20);
    v_deuda  NUMERIC(12,2);
BEGIN
    SELECT estado INTO v_estado
    FROM ejemplares
    WHERE id_libro = NEW.id_libro AND num_ejemplar = NEW.num_ejemplar;

    -- Si el ejemplar no existe, deja que la FK fk_prestamos_ejemplar
    -- dé su propio mensaje.
    IF v_estado IN ('reparacion', 'baja') THEN
        RAISE EXCEPTION 'El ejemplar % del libro % está en estado "%" y no se puede prestar',
            NEW.num_ejemplar, NEW.id_libro, v_estado;
    END IF;

    v_deuda := fn_deuda_socio(NEW.id_socio);
    IF v_deuda > 0 THEN
        RAISE EXCEPTION 'El socio % tiene multas pendientes por $% y no puede recibir préstamos',
            NEW.id_socio, v_deuda;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_prestamos_validar
    BEFORE INSERT ON prestamos
    FOR EACH ROW
    WHEN (NEW.fecha_devolucion_real IS NULL)
    EXECUTE FUNCTION fn_trg_prestamos_validar();


-- =====================================================================
-- T2. Después de registrar un préstamo activo, el ejemplar queda
--     'prestado'. Así el estado del ejemplar (dato redundante con la
--     tabla prestamos) nunca se desincroniza.
-- =====================================================================
CREATE FUNCTION fn_trg_prestamos_estado_ejemplar() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE ejemplares
    SET estado = 'prestado'
    WHERE id_libro = NEW.id_libro AND num_ejemplar = NEW.num_ejemplar;
    RETURN NULL;   -- en un AFTER el valor de retorno se ignora
END;
$$;

CREATE TRIGGER trg_prestamos_estado_ejemplar
    AFTER INSERT ON prestamos
    FOR EACH ROW
    WHEN (NEW.fecha_devolucion_real IS NULL)
    EXECUTE FUNCTION fn_trg_prestamos_estado_ejemplar();


-- =====================================================================
-- T3. Al registrar la devolución (fecha_devolucion_real pasa de NULL a
--     una fecha):
--     a) el ejemplar vuelve a 'disponible' (si seguía 'prestado');
--     b) si se devolvió tarde, se genera la multa por atraso
--        (días de retraso × tarifa);
--     c) si el ejemplar quedó disponible, la reserva pendiente más
--        antigua de ese libro pasa a 'disponible_para_retiro'.
-- =====================================================================
CREATE FUNCTION fn_trg_prestamos_devolucion() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_dias       INTEGER;
    v_liberado   BOOLEAN;
    v_id_reserva INTEGER;
BEGIN
    -- a) Ejemplar disponible.
    UPDATE ejemplares
    SET estado = 'disponible'
    WHERE id_libro = NEW.id_libro AND num_ejemplar = NEW.num_ejemplar
      AND estado = 'prestado';
    v_liberado := FOUND;

    -- b) Multa por atraso.
    v_dias := NEW.fecha_devolucion_real - NEW.fecha_devolucion_esperada;
    IF v_dias > 0 THEN
        INSERT INTO multas (id_prestamo, monto, motivo, fecha_generacion)
        VALUES (NEW.id_prestamo, v_dias * fn_tarifa_atraso_dia(), 'atraso',
                NEW.fecha_devolucion_real);
        RAISE NOTICE 'Devolución con % día(s) de retraso: multa de $% generada',
            v_dias, v_dias * fn_tarifa_atraso_dia();
    END IF;

    -- c) Aviso a la siguiente reserva de la fila.
    IF v_liberado THEN
        SELECT id_reserva INTO v_id_reserva
        FROM reservas
        WHERE id_libro = NEW.id_libro AND estado = 'pendiente'
        ORDER BY fecha_reserva, id_reserva
        LIMIT 1
        FOR UPDATE;

        IF FOUND THEN
            UPDATE reservas SET estado = 'disponible_para_retiro'
            WHERE id_reserva = v_id_reserva;
            RAISE NOTICE 'La reserva % quedó disponible para retiro', v_id_reserva;
        END IF;
    END IF;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_prestamos_devolucion
    AFTER UPDATE OF fecha_devolucion_real ON prestamos
    FOR EACH ROW
    WHEN (OLD.fecha_devolucion_real IS NULL AND NEW.fecha_devolucion_real IS NOT NULL)
    EXECUTE FUNCTION fn_trg_prestamos_devolucion();


-- =====================================================================
-- T4. Reservas "solo cuando corresponda":
--     a) no se reserva un libro que tiene ejemplares libres;
--     b) no se reserva un libro que el socio ya tiene prestado.
--     Solo aplica a reservas nuevas en estado 'pendiente' (la semilla
--     trae reservas históricas ya completadas o canceladas).
-- =====================================================================
CREATE FUNCTION fn_trg_reservas_validar() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_libres INTEGER;
BEGIN
    SELECT (SELECT COUNT(*) FROM ejemplares
             WHERE id_libro = NEW.id_libro AND estado = 'disponible')
         - (SELECT COUNT(*) FROM reservas
             WHERE id_libro = NEW.id_libro AND estado = 'disponible_para_retiro')
    INTO v_libres;

    IF v_libres > 0 THEN
        RAISE EXCEPTION 'El libro % tiene % ejemplar(es) disponible(s): se presta, no se reserva',
            NEW.id_libro, v_libres;
    END IF;

    IF EXISTS (SELECT 1 FROM prestamos
               WHERE id_socio = NEW.id_socio AND id_libro = NEW.id_libro
                 AND fecha_devolucion_real IS NULL) THEN
        RAISE EXCEPTION 'El socio % ya tiene prestado un ejemplar del libro %',
            NEW.id_socio, NEW.id_libro;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_reservas_validar
    BEFORE INSERT ON reservas
    FOR EACH ROW
    WHEN (NEW.estado = 'pendiente')
    EXECUTE FUNCTION fn_trg_reservas_validar();


-- =====================================================================
-- T5. Protección de multas:
--     a) una multa pagada ya no se modifica;
--     b) ninguna multa se borra (es evidencia contable);
--     c) si se marca como pagada sin fecha, se pone la fecha de hoy.
-- =====================================================================
CREATE FUNCTION fn_trg_multas_proteger() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Las multas no se borran (multa %): son evidencia del historial del socio',
            OLD.id_multa;
    END IF;

    IF OLD.estado = 'pagada' THEN
        RAISE EXCEPTION 'La multa % ya fue pagada y no se puede modificar', OLD.id_multa;
    END IF;

    IF NEW.estado = 'pagada' AND NEW.fecha_pago IS NULL THEN
        NEW.fecha_pago := CURRENT_DATE;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_multas_proteger
    BEFORE UPDATE OR DELETE ON multas
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_multas_proteger();


-- =====================================================================
-- T6. Auditoría. UNA sola función sirve para las tres tablas: usa las
--     variables especiales TG_TABLE_NAME (tabla) y TG_OP (operación), y
--     guarda la fila completa antes y después en formato JSON.
--     TG_ARGV[0] es el nombre de la columna que identifica la fila.
-- =====================================================================
CREATE FUNCTION fn_trg_auditoria() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_antes   JSONB;
    v_despues JSONB;
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN v_antes   := to_jsonb(OLD); END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN v_despues := to_jsonb(NEW); END IF;

    INSERT INTO auditoria (tabla, operacion, id_registro, datos_antes, datos_despues)
    VALUES (TG_TABLE_NAME, TG_OP,
            (COALESCE(v_despues, v_antes) ->> TG_ARGV[0])::INTEGER,
            v_antes, v_despues);

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_auditoria_prestamos
    AFTER INSERT OR UPDATE OR DELETE ON prestamos
    FOR EACH ROW EXECUTE FUNCTION fn_trg_auditoria('id_prestamo');

CREATE TRIGGER trg_auditoria_multas
    AFTER INSERT OR UPDATE OR DELETE ON multas
    FOR EACH ROW EXECUTE FUNCTION fn_trg_auditoria('id_multa');

CREATE TRIGGER trg_auditoria_reservas
    AFTER INSERT OR UPDATE OR DELETE ON reservas
    FOR EACH ROW EXECUTE FUNCTION fn_trg_auditoria('id_reserva');
