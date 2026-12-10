# Gestión de RIS y PR · v0.02.4-dev

**AUD-PR-001**. Un RIS identifica la máquina completa. Un PR identifica permanentemente un printer, otro equipo o un conjunto de esa máquina. Un RIS admite varios PR. Cada PR puede tener una sola asignación vigente. El código y el UUID del PR se conservan cuando cambia de RIS.

## Registrar y clasificar

1. En **Gestión de RIS y PR**, un supervisor puede abrir **Administrar tipos de PR** para crear un tipo de equipo o conjunto. Los tipos iniciales son Printer, Equipo y Conjunto. La clasificación **Printer** identifica los equipos que usan el módulo especializado.
2. En **Registrar PR**, escribe el identificador, elige el tipo y completa los datos del equipo. Los ceros iniciales forman parte del código. Para un printer se requiere el modelo.
3. Para localizar el registro, busca por RIS, PR, tipo, modelo o serie. La ficha del RIS muestra los PR vinculados. Los registros archivados se pueden consultar mediante **Incluir equipos archivados**.

## Asignación y traslado

En **Asignaciones de PR**, un técnico o supervisor autorizado selecciona el PR y el RIS de destino. Comprueba el origen antes de confirmar. Al trasladar un PR, los demás PR de esa máquina conservan su asignación. En **Gestión de Printers** se puede hacer la misma operación con un PR de tipo Printer. El sistema obtiene ese subconjunto del catálogo maestro.

El historial conserva el identificador de la asignación, el origen, el destino y el intervalo documentado. Si otra sesión cambió la revisión, vuelve a consultar la ficha antes de confirmar. Si la respuesta se interrumpe, utiliza **Recuperar operación pendiente** con la misma cuenta. La recuperación reutiliza el identificador de la solicitud.

## Consultas de mantenimiento e inventario

En **Centro de Reportes**, el **Catálogo maestro de PR** muestra el tipo de cada equipo. Los reportes de asignaciones y traslados abarcan todos los tipos de PR. Para investigar una intervención pasada, consulta su RIS registrado en el evento (`risAtEvent`). Un traslado posterior no modifica ese dato. Los reportes de ejecución PM distinguen el RIS planificado, el de la intervención y el actual cuando están documentados.

Las lecturas y reemplazos de módulos i-Tech se realizan sobre printers activos. Los movimientos del catálogo actualizan la ubicación del PR. Las cantidades de repuestos cambian mediante las operaciones de inventario correspondientes.

## Despliegue

La [migración de tipos](../db/pr-types-v024.sql) se aplica una vez, en una transacción, sobre el catálogo v0.02.3-dev. Los PR del catálogo anterior conservan su identidad y reciben la clasificación Printer por su procedencia. Ejecutar las pruebas de aceptación sobre una base aislada. Antes y después del despliegue comparar las identidades, asignaciones, eventos, cuentas, permisos y registros operativos. Si la migración falla, la transacción se revierte. La [recuperación previa al uso](../db/pr-types-v024-rollback.sql) comprueba el punto de control antes de restaurar el esquema anterior. Una corrección posterior a operaciones reales debe conservar los registros y recibos ya confirmados.
