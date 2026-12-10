-- =====================================================================
-- normalizacion.sql
-- Entrega 3 · Dependencias funcionales y normalización, comprobadas
-- sobre datos reales.
--
-- Punto de partida: la HOJA DE CÁLCULO que usaba la biblioteca (ver
-- README): una fila por préstamo con todo junto. Se reconstruye a partir
-- de los datos actuales y se lleva paso a paso hasta 3FN/FNBC.
-- Todo se crea en un esquema aparte (normalizacion) para no tocar las
-- tablas del sistema; al final se puede borrar con
--   DROP SCHEMA normalizacion CASCADE;
--
--   psql -d biblioteca -f normalizacion/normalizacion.sql
--
-- Notación: X → Y  ("X determina funcionalmente a Y"): dos filas con el
-- mismo valor de X tienen siempre el mismo valor de Y.
-- Comprobación en SQL: si X → Y se cumple, esta consulta da 0 filas:
--   SELECT X FROM R GROUP BY X HAVING COUNT(DISTINCT Y) > 1;
-- =====================================================================

DROP SCHEMA IF EXISTS normalizacion CASCADE;
CREATE SCHEMA normalizacion;
SET search_path = normalizacion, public;


-- =====================================================================
-- PASO 0. Forma NO normalizada (FN0): la hoja de cálculo
-- Problemas: columnas con varios valores (autores, multas), datos del
-- libro y del socio repetidos en cada préstamo, celdas vacías según el
-- tipo de socio.
-- =====================================================================
CREATE TABLE hoja_calculo AS
SELECT l.titulo,
       p.num_ejemplar,
       p.fecha_prestamo,
       a.nombre                         AS autor_principal,
       a.nacionalidad                   AS nacionalidad_autor,
       (SELECT string_agg(ac.nombre, ', ' ORDER BY c.orden)
          FROM public.libro_coautores c
          JOIN public.autores ac ON ac.id_autor = c.id_autor
         WHERE c.id_libro = l.id_libro) AS coautores,            -- multivalor
       l.editorial,
       l.anio_publicacion,
       l.genero,
       e.estado                         AS estado_ejemplar,
       s.codigo_institucional           AS codigo_socio,
       s.nombre                         AS nombre_socio,
       s.tipo_socio,
       es.programa,
       es.semestre,
       d.departamento,
       d.tipo_vinculacion,
       b.nombre                         AS bibliotecario,
       p.fecha_devolucion_esperada,
       p.fecha_devolucion_real,
       (SELECT string_agg(m.motivo || ':' || m.monto || ':' || m.estado, '; ')
          FROM public.multas m
         WHERE m.id_prestamo = p.id_prestamo) AS multas           -- multivalor
FROM public.prestamos p
JOIN public.libros l          ON l.id_libro = p.id_libro
JOIN public.autores a         ON a.id_autor = l.id_autor_principal
JOIN public.ejemplares e      ON e.id_libro = p.id_libro AND e.num_ejemplar = p.num_ejemplar
JOIN public.socios s          ON s.id_socio = p.id_socio
LEFT JOIN public.estudiantes es ON es.id_socio = s.id_socio
LEFT JOIN public.docentes d     ON d.id_socio = s.id_socio
JOIN public.bibliotecarios b  ON b.id_bibliotecario = p.id_bibliotecario;

\echo '--- FN0: la hoja de cálculo (22 filas, una por préstamo)'
SELECT titulo, num_ejemplar, fecha_prestamo, coautores, nombre_socio, multas
FROM hoja_calculo ORDER BY fecha_prestamo LIMIT 6;

\echo '--- Anomalía de actualización: el título "Fundamentos de bases de datos" y su editorial se repiten'
SELECT titulo, editorial, COUNT(*) AS veces_repetido
FROM hoja_calculo GROUP BY titulo, editorial ORDER BY veces_repetido DESC LIMIT 3;
-- Si la editorial cambia de nombre hay que corregir 5 filas; si se
-- olvida una, la hoja queda contradictoria.
-- Anomalía de inserción: no se puede registrar un libro nuevo (Delirio)
-- ni un socio nuevo hasta que alguien lo preste.
-- Anomalía de borrado: si se borra el único préstamo de un libro, se
-- pierden su autor, editorial y año.


