# Diccionario de datos — Sistema de Biblioteca de la Facultad

Entrega 3 · Base de Datos I · PostgreSQL 16. Verificado contra el catálogo de la base (`information_schema`) después de ejecutar las migraciones 001–008.

Columnas: **Atributo** · **Tipo** · **Restricciones** (PK, FK, UNIQUE, CHECK) · **Valores** (Not null / Null, default, dominio, derivado) · **Descripción**.

## 1. autores

Personas que escriben los libros del catálogo (principales o coautores).

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_autor | SERIAL | PK | Not null · autoincremental | Identificador del autor. |
| nombre | VARCHAR(150) | CHECK no vacío | Not null | Nombre completo del autor. |
| nacionalidad | VARCHAR(60) | — | Null (puede no conocerse) | País de origen del autor. |

## 2. libros

Obra bibliográfica (título). Cada libro tiene exactamente un autor principal.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_libro | SERIAL | PK | Not null · autoincremental | Identificador del libro. |
| id_autor_principal | INTEGER | FK → autores(id_autor) · ON DELETE RESTRICT | Not null | Autor que firma en primer lugar. |
| titulo | VARCHAR(200) | CHECK no vacío | Not null | Título de la obra. |
| genero | VARCHAR(60) | — | Null | Género o área (Novela, Ingeniería…). |
| editorial | VARCHAR(100) | — | Null | Casa editorial. |
| anio_publicacion | SMALLINT | CHECK BETWEEN 1450 AND 2100 | Null · 1450–2100 | Año de publicación. |

## 3. libro_coautores

Tabla intermedia de la relación muchos a muchos Libro–Autor (coautores).

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_libro | INTEGER | PK (compuesta) · FK → libros · ON DELETE CASCADE | Not null | Libro. |
| id_autor | INTEGER | PK (compuesta) · FK → autores · ON DELETE RESTRICT | Not null | Coautor. |
| orden | SMALLINT | CHECK ≥ 2 · UNIQUE (id_libro, orden) | Not null · 2, 3, 4… | Posición de firma (la 1 es del autor principal). |

## 4. ejemplares

Copia física de un libro. Entidad débil: se identifica por su libro y un consecutivo.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_libro | INTEGER | PK (compuesta) · FK → libros · ON DELETE CASCADE | Not null | Libro al que pertenece. |
| num_ejemplar | SMALLINT | PK (compuesta) · CHECK > 0 | Not null · 1, 2, 3… | Consecutivo del ejemplar dentro del libro. |
| estado | VARCHAR(20) | CHECK dominio | Not null · default 'disponible' · {disponible, prestado, reparacion, baja} | Situación del ejemplar. 'prestado' lo mantienen los disparadores T2/T3 (redundancia controlada). |

## 5. socios

Superclase de la especialización disjunta y total de los usuarios que piden préstamos.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_socio | SERIAL | PK · UNIQUE (id_socio, tipo_socio) | Not null · autoincremental | Identificador del socio. |
| nombre | VARCHAR(150) | CHECK no vacío | Not null | Nombre completo. |
| tipo_socio | VARCHAR(20) | CHECK dominio | Not null · {estudiante, docente} | Discriminante de la especialización. |
| codigo_institucional | VARCHAR(20) | UNIQUE (clave candidata) | Not null | Código de la universidad (carné). |

## 6. estudiantes

Subclase de socios: datos propios de los estudiantes.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_socio | INTEGER | PK · FK (id_socio, tipo_socio) → socios · ON DELETE CASCADE | Not null | Mismo identificador del socio. |
| tipo_socio | VARCHAR(20) | CHECK = 'estudiante' | Not null · default 'estudiante' · constante | Garantiza la disyunción a través de la FK compuesta. |
| programa | VARCHAR(100) | — | Not null | Programa académico. |
| semestre | SMALLINT | CHECK BETWEEN 1 AND 12 | Not null · 1–12 | Semestre que cursa. |

## 7. docentes

Subclase de socios: datos propios de los docentes.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_socio | INTEGER | PK · FK (id_socio, tipo_socio) → socios · ON DELETE CASCADE | Not null | Mismo identificador del socio. |
| tipo_socio | VARCHAR(20) | CHECK = 'docente' | Not null · default 'docente' · constante | Garantiza la disyunción a través de la FK compuesta. |
| departamento | VARCHAR(100) | — | Not null | Departamento académico. |
| tipo_vinculacion | VARCHAR(20) | CHECK dominio | Not null · {planta, catedra, ocasional} | Tipo de contrato. |

## 8. bibliotecarios

Personal de la biblioteca que registra los préstamos.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_bibliotecario | SERIAL | PK | Not null · autoincremental | Identificador del bibliotecario. |
| nombre | VARCHAR(150) | CHECK no vacío | Not null | Nombre completo. |

## 9. prestamos

