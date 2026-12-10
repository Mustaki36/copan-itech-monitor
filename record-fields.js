/* Shared display vocabulary for stored workspace records and report exports. */
(() => {
  'use strict';
  const fields = {
    machine: 'PR', equipment: 'PR', ris: 'RIS', currentPrType: 'Tipo de PR actual',
    typeId: 'Identificador del tipo de PR', isPrinter: 'Clasificado como printer',
    risAtEvent: 'RIS de la intervención', currentRis: 'RIS actual', printerId: 'Identidad permanente del PR',
    orderId: 'Orden de mantenimiento', plan: 'Plan de mantenimiento', plannedRis: 'RIS planificado',
    pmAction: 'Actividad PM', pmTask: 'Identificador de tarea', pmResult: 'Resultado de inspección',
    pmEvidence: 'Evidencia', pmActor: 'Responsable de la actividad',
    fromRis: 'RIS de origen', assignedRis: 'RIS asignado', startedAt: 'Inicio de la asignación (AST)',
    endedAt: 'Fin de la asignación (AST)', observedAt: 'Asignación constatada (AST)', actor: 'Usuario que registró la asignación',
    assignmentOrigin: 'Origen de la asignación', assignmentStatus: 'Estado de asignación', model: 'Modelo', serial: 'Número de serie',
    part: 'SP / Número de parte', category: 'Categoría', categoryId: 'Identificador de categoría',
    description: 'Descripción', quantity: 'Cantidad disponible', location: 'Ubicación del SP',
    locationDetail: 'Número de gaveta', drawer: 'Número de gaveta', locker: 'Locker',
    storageLocationId: 'Identificador de ubicación física', archived: 'Archivado',
    stockStatus: 'Estado de la ubicación', printerStatus: 'Estado del equipo',
    old: 'Módulo retirado', new: 'Módulo instalado', stockPart: 'SP del módulo',
    stockSource: 'Origen del módulo nuevo', inventoryStockRecordId: 'Identificador del registro de inventario',
    remaining: 'Vida restante (%)', state: 'Estado', tech: 'Técnico', notes: 'Observaciones',
    recordId: 'Identificador de registro', inventoryOperationId: 'Identificador de movimiento',
    moduleId: 'Identificador del módulo físico', moduleCycleId: 'Identificador del ciclo',
    moduleSerial: 'Serie del módulo', previousCycle: 'Ciclo retirado', cycleStatus: 'Estado del ciclo',
    installedOn: 'Fecha real de instalación', installedTime: 'Hora real de instalación (AST)',
    installedAt: 'Instalación confirmada (AST)', cycleEndedAt: 'Fin del ciclo (AST)',
    cancelKind: 'Tipo de anulación', cancelReason: 'Motivo de anulación',
    cancelReference: 'Referencia de anulación', cancelledAt: 'Anulación (AST)',
    date: 'Fecha de registro', updatedAt: 'Última actualización', changedAt: 'Fecha del cambio',
    occurred_at: 'Fecha y hora (AST)', kind: 'Tipo de movimiento', before_qty: 'Saldo anterior',
    delta: 'Movimiento', after_qty: 'Saldo resultante', actor_name: 'Usuario', reason: 'Motivo',
    voidedAt: 'Fecha de anulación', storageCode: 'Código de ubicación',
    reference: 'Referencia', revision: 'Revisión', operation_id: 'Identificador de movimiento',
    reverse_of: 'Reversión de'
  };
  function label(key) {
    return fields[key] ?? key.replace(/_/g, ' ').replace(/([a-z])([A-Z])/g, '$1 $2')
      .replace(/^./, first => first.toUpperCase());
  }
  const sections = Object.freeze({printer:'Equipos', inspection:'Inspecciones', inventory:'Inventario', replacement:'Reemplazos'});
  const vocabulary = Object.freeze({label, sections});
  if (typeof module === 'object' && module.exports) module.exports = vocabulary;
  else window.itechRecordFields = vocabulary;
})();
