# Preparación de publicación · Ciclo de módulos i-Tech

**Expediente** [Issue 11](https://github.com/Mustaki36/copan-itech-monitor/issues/11) · [PR 10](https://github.com/Mustaki36/copan-itech-monitor/pull/10). Base funcional revisada `c19841873f1a1a826d1a40e9080295a01a1012eb`. La aceptación en campo y la firma se registran en el [expediente de aceptación](FINAL-ACCEPTANCE-DOSSIER.md).

## Compatibilidad verificada el 10 de diciembre de 2026

Se consultaron exclusivamente los catálogos de PostgreSQL del proyecto empleado por `unified.js`. El servidor ejecutaba PostgreSQL 17. La tabla del workspace tiene `dataset jsonb`, `revision bigint` y `updated_by uuid`. La membresía dispone de `user_id uuid` y `active boolean`. Ambas tablas, la proyección individual, los dos libros de inventario y los catálogos de categorías y ubicaciones tienen RLS habilitada. Los dos triggers del workspace normalizan y persisten registros (v051) y validan el movimiento de inventario (v053). Las cuatro tablas privadas del candidato y las RPC públicas de módulos estaban ausentes en esa consulta.

| Contrato encontrado | Implementación coincidente en Git |
| --- | --- |
| Aplicación de inventario con ubicación de Storage y categoría | `db/storage-inventory-integration.sql` |
| Guard de inventario, historial y wrappers públicos | `supabase/migrations/20261209_itech_inventory_movements_v053.sql` |
| Persistencia de registros individuales | `supabase/migrations/20261209_itech_records_realtime.sql` |

La función de inventario desplegada ya contiene los cambios de categorías y Storage. Conservar esa implementación al habilitar el ciclo de módulos. Las RPC públicas existentes de inventario e historial son de tipo invocador y conceden ejecución al rol `authenticated`.

## Verificación previa en el destino aprobado

Ejecutar esta consulta de solo lectura antes de usar el paquete por primera vez. Deben aparecer seis filas con `coincide = true`. El hash identifica la versión del cuerpo SQL y los hashes se comparan además con las firmas, permisos y triggers de esta sección. Una diferencia requiere reconciliar el cambio con la versión candidata.

```sql
with esperado(firma, huella) as (values
  ('itech_private.inventory_apply_v053(uuid,jsonb)','c74dde1c4cf7fb06895ac2aeabe9d2ec'),
  ('itech_private.inventory_guard_v053()','a4469a4af5e9f0a5efde43e4c2b8a1cf'),
  ('itech_private.persist_workspace_records_v051()','f367cd476c3e182e4bfe460b02faece4'),
  ('itech_private.inventory_history_v053(bigint,integer,bigint,uuid)','3d790f947a77b80861ab322c8cd228d3'),
  ('public.itech_inventory_apply(uuid,jsonb)','da283b54f14d437a420cce96aaa64925'),
  ('public.itech_inventory_history(bigint,integer,bigint,uuid)','4d10cd5748e96df9e6a92c003c7ce3cc'))
select firma, coalesce(md5(p.prosrc) = huella, false) as coincide,
       p.prosecdef as ejecuta_como_propietario,
       has_function_privilege('anon', p.oid, 'EXECUTE') as acceso_anon,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as acceso_autenticado
from esperado left join pg_proc p on p.oid = to_regprocedure(firma)
order by firma;

select tgname, tgenabled, pg_get_triggerdef(oid)
from pg_trigger where tgrelid = 'public.itech_workspace'::regclass and not tgisinternal
order by tgname;
```

Los seis permisos de ejecución de `anon` deben resultar falsos. El rol `authenticated` ejecuta los cuatro métodos de aplicación e historial. El acceso directo a las funciones de trigger está revocado. Comprobar que los triggers `itech_persist_records_v051` y `zz_itech_inventory_guard_v053` están habilitados.

## Ensayo y recuperación

El job `database` crea `module_release_qa`, instala el esquema real y ejecuta la regresión transaccional y concurrente con registros sintéticos. El paso `bash tests/module-release-rehearsal.sh` toma un archivo `pg_dump` en formato custom, lo restaura con `pg_restore --single-transaction` en otra base local vacía y compara cantidades y huellas de todas las filas, definiciones de funciones, permisos efectivos, políticas RLS, triggers, índices, restricciones, secuencias y tablas de la publicación Realtime. El ensayo exige que existan movimientos, instalaciones y anulaciones. El archivo y la copia temporal se eliminan al terminar.

Antes de la intervención en un destino operacional, el operador autorizado debe disponer de un respaldo del destino y ensayar su lectura y restauración en un entorno aparte. Mantener los respaldos bajo los controles de acceso de COPAN. Registrar el identificador del respaldo, el SHA de la versión y el resultado de la restauración en el expediente interno.

## Orden de publicación

1. Confirmar la regresión de GitHub y la prueba de Supabase Auth / PostgREST sobre el SHA candidato. Registrar la aceptación de los 70 QR físicos, los dos dispositivos y cuentas, Excel de escritorio y la firma independiente conforme al expediente. PM conserva su propio dictamen.
2. Verificar los prerrequisitos de esquema y ausencia de una instalación parcial. Aplicar primero en un destino aislado con el contrato verificado. Para una primera instalación se ejecutan en orden `db/module-lifecycle-candidate.sql`, `db/module-cancellation-rpc-candidate.sql`, `db/module-identity-rpc-candidate.sql` y `db/module-rpc.sql`, usando `psql -X -v ON_ERROR_STOP=1` y cada archivo con `-f`. Cada archivo tiene su transacción; las RPC públicas se habilitan al confirmar el cuarto. Un error obliga a identificar qué transacciones se confirmaron antes de continuar.
3. Con la aceptación y autorización de publicación registradas, aplicar ese mismo orden en el destino, actualizar la caché de esquema de PostgREST y verificar las RPC con sesión autorizada. La lista privada `itech_private.lifecycle_supervisor_candidate` comienza vacía. El administrador del destino asigna únicamente las identidades de supervisores aprobadas por COPAN, que deben ser miembros activos. Los miembros activos pueden consultar el estado.
4. Publicar la interfaz del mismo SHA, verificar la versión efectiva del service worker en un navegador nuevo y la visualización del historial previo desde una cuenta autorizada. Registrar revisión y evidencia en el expediente.
5. Si la validación posterior falla, suspender operaciones nuevas del módulo y regresar la interfaz al SHA publicado previamente. Preservar el esquema y los movimientos ya confirmados. Para recuperar datos, restaurar primero el respaldo en un destino aislado y reconciliar los movimientos posteriores con el libro de inventario antes de autorizar cualquier intervención operacional.