-- =====================================================================
-- PASO 1. Primera forma normal (1FN)
-- Regla: todos los valores son atómicos (una celda = un valor) y no hay
-- grupos repetitivos. Se sacan las dos columnas multivalor a relaciones
-- propias, cada una con la clave de la fila de donde salió.
--
--   PRESTAMO_1FN(titulo, num_ejemplar, fecha_prestamo, autor_principal, ...)
--      clave: (titulo, num_ejemplar, fecha_prestamo)
--   COAUTOR_1FN(titulo, coautor, orden)          clave: (titulo, coautor)
--   MULTA_1FN(titulo, num_ejemplar, fecha_prestamo, motivo, monto, estado)
--      clave: (titulo, num_ejemplar, fecha_prestamo, motivo)
-- =====================================================================
CREATE TABLE prestamo_1fn AS
SELECT titulo, num_ejemplar, fecha_prestamo,
       autor_principal, nacionalidad_autor, editorial, anio_publicacion, genero,
       estado_ejemplar,
       codigo_socio, nombre_socio, tipo_socio, programa, semestre,
       departamento, tipo_vinculacion,
       bibliotecario, fecha_devolucion_esperada, fecha_devolucion_real
FROM hoja_calculo;
ALTER TABLE prestamo_1fn ADD PRIMARY KEY (titulo, num_ejemplar, fecha_prestamo);

CREATE TABLE coautor_1fn AS
SELECT DISTINCT h.titulo, t.coautor, (t.posicion + 1)::SMALLINT AS orden
FROM hoja_calculo h
CROSS JOIN LATERAL unnest(string_to_array(h.coautores, ', '))
     WITH ORDINALITY AS t(coautor, posicion)
WHERE h.coautores IS NOT NULL;
ALTER TABLE coautor_1fn ADD PRIMARY KEY (titulo, coautor);

CREATE TABLE multa_1fn AS
SELECT h.titulo, h.num_ejemplar, h.fecha_prestamo,
       split_part(t.item, ':', 1)                AS motivo,
       split_part(t.item, ':', 2)::NUMERIC(10,2) AS monto,
       split_part(t.item, ':', 3)                AS estado
FROM hoja_calculo h
CROSS JOIN LATERAL unnest(string_to_array(h.multas, '; ')) AS t(item)
WHERE h.multas IS NOT NULL;
ALTER TABLE multa_1fn ADD PRIMARY KEY (titulo, num_ejemplar, fecha_prestamo, motivo);

\echo '--- 1FN: coautores y multas ya son filas, no listas'
SELECT * FROM coautor_1fn ORDER BY titulo, orden;
SELECT COUNT(*) AS multas FROM multa_1fn;                       -- 7


-- =====================================================================
-- DEPENDENCIAS FUNCIONALES de PRESTAMO_1FN (comprobadas abajo)
--   DF1 titulo                              → autor_principal, editorial,
--                                             anio_publicacion, genero
--   DF2 autor_principal                     → nacionalidad_autor
--   DF3 titulo, num_ejemplar                → estado_ejemplar
--   DF4 codigo_socio                        → nombre_socio, tipo_socio,
--                                             programa, semestre,
--                                             departamento, tipo_vinculacion
--   DF5 titulo, num_ejemplar, fecha_prestamo → codigo_socio, bibliotecario,
--                                             fecha_devolucion_esperada,
--                                             fecha_devolucion_real
-- Cierre de la clave K = {titulo, num_ejemplar, fecha_prestamo}:
--   K⁺ = K ∪ DF5 ∪ DF1 ∪ DF3 ∪ DF4 ∪ DF2 = todos los atributos → K es clave.
-- Ninguna parte de K sola determina todo → K es clave candidata mínima.
-- =====================================================================
\echo '--- Comprobación de DF: cada consulta debe devolver 0 (la DF se cumple)'
SELECT 'DF1 titulo → editorial' AS df, COUNT(*) AS violaciones FROM (
    SELECT titulo FROM prestamo_1fn GROUP BY titulo
    HAVING COUNT(DISTINCT (autor_principal, editorial, anio_publicacion, genero)) > 1) x