Préstamo de un ejemplar a un socio. Resuelve la relación M:N Socio–Ejemplar y guarda el historial.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_prestamo | SERIAL | PK | Not null · autoincremental | Identificador del préstamo. |
| id_libro | INTEGER | FK (id_libro, num_ejemplar) → ejemplares · RESTRICT | Not null | Libro del ejemplar prestado. |
| num_ejemplar | SMALLINT | FK (id_libro, num_ejemplar) → ejemplares · RESTRICT · índice único parcial: un solo préstamo activo por ejemplar | Not null | Ejemplar prestado. |
| id_socio | INTEGER | FK → socios · RESTRICT | Not null | Socio que recibe el préstamo. |
| id_bibliotecario | INTEGER | FK → bibliotecarios · RESTRICT | Not null | Quien registró el préstamo. |
| fecha_prestamo | DATE | — | Not null · default CURRENT_DATE | Fecha de entrega. |
| fecha_devolucion_esperada | DATE | CHECK > fecha_prestamo | Not null · fecha_prestamo + 15 días (lo calcula SP1) | Fecha límite de devolución. |
| fecha_devolucion_real | DATE | CHECK ≥ fecha_prestamo | Null = préstamo activo | Fecha en que se devolvió. |

## 10. reservas

Solicitud de un libro sin ejemplares disponibles. Resuelve la relación M:N Socio–Libro.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_reserva | SERIAL | PK | Not null · autoincremental | Identificador de la reserva. |
| id_libro | INTEGER | FK → libros · RESTRICT | Not null | Libro reservado. |
| id_socio | INTEGER | FK → socios · CASCADE · índice único parcial: una reserva vigente por socio y libro | Not null | Socio que reserva. |
| fecha_reserva | DATE | — | Not null · default CURRENT_DATE | Fecha de la solicitud (define el turno). |
| estado | VARCHAR(25) | CHECK dominio | Not null · default 'pendiente' · {pendiente, disponible_para_retiro, cancelada, completada} | Situación de la reserva; T3 y SP1 la actualizan. |

## 11. multas

Cobro por atraso o daño asociado a un préstamo.

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_multa | SERIAL | PK | Not null · autoincremental | Identificador de la multa. |
| id_prestamo | INTEGER | FK → prestamos · RESTRICT · UNIQUE (id_prestamo, motivo) | Not null | Préstamo que originó la multa. |
| monto | NUMERIC(10,2) | CHECK > 0 | Not null · atraso: días × $1.000 (derivado, lo calcula T3) | Valor en pesos. |
| motivo | VARCHAR(20) | CHECK dominio | Not null · {atraso, dano} | Causa de la multa. |
| estado | VARCHAR(20) | CHECK dominio · CHECK pago coherente | Not null · default 'pendiente' · {pendiente, pagada} | Situación del cobro. |
| fecha_generacion | DATE | — | Not null · default CURRENT_DATE | Fecha en que se generó. |
| fecha_pago | DATE | CHECK: no null si y solo si está pagada; ≥ fecha_generacion | Null mientras esté pendiente | Fecha de pago. |

## 12. auditoria

Registro automático de cambios en préstamos, multas y reservas (disparador T6).

| Atributo | Tipo | Restricciones | Valores | Descripción |
|---|---|---|---|---|
| id_auditoria | BIGSERIAL | PK | Not null · autoincremental | Identificador del registro. |
| tabla | VARCHAR(30) | — | Not null · {prestamos, multas, reservas} | Tabla modificada (TG_TABLE_NAME). |
| operacion | VARCHAR(10) | CHECK dominio | Not null · {INSERT, UPDATE, DELETE} | Tipo de cambio (TG_OP). |
| id_registro | INTEGER | — | Not null | Clave de la fila modificada. |
| datos_antes | JSONB | CHECK coherente con la operación | Null en INSERT | Fila completa antes del cambio. |
| datos_despues | JSONB | CHECK coherente con la operación | Null en DELETE | Fila completa después del cambio. |
| usuario_bd | VARCHAR(63) | — | Not null · default current_user | Usuario de la base que hizo el cambio. |
| fecha_hora | TIMESTAMPTZ | — | Not null · default now() | Momento exacto del cambio. |

## 13. Atributos derivados

No se guardan en ninguna tabla: se calculan con funciones (migración 007) o con la vista `vw_disponibilidad_libros` (migración 006).

| Atributo | Tipo | Se obtiene de | Valores | Cálculo |
|---|---|---|---|---|
| dias_retraso | INTEGER | fn_dias_retraso(id_prestamo, fecha) | Derivado | max(fecha_devolucion_real o fecha − fecha_devolucion_esperada, 0). |
| deuda_pendiente | NUMERIC(12,2) | fn_deuda_socio(id_socio) | Derivado | Suma de las multas pendientes del socio (prestamos ⋈ multas). |
| prestamos_activos | INTEGER | fn_prestamos_activos(id_socio) | Derivado | Préstamos del socio sin fecha de devolución real. |
| total_ejemplares | BIGINT | vw_disponibilidad_libros | Derivado | Ejemplares del libro que no están dados de baja. |
| disponibles | BIGINT | vw_disponibilidad_libros | Derivado | Ejemplares en estado 'disponible'. |
| prestados | BIGINT | vw_disponibilidad_libros | Derivado | Ejemplares en estado 'prestado'. |
| en_reparacion | BIGINT | vw_disponibilidad_libros | Derivado | Ejemplares en estado 'reparacion'. |
