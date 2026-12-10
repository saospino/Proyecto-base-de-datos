Sistema de Gestión de Biblioteca Universitaria

Proyecto Integrador — Diseño de Bases de Datos Facultad — Gestión de préstamos, devoluciones, reservas y multas de material bibliográfico.

Integrantes:
Dair Quintero Ortiz
Reinaldo Padilla Pedroza
Sebastián Andrés Ospino Florez

 Descripción del proyecto.
La biblioteca de la Facultad presta libros y material bibliográfico a estudiantes y docentes de los diferentes programas. Actualmente el registro de préstamos, devoluciones e inventario de ejemplares se lleva en una hoja de cálculo compartida, lo que genera inconsistencias en la disponibilidad real de los ejemplares, falta de control sobre socios con préstamos vencidos o multas pendientes, reservas que se pierden o duplican, y ausencia de un historial confiable de uso del material.

El sistema propuesto permite:

. Registrar el catálogo (libros, autores, ejemplares físicos con su estado).
. Gestionar socios (estudiantes y docentes) y bibliotecarios.
. Controlar préstamos y devoluciones garantizando que un ejemplar no se preste dos veces a la vez.
. Gestionar reservas solo cuando corresponda.
. Calcular y registrar multas por retraso o daño.
. Producir reportes básicos (ejemplares disponibles, socios en mora, libros más prestados).

## Entrega 3

Temas aplicados: JOIN y álgebra relacional, dependencias funcionales, normalización, procedimientos almacenados, disparadores, transacciones y niveles de aislamiento. Además, diccionario de datos y documentación en formato IEEE.

| Carpeta / archivo | Contenido |
|---|---|
| `migraciones/007_funciones_y_procedimientos.sql` | 6 funciones y 4 procedimientos almacenados (préstamo, devolución, pago de multa, reserva) |
| `migraciones/008_disparadores.sql` | 6 disparadores y la tabla `auditoria` |
| `consultas/joins_algebra_relacional.sql` | 16 consultas con JOIN, cada una con su pregunta del negocio y su expresión en álgebra relacional (J15: condición sobre la tabla derecha en el ON) |
| `normalizacion/normalizacion.sql` | De la hoja de cálculo (FN0) a FNBC, con las dependencias funcionales comprobadas en SQL |
| `normalizacion/dependencias_por_tabla.md` | Clave, dependencias funcionales, 3FN y FNBC de cada una de las 12 tablas |
| `transacciones/` | 01 ACID y SAVEPOINT · 02 niveles de aislamiento con dos sesiones · 03 restaurar datos · 04 guion con tres transacciones (COMMIT, ROLLBACK y ROLLBACK TO SAVEPOINT) |
| `pruebas/demo_procedimientos_disparadores.sql` | Recorrido completo de procedimientos y disparadores (termina en ROLLBACK) |
| `pruebas/pruebas_disparadores.sql` | 15 operaciones que los disparadores y procedimientos deben rechazar |
| `diccionario/diccionario_datos.md` | Diccionario de datos (Atributo, Tipo, Restricciones, Valores) |
| `Documentación/Entrega 3/` | Artículo IEEE y diccionario de datos (docx y pdf) |

## Cómo construir la base desde cero

Requiere PostgreSQL 16 (sirve 14 o superior). Desde la carpeta del proyecto, en PowerShell:

```powershell
dropdb -U postgres --if-exists biblioteca
createdb -U postgres biblioteca
Get-ChildItem migraciones\*.sql | Sort-Object Name | ForEach-Object {
    psql -U postgres -d biblioteca -v ON_ERROR_STOP=1 -q -f $_.FullName }
psql -U postgres -d biblioteca -v ON_ERROR_STOP=1 -q -f datos\semilla.sql
```

El orden importa: primero todas las migraciones (001 a 008) y después la semilla.

Después, los guiones de comprobación en este orden (todos sobre la base recién construida):

```powershell
psql -U postgres -d biblioteca -f consultas\banco_consultas.sql
psql -U postgres -d biblioteca -f consultas\joins_algebra_relacional.sql
psql -U postgres -d biblioteca -f normalizacion\normalizacion.sql
psql -U postgres -d biblioteca -v ON_ERROR_STOP=0 -f pruebas\pruebas_restricciones.sql
psql -U postgres -d biblioteca -v ON_ERROR_STOP=0 -f pruebas\pruebas_disparadores.sql
psql -U postgres -d biblioteca -v ON_ERROR_STOP=0 -f pruebas\demo_procedimientos_disparadores.sql
psql -U postgres -d biblioteca -v ON_ERROR_STOP=0 -f transacciones\01_transacciones_acid.sql
psql -U postgres -d biblioteca -v ON_ERROR_STOP=0 -f transacciones\04_tres_transacciones.sql
```

Los guiones de `pruebas/` y `transacciones/01` terminan en ROLLBACK o son rechazados, así que no cambian los datos. Los errores que muestran son a propósito: cada uno es una regla que la base hace cumplir. `transacciones/04` va de último porque sus transacciones T1 y T3 confirman con COMMIT. Para repetirlo, primero ejecute `transacciones/03_restaurar.sql`. `transacciones/02` se hace a mano con dos ventanas (ver instrucciones en el archivo).

Los datos de prueba usan como fecha de referencia el 28 de octubre de 2026; por eso los procedimientos se llaman con esa fecha como último parámetro.