UNION ALL
SELECT 'DF2 autor → nacionalidad', COUNT(*) FROM (
    SELECT autor_principal FROM prestamo_1fn GROUP BY autor_principal
    HAVING COUNT(DISTINCT nacionalidad_autor) > 1) x
UNION ALL
SELECT 'DF3 (titulo, ejemplar) → estado', COUNT(*) FROM (
    SELECT titulo, num_ejemplar FROM prestamo_1fn GROUP BY titulo, num_ejemplar
    HAVING COUNT(DISTINCT estado_ejemplar) > 1) x
UNION ALL
SELECT 'DF4 codigo_socio → datos del socio', COUNT(*) FROM (
    SELECT codigo_socio FROM prestamo_1fn GROUP BY codigo_socio
    HAVING COUNT(DISTINCT (nombre_socio, tipo_socio, programa, semestre,
                           departamento, tipo_vinculacion)) > 1) x;

\echo '--- Y una que NO es dependencia: genero NO determina editorial (debe dar > 0)'
SELECT genero, COUNT(DISTINCT editorial) AS editoriales_distintas
FROM prestamo_1fn GROUP BY genero;


-- =====================================================================
-- PASO 2. Segunda forma normal (2FN)
-- Regla: 1FN + ningún atributo no clave depende de una PARTE de la clave.
-- PRESTAMO_1FN viola 2FN por DF1 (depende solo de titulo) y DF3
-- (depende solo de titulo, num_ejemplar). Se descompone:
--   LIBRO_2FN(titulo, autor_principal, nacionalidad_autor, editorial,
--             anio_publicacion, genero)
--   EJEMPLAR_2FN(titulo, num_ejemplar, estado_ejemplar)
--   PRESTAMO_2FN(titulo, num_ejemplar, fecha_prestamo, codigo_socio,
--                nombre_socio, ..., bibliotecario, fechas)
-- =====================================================================
CREATE TABLE libro_2fn AS
SELECT DISTINCT titulo, autor_principal, nacionalidad_autor,
       editorial, anio_publicacion, genero
FROM prestamo_1fn;
ALTER TABLE libro_2fn ADD PRIMARY KEY (titulo);
-- Quedan 8 libros, no 10: "Delirio" y "Sistemas operativos modernos"
-- nunca se han prestado y por eso no estaban en la hoja (anomalía de
-- inserción del paso 0). En el esquema real cada libro existe por sí mismo.

CREATE TABLE ejemplar_2fn AS
SELECT DISTINCT titulo, num_ejemplar, estado_ejemplar
FROM prestamo_1fn;
ALTER TABLE ejemplar_2fn ADD PRIMARY KEY (titulo, num_ejemplar);

CREATE TABLE prestamo_2fn AS
SELECT titulo, num_ejemplar, fecha_prestamo,
       codigo_socio, nombre_socio, tipo_socio, programa, semestre,
       departamento, tipo_vinculacion,
       bibliotecario, fecha_devolucion_esperada, fecha_devolucion_real
FROM prestamo_1fn;
ALTER TABLE prestamo_2fn ADD PRIMARY KEY (titulo, num_ejemplar, fecha_prestamo);


