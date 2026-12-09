-- =====================================================================
-- joins_algebra_relacional.sql
-- Entrega 3 · Tipos de JOIN y su expresión en álgebra relacional.
--
-- Notación (la misma del tablero):
--   σ condición (R)   selección: filtra filas            -> WHERE
--   π atributos (R)   proyección: escoge columnas         -> SELECT
--   R × S             producto cartesiano                 -> CROSS JOIN / FROM R, S
--   R ⋈θ S            reunión theta: σθ (R × S)           -> JOIN ... ON θ
--   R * S             reunión natural (columnas iguales)  -> NATURAL JOIN
--   R ⟕ S, R ⟖ S, R ⟗ S  reunión externa izq./der./completa -> LEFT/RIGHT/FULL JOIN
--   R ⋉ S             semirreunión: filas de R que tienen pareja en S -> EXISTS
--   R ▷ S             antirreunión: filas de R SIN pareja en S        -> NOT EXISTS
--   R ÷ S             división: "los que tienen TODOS"
--   ρ nombre (R)      renombrar (alias)                   -> AS
--
-- Abreviaturas de las relaciones:
--   Soc = socios, Est = estudiantes, Doc = docentes, Pre = prestamos,
--   Eje = ejemplares, Lib = libros, Aut = autores, Bib = bibliotecarios,
--   Mul = multas, Res = reservas.
-- Resultados verificados contra datos/semilla.sql.
-- =====================================================================


-- ---------------------------------------------------------------------
-- J1. Reunión THETA escrita "a la antigua" (FROM con coma + WHERE), igual
--     que el ejemplo Cliente–Pedido del tablero.
--     ¿Qué préstamos tiene cada socio?
--
--   π nombre, id_prestamo ( σ Soc.id_socio = Pre.id_socio ( Soc × Pre ) )
--   ≡ π nombre, id_prestamo ( Soc ⋈ Soc.id_socio = Pre.id_socio  Pre )
--
--   El producto cartesiano Soc × Pre tiene 10 × 22 = 220 filas; la
--   selección deja solo las 22 que tienen sentido.
-- ---------------------------------------------------------------------
SELECT s.nombre, p.id_prestamo
FROM socios s, prestamos p
WHERE s.id_socio = p.id_socio
ORDER BY s.nombre, p.id_prestamo;                       -- 22 filas


-- ---------------------------------------------------------------------
-- J2. La MISMA consulta con INNER JOIN. Es la forma recomendada: la
--     condición de reunión (ON) queda separada de los filtros (WHERE).
--     El optimizador genera el mismo plan que en J1.
--
--   π nombre, id_prestamo ( Soc ⋈ Soc.id_socio = Pre.id_socio  Pre )
-- ---------------------------------------------------------------------
SELECT s.nombre, p.id_prestamo
FROM socios s
INNER JOIN prestamos p ON p.id_socio = s.id_socio
ORDER BY s.nombre, p.id_prestamo;                       -- 22 filas


-- ---------------------------------------------------------------------
-- J3. Reunión de VARIAS tablas con paréntesis, como en el tablero
--     π nombre, nombre_p, id_ped (((Cliente ⋈θ Pedido) ⋈θ Pedido_linea) ⋈θ Producto)
--     En la biblioteca: socio, título y bibliotecario de cada préstamo activo.
--
--   π Soc.nombre, titulo, Bib.nombre (
--       σ fecha_devolucion_real = NULL (
--         ((Soc ⋈θ1 Pre) ⋈θ2 Lib) ⋈θ3 Bib ) )
--   θ1: Soc.id_socio = Pre.id_socio
--   θ2: Pre.id_libro = Lib.id_libro
--   θ3: Pre.id_bibliotecario = Bib.id_bibliotecario
--
--   Optimización: conviene aplicar σ ANTES de reunir (se reúnen 6
--   préstamos activos en vez de 22). PostgreSQL lo hace solo.
-- ---------------------------------------------------------------------
SELECT s.nombre AS socio, l.titulo, p.num_ejemplar,
       b.nombre AS atendido_por, p.fecha_devolucion_esperada
FROM socios s
JOIN prestamos p      ON p.id_socio = s.id_socio
JOIN libros l         ON l.id_libro = p.id_libro
JOIN bibliotecarios b ON b.id_bibliotecario = p.id_bibliotecario
WHERE p.fecha_devolucion_real IS NULL
ORDER BY p.fecha_devolucion_esperada;                   -- 6 filas


