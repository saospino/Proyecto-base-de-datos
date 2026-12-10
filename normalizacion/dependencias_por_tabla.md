# Dependencias funcionales y formas normales, tabla por tabla

Entrega 3 · Base de Datos I. Esquema final: migraciones 001 a 008.

El paso a paso desde la hoja de cálculo (FN0 → 1FN → 2FN → 3FN → FNBC), con las dependencias comprobadas en SQL, está en `normalizacion/normalizacion.sql`. Este documento revisa **cada tabla del esquema final**.

**Reglas que se usan:**
- **3FN:** para toda dependencia no trivial X → A, X es superclave **o** A forma parte de alguna clave candidata.
- **FNBC (Boyce-Codd):** para toda dependencia no trivial X → A, X es superclave.

En casi todas las tablas el único determinante es la clave. Por eso no hay dependencias parciales (2FN) ni transitivas (3FN), y la tabla cumple FNBC.

## Resumen

| Tabla | Clave primaria | Otras claves candidatas | 3FN | FNBC |
|---|---|---|---|---|
| autores | id_autor | — | Sí | Sí |
| libros | id_libro | — | Sí | Sí |
| libro_coautores | (id_libro, id_autor) | (id_libro, orden) | Sí | Sí |
| ejemplares | (id_libro, num_ejemplar) | — | Sí | Sí |
| socios | id_socio | codigo_institucional | Sí | Sí |
| estudiantes | id_socio | — | Sí, salvo `tipo_socio` constante | Sí, salvo `tipo_socio` constante (se dejó a propósito) |
| docentes | id_socio | — | Sí, salvo `tipo_socio` constante | Sí, salvo `tipo_socio` constante (se dejó a propósito) |
| bibliotecarios | id_bibliotecario | — | Sí | Sí |
| prestamos | id_prestamo | — | Sí | Sí |
| reservas | id_reserva | — | Sí | Sí |
| multas | id_multa | (id_prestamo, motivo) | Sí | Sí |
| auditoria | id_auditoria | — | Sí | Sí |

## 1. autores
- **Clave:** id_autor.
- **Dependencias:** id_autor → nombre, nacionalidad.
- **No son dependencias:** nombre → nacionalidad, porque dos autores distintos pueden llamarse igual.
- **3FN y FNBC:** el único determinante es la clave.

## 2. libros
- **Clave:** id_libro.
- **Dependencias:** id_libro → id_autor_principal, titulo, genero, editorial, anio_publicacion.
- **No son dependencias:**
  - titulo → editorial, porque puede haber dos obras o ediciones con el mismo título.
  - editorial → genero, porque una editorial puede publicar varios géneros. Con los datos de prueba cada editorial tiene un solo género, pero es casualidad: una dependencia funcional sale de las reglas del negocio, no de los datos que haya en un momento. Los datos solo sirven para refutarla.
- **3FN y FNBC:** el único determinante es la clave.

## 3. libro_coautores
- **Claves candidatas:** (id_libro, id_autor) como PK y (id_libro, orden) como UNIQUE.
- **Dependencias:**
  - (id_libro, id_autor) → orden: un coautor ocupa una sola posición en un libro.
  - (id_libro, orden) → id_autor: en una posición de un libro hay un solo coautor.
- **3FN:** todos los atributos forman parte de alguna clave.
- **FNBC:** los dos determinantes son claves candidatas.

## 4. ejemplares
- **Clave:** (id_libro, num_ejemplar).
- **Dependencias:** (id_libro, num_ejemplar) → estado.
- **Sin dependencia parcial:** el estado es de cada ejemplar, no del libro. El ejemplar 1 puede estar prestado y el 2 disponible.
- **3FN y FNBC:** el único determinante es la clave.
- **Redundancia controlada entre tablas (no es un problema de forma normal):** `estado = 'prestado'` se podría deducir de `prestamos`. Se guarda porque se consulta en cada préstamo, y los disparadores T2 y T3 lo mantienen sincronizado.