-- =====================================================================
-- PASO 3. Tercera forma normal (3FN)
-- Regla: 2FN + ningún atributo no clave depende de OTRO atributo no
-- clave (dependencia transitiva).
--   En LIBRO_2FN:    titulo → autor_principal → nacionalidad_autor (DF2)
--   En PRESTAMO_2FN: K → codigo_socio → nombre_socio, programa... (DF4)
-- Se descompone:
--   AUTOR_3FN(autor, nacionalidad)
--   LIBRO_3FN(titulo, autor_principal, editorial, anio_publicacion, genero)
--   SOCIO_3FN(codigo_socio, nombre, tipo, programa, semestre,
--             departamento, tipo_vinculacion)
--   PRESTAMO_3FN(titulo, num_ejemplar, fecha_prestamo, codigo_socio,
--                bibliotecario, fechas)
-- =====================================================================
CREATE TABLE autor_3fn AS
SELECT DISTINCT autor_principal AS autor, nacionalidad_autor AS nacionalidad
FROM libro_2fn;
ALTER TABLE autor_3fn ADD PRIMARY KEY (autor);

CREATE TABLE libro_3fn AS
SELECT titulo, autor_principal, editorial, anio_publicacion, genero
FROM libro_2fn;
ALTER TABLE libro_3fn ADD PRIMARY KEY (titulo);

CREATE TABLE socio_3fn AS
SELECT DISTINCT codigo_socio, nombre_socio, tipo_socio, programa, semestre,
       departamento, tipo_vinculacion
FROM prestamo_2fn;
ALTER TABLE socio_3fn ADD PRIMARY KEY (codigo_socio);

CREATE TABLE prestamo_3fn AS
SELECT titulo, num_ejemplar, fecha_prestamo, codigo_socio, bibliotecario,
       fecha_devolucion_esperada, fecha_devolucion_real
FROM prestamo_2fn;
ALTER TABLE prestamo_3fn ADD PRIMARY KEY (titulo, num_ejemplar, fecha_prestamo);

\echo '--- 3FN: los nulos de socio_3fn muestran por qué se especializó Socio'
SELECT codigo_socio, tipo_socio, programa, semestre, departamento, tipo_vinculacion
FROM socio_3fn ORDER BY tipo_socio, codigo_socio;
-- Los estudiantes tienen departamento y vinculación vacíos, y los
-- docentes programa y semestre. No es una violación de 3FN, pero sí un
-- diseño con muchos nulos: por eso SOCIO se especializa en ESTUDIANTE y
-- DOCENTE (corrección de la Entrega 1).


-- =====================================================================
-- PASO 4. Descomposición SIN PÉRDIDA (lossless join)
-- Si se reúnen las tablas de 3FN se debe obtener EXACTAMENTE la tabla
-- de 1FN: ni filas de menos ni filas inventadas (espurias).
-- Ambas consultas deben devolver 0.
-- =====================================================================
CREATE VIEW reconstruida AS
SELECT p.titulo, p.num_ejemplar, p.fecha_prestamo,
       l.autor_principal, a.nacionalidad AS nacionalidad_autor,
       l.editorial, l.anio_publicacion, l.genero,
       e.estado_ejemplar,
       s.codigo_socio, s.nombre_socio, s.tipo_socio, s.programa, s.semestre,
       s.departamento, s.tipo_vinculacion,
       p.bibliotecario, p.fecha_devolucion_esperada, p.fecha_devolucion_real
FROM prestamo_3fn p
JOIN libro_3fn l    ON l.titulo = p.titulo
JOIN autor_3fn a    ON a.autor = l.autor_principal
JOIN ejemplar_2fn e ON e.titulo = p.titulo AND e.num_ejemplar = p.num_ejemplar
JOIN socio_3fn s    ON s.codigo_socio = p.codigo_socio;

\echo '--- Descomposición sin pérdida: ambas deben dar 0'
SELECT 'filas de 1FN que no se recuperan' AS prueba, COUNT(*) AS filas
FROM (SELECT * FROM prestamo_1fn EXCEPT SELECT * FROM reconstruida) x
UNION ALL
SELECT 'filas espurias que aparecen', COUNT(*)
FROM (SELECT * FROM reconstruida EXCEPT SELECT * FROM prestamo_1fn) x;