-- ---------------------------------------------------------------------
-- J4. Reunión NATURAL: reúne por TODAS las columnas con el mismo nombre.
--     socios y estudiantes comparten id_socio y tipo_socio, que es
--     justamente la clave foránea compuesta de la especialización.
--
--   π nombre, programa, semestre ( Soc * Est )
--
--   Cuidado: si mañana se agrega a las dos tablas una columna con el
--   mismo nombre (p. ej. "fecha_registro"), el NATURAL JOIN la usará
--   sin avisar. Por eso en el resto del proyecto usamos JOIN ... ON.
-- ---------------------------------------------------------------------
SELECT nombre, programa, semestre
FROM socios
NATURAL JOIN estudiantes
ORDER BY semestre;                                      -- 5 filas


-- ---------------------------------------------------------------------
-- J5. EQUIRREUNIÓN con USING: como el natural, pero diciendo
--     explícitamente qué columnas se igualan.
--
--   π nombre, departamento, tipo_vinculacion ( Soc ⋈ id_socio Doc )
-- ---------------------------------------------------------------------
SELECT nombre, departamento, tipo_vinculacion
FROM socios
JOIN docentes USING (id_socio, tipo_socio)
ORDER BY departamento;                                  -- 5 filas


-- ---------------------------------------------------------------------
-- J6. Reunión EXTERNA IZQUIERDA (⟕): todos los libros, aunque nunca se
--     hayan prestado (aparecen con 0).
--
--   γ titulo; COUNT(id_prestamo) ( Lib ⟕ Lib.id_libro = Pre.id_libro  Pre )
--   (γ = agrupación con función de agregado)
-- ---------------------------------------------------------------------
SELECT l.titulo, COUNT(p.id_prestamo) AS veces_prestado
FROM libros l
LEFT JOIN prestamos p ON p.id_libro = l.id_libro
GROUP BY l.id_libro, l.titulo
ORDER BY veces_prestado DESC, l.titulo;                 -- 10 filas; Delirio y
                                                        -- Sistemas operativos modernos: 0


-- ---------------------------------------------------------------------
-- J7. Reunión EXTERNA DERECHA (⟖): todos los bibliotecarios, con los
--     préstamos que han atendido (Beatriz no ha atendido ninguno).
--
--   π Bib.nombre, id_prestamo ( Pre ⟖ Pre.id_bibliotecario = Bib.id_bibliotecario  Bib )
--   Un RIGHT JOIN siempre se puede reescribir como LEFT JOIN
--   invirtiendo el orden: Bib ⟕ Pre.
-- ---------------------------------------------------------------------
SELECT b.nombre AS bibliotecario, COUNT(p.id_prestamo) AS prestamos_atendidos
FROM prestamos p
RIGHT JOIN bibliotecarios b ON b.id_bibliotecario = p.id_bibliotecario
GROUP BY b.id_bibliotecario, b.nombre
ORDER BY prestamos_atendidos DESC;                      -- 5 filas; Beatriz: 0


-- ---------------------------------------------------------------------
-- J8. Reunión EXTERNA COMPLETA (⟗): cruzar dos listas de socios
--     "con deuda pendiente" y "con reserva en espera". Salen los que
--     están en una, en la otra o en ambas.
--
--   D = γ id_socio; SUM(monto) ( σ estado='pendiente' (Mul) ⋈ Pre )
--   R = γ id_socio; COUNT(*)   ( σ estado='pendiente' (Res) )
--   π id_socio, deuda, reservas ( D ⟗ D.id_socio = R.id_socio  R )
-- ---------------------------------------------------------------------
SELECT COALESCE(d.id_socio, r.id_socio) AS id_socio,
       s.nombre,
       d.deuda,
       r.reservas_en_espera
FROM (SELECT p.id_socio, SUM(m.monto) AS deuda
        FROM multas m JOIN prestamos p ON p.id_prestamo = m.id_prestamo
       WHERE m.estado = 'pendiente'
       GROUP BY p.id_socio) d
FULL OUTER JOIN
     (SELECT id_socio, COUNT(*) AS reservas_en_espera
        FROM reservas
       WHERE estado = 'pendiente'
       GROUP BY id_socio) r
  ON r.id_socio = d.id_socio
JOIN socios s ON s.id_socio = COALESCE(d.id_socio, r.id_socio)
ORDER BY 1;                     -- 5 filas: Julián (4) solo deuda;
                                -- 3, 5, 7 y 10 solo reservas


-- ---------------------------------------------------------------------
-- J9. AUTORREUNIÓN (self join): una tabla consigo misma, con dos
--     alias. Parejas de libros del mismo autor principal.
--
--   ρ L1(Lib), ρ L2(Lib)
--   π L1.titulo, L2.titulo ( L1 ⋈ L1.id_autor_principal = L2.id_autor_principal
--                                ∧ L1.id_libro < L2.id_libro  L2 )
--   La condición L1.id_libro < L2.id_libro evita la pareja (A,A) y
--   que salga dos veces la misma pareja (A,B) y (B,A).
-- ---------------------------------------------------------------------
SELECT a.nombre AS autor, l1.titulo AS libro_1, l2.titulo AS libro_2
FROM libros l1
JOIN libros l2  ON l2.id_autor_principal = l1.id_autor_principal
               AND l1.id_libro < l2.id_libro