## 5. socios
- **Claves candidatas:** id_socio (PK) y codigo_institucional (UNIQUE).
- **Dependencias:**
  - id_socio → nombre, tipo_socio, codigo_institucional.
  - codigo_institucional → id_socio, nombre, tipo_socio.
- **3FN y FNBC:** los dos determinantes son claves. El UNIQUE (id_socio, tipo_socio) es una superclave que existe solo para que la referencien las subclases.

## 6. estudiantes y 7. docentes
- **Clave:** id_socio.
- **Dependencias:**
  - estudiantes: id_socio → programa, semestre, tipo_socio.
  - docentes: id_socio → departamento, tipo_vinculacion, tipo_socio.
- **El caso especial: `tipo_socio`.** En estas tablas siempre vale lo mismo: el CHECK lo fija en `'estudiante'` o en `'docente'`. Un atributo constante cumple la dependencia ∅ → tipo_socio, y ∅ no es superclave. Si se cuenta esa dependencia, en sentido estricto estas dos tablas **no cumplen FNBC ni 3FN**. Sin ese atributo, el resto está en FNBC.
- **Por qué lo dejamos así:**
  - `tipo_socio` hace falta para la clave foránea compuesta (id_socio, tipo_socio) → socios.
  - Esa clave garantiza la **disyunción**: un socio registrado como docente no puede tener fila en `estudiantes`.
  - Esta redundancia no puede causar anomalías, porque el CHECK no deja escribir otro valor y la clave foránea obliga a que coincida con `socios`.
  - Quitar la columna obligaría a garantizar la disyunción con un disparador, que es más difícil de verificar.

## 8. bibliotecarios
- **Clave:** id_bibliotecario.
- **Dependencias:** id_bibliotecario → nombre.
- **3FN y FNBC:** sí.

## 9. prestamos
- **Clave:** id_prestamo.
- **Dependencias:** id_prestamo → id_libro, num_ejemplar, id_socio, id_bibliotecario, fecha_prestamo, fecha_devolucion_esperada, fecha_devolucion_real.
- **No son dependencias:**
  - (id_libro, num_ejemplar, fecha_prestamo) → …, porque un ejemplar se puede prestar, devolver y volver a prestar el mismo día. Por eso no es clave.
  - fecha_prestamo → fecha_devolucion_esperada. Hoy el plazo es de 15 días, pero es una **política** que aplica el procedimiento, no una regla del esquema. Si mañana el plazo cambia, los préstamos viejos deben conservar la fecha que se pactó. Por eso la fecha esperada se guarda y no se calcula.
- **3FN y FNBC:** el único determinante es la clave.

## 10. reservas
- **Clave:** id_reserva.
- **Dependencias:** id_reserva → id_libro, id_socio, fecha_reserva, estado.
- **No es dependencia:** (id_socio, id_libro) → … El índice único parcial solo impide **dos reservas vigentes** del mismo socio y libro; en el historial puede haber varias.
- **3FN y FNBC:** sí.

## 11. multas
- **Claves candidatas:** id_multa (PK) y (id_prestamo, motivo) (UNIQUE).
- **Dependencias:**
  - id_multa → id_prestamo, monto, motivo, estado, fecha_generacion, fecha_pago.
  - (id_prestamo, motivo) → id_multa, monto, estado, fecha_generacion, fecha_pago.
- **Monto de atraso:** se calcula con los días de retraso × $1.000, pero se **guarda** el valor cobrado en ese momento. Si cambia la tarifa, las multas ya generadas no cambian. Igual que el plazo del préstamo, es una política y no una dependencia del esquema.
- **3FN y FNBC:** los dos determinantes son claves.

## 12. auditoria
- **Clave:** id_auditoria.
- **Dependencias:** id_auditoria → tabla, operacion, id_registro, datos_antes, datos_despues, usuario_bd, fecha_hora.
- **Columnas JSONB:** guardan una copia de la fila completa como **un solo valor** (una foto para la bitácora). Nunca se consultan ni se modifican por partes en la lógica del negocio, así que no rompen la 1FN en la práctica.
- **3FN y FNBC:** sí.