-- =====================================================================
-- PASO 5. FNBC y del modelo 3FN al esquema real del proyecto
-- FNBC (Boyce-Codd): en toda DF no trivial X → Y, X es superclave.
-- Las relaciones de 3FN ya la cumplen: cada determinante (titulo,
-- autor, codigo_socio, (titulo, num_ejemplar), K) es la clave de su tabla.
--
-- Cambios finales que llevan al esquema de migraciones/001–003:
--   1. Claves sustitutas (SERIAL): id_libro, id_autor, id_socio,
--      id_bibliotecario, id_prestamo. El título no es una buena clave
--      (dos libros pueden llamarse igual) y el nombre de un autor tampoco.
--      codigo_institucional se mantiene como clave candidata (UNIQUE).
--   2. Especialización de SOCIO en ESTUDIANTE y DOCENTE (quita los nulos).
--   3. Bibliotecario pasa a tabla propia (en la hoja era solo un nombre:
--      bibliotecario → nada, pero se necesita registrar bibliotecarios
--      que aún no han atendido préstamos: anomalía de inserción).
--   4. RESERVAS y MULTAS como relaciones independientes.
--
-- DF del esquema final (todas con determinante = clave → FNBC):
--   autores        id_autor → nombre, nacionalidad
--   libros         id_libro → id_autor_principal, titulo, genero, editorial, anio_publicacion
--   libro_coautores (id_libro, id_autor) → orden
--                  (id_libro, orden)    → id_autor      (también es clave: UNIQUE)
--   ejemplares     (id_libro, num_ejemplar) → estado
--   socios         id_socio → nombre, tipo_socio, codigo_institucional
--                  codigo_institucional → id_socio, nombre, tipo_socio (clave candidata)
--   estudiantes    id_socio → tipo_socio, programa, semestre
--   docentes       id_socio → tipo_socio, departamento, tipo_vinculacion
--   bibliotecarios id_bibliotecario → nombre
--   prestamos      id_prestamo → id_libro, num_ejemplar, id_socio, id_bibliotecario,
--                                fecha_prestamo, fecha_devolucion_esperada, fecha_devolucion_real
--   reservas       id_reserva → id_libro, id_socio, fecha_reserva, estado
--   multas         id_multa → id_prestamo, monto, motivo, estado, fecha_generacion, fecha_pago
--                  (id_prestamo, motivo) → id_multa, ...    (clave candidata: UNIQUE)
--
-- Redundancia CONTROLADA que se dejó a propósito:
--   * ejemplares.estado = 'prestado' se podría deducir de prestamos;
--     se guarda porque se consulta en cada préstamo y la mantienen
--     sincronizada los disparadores T2 y T3 (migración 008).
--   * tipo_socio en estudiantes/docentes es constante; existe solo para
--     la FK compuesta que garantiza la disyunción.
-- =====================================================================

RESET search_path;


-- =====================================================================
-- PASO 6. Claves declaradas en el esquema real (consulta al catálogo)
-- El análisis escrito de cada tabla (clave, dependencias, por qué está
-- en 3FN y si está en FNBC) está en normalizacion/dependencias_por_tabla.md.
-- Esta consulta muestra que las claves de ese documento son las que
-- PostgreSQL tiene declaradas (PRIMARY KEY y UNIQUE).
-- =====================================================================
\echo '--- Claves primarias y candidatas declaradas en cada tabla'
SELECT c.conrelid::regclass AS tabla,
       CASE c.contype WHEN 'p' THEN 'PRIMARY KEY' ELSE 'UNIQUE' END AS tipo,
       pg_get_constraintdef(c.oid) AS columnas
FROM pg_constraint c
JOIN pg_namespace n ON n.oid = c.connamespace
WHERE n.nspname = 'public' AND c.contype IN ('p', 'u')
ORDER BY c.conrelid::regclass::text, c.contype;
\echo '--- Fin. Para borrar el esquema de práctica: DROP SCHEMA normalizacion CASCADE;'