JOIN autores a  ON a.id_autor = l1.id_autor_principal
ORDER BY autor, libro_1;                                -- 5 filas


-- ---------------------------------------------------------------------
-- J10. PRODUCTO CARTESIANO (CROSS JOIN) útil: matriz tipo de socio ×
--      género, con el número de préstamos de cada combinación, incluso
--      las que tienen 0 (que un JOIN normal no mostraría).
--
--   T = π tipo_socio (Soc),  G = π genero (Lib)
--   (T × G) ⟕ (Soc ⋈ Pre ⋈ Lib)
-- ---------------------------------------------------------------------
SELECT t.tipo_socio, g.genero, COUNT(x.id_prestamo) AS prestamos
FROM (SELECT DISTINCT tipo_socio FROM socios) t
CROSS JOIN (SELECT DISTINCT genero FROM libros) g
LEFT JOIN (SELECT s.tipo_socio, l.genero, p.id_prestamo
             FROM prestamos p
             JOIN socios s ON s.id_socio = p.id_socio
             JOIN libros l ON l.id_libro = p.id_libro) x
       ON x.tipo_socio = t.tipo_socio AND x.genero = g.genero
GROUP BY t.tipo_socio, g.genero
ORDER BY t.tipo_socio, g.genero;                        -- 4 filas (2 tipos × 2 géneros).
                                                        -- Con la semilla todas tienen préstamos; un
                                                        -- género nuevo aparecería con 0.


-- ---------------------------------------------------------------------
-- J11. SEMIRREUNIÓN (⋉): autores que tienen al menos un libro como
--      autor principal. Solo devuelve columnas de Aut y no repite al
--      autor aunque tenga varios libros (a diferencia de un JOIN).
--
--   Aut ⋉ Aut.id_autor = Lib.id_autor_principal  Lib
-- ---------------------------------------------------------------------
SELECT a.id_autor, a.nombre
FROM autores a
WHERE EXISTS (SELECT 1 FROM libros l WHERE l.id_autor_principal = a.id_autor)
ORDER BY a.id_autor;                                    -- 6 filas


-- ---------------------------------------------------------------------
-- J12. ANTIRREUNIÓN (▷): autores SIN ningún libro, ni como principal
--      ni como coautor (Piedad Bonnett).
--
--   Aut ▷ (Lib ∪ LibCoa)   ≡   Aut − (Aut ⋉ ...)
-- ---------------------------------------------------------------------
SELECT a.id_autor, a.nombre
FROM autores a
WHERE NOT EXISTS (SELECT 1 FROM libros l          WHERE l.id_autor_principal = a.id_autor)
  AND NOT EXISTS (SELECT 1 FROM libro_coautores c WHERE c.id_autor = a.id_autor);
                                                        -- 1 fila: Piedad Bonnett


-- ---------------------------------------------------------------------
-- J13. DIVISIÓN (÷): socios que han prestado TODOS los libros de
--      Abraham Silberschatz (libros 5 y 10).
--
--   π id_socio, id_libro (Pre) ÷ π id_libro ( σ id_autor_principal = 3 (Lib) )
--
--   SQL no tiene operador de división; se escribe con doble negación:
--   "socios para los que NO existe un libro de Silberschatz que NO
--   hayan prestado".
-- ---------------------------------------------------------------------
SELECT s.id_socio, s.nombre
FROM socios s
WHERE NOT EXISTS (
        SELECT 1 FROM libros l
        WHERE l.id_autor_principal = 3
          AND NOT EXISTS (SELECT 1 FROM prestamos p
                          WHERE p.id_socio = s.id_socio
                            AND p.id_libro = l.id_libro));
                                                        -- 1 fila: Andrés Felipe Zuluaga


-- ---------------------------------------------------------------------
-- J14. JOIN en la cláusula de una función almacenada: deuda de cada
--      socio usando fn_deuda_socio (007), que internamente hace
--      Pre ⋈ Mul. Atributo DERIVADO: se calcula, no se guarda.
-- ---------------------------------------------------------------------
SELECT s.id_socio, s.nombre, fn_deuda_socio(s.id_socio) AS deuda_pendiente
FROM socios s
WHERE fn_deuda_socio(s.id_socio) > 0;                   -- 1 fila: Julián, $53.000
