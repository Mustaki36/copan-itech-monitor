/* Catálogo de activos y asignaciones de printers. */
(() => {
  'use strict';

  const byId = id => document.getElementById(id);
  const api = window.__itechCatalogAPI;
  const form = byId('catalog-edit-form');
  const assignment = byId('printer-assignment-form');
  const printerSelect = assignment.elements.printerId;
  const risSelect = assignment.elements.risId;
  const catalogStatus = byId('catalog-status');
  const assignmentStatus = byId('assignment-status');
  const dateFormat = new Intl.DateTimeFormat('es-PR', {
    timeZone: 'America/Puerto_Rico', dateStyle: 'medium', timeStyle: 'short'
  });
  let state = null, owner = null, ticket = 0, accountEpoch = 0, working = false;
  let draft = null, selection = null;

  function node(tag, value) {
    const el = document.createElement(tag);
    if (value !== undefined) el.textContent = value;
    return el;
  }
  function action(label, run) {
    const el = node('button', label);
    el.type = 'button';
    el.onclick = run;
    return el;
  }
  function date(value) {
    return value && Number.isFinite(Date.parse(value)) ? dateFormat.format(new Date(value)) : 'Sin fecha verificada';
  }
  const archived = row => String(row.archived) === 'true';
  const sortBy = key => (a, b) => String(a[key]).localeCompare(String(b[key]), 'es', {numeric: true});
  const currentRows = () => state?.assignments || [];
  const current = id => currentRows().find(row => row.printerId === id && !row.endedAt);
  const context = () => api?.context();

  function available() {
    const c = context();
    return !!state && !!c && c.owner === owner && c.revision === state.revision &&
      !c.busy && !c.pending && !c.invalidJournal && !working && navigator.onLine !== false;
  }
  function closeEditor() {
    draft = null;
    form.reset();
    form.hidden = true;
  }
  function edit(kind, row) {
    if (!available() || !state.canManage) return;
    closeEditor();
    const pr = kind === 'pr';
    draft = {kind, id: row?.recordId, revision: state.revision};
    form.hidden = false;
    byId('catalog-edit-title').textContent = (row ? 'Editar ' : 'Registrar ') + (pr ? 'printer PR' : 'máquina RIS');
    byId('catalog-code-label').textContent = pr ? 'Identificador permanente del printer (PR)' : 'Código de máquina (RIS)';
    form.elements.code.value = row ? (pr ? row.machine : row.code) : '';
    form.elements.code.readOnly = !!row;
    form.elements.code.pattern = row ? '' : pr ? 'PR-[0-9]{1,30}' : '[0-9]{1,30}';
    if (row) form.elements.code.removeAttribute('pattern');
    form.elements.code.title = pr ? 'PR seguido de guion y número, por ejemplo PR-300.' : 'Número RIS, por ejemplo 039.';
    form.elements.code.placeholder = pr ? 'PR-300' : '039';
    byId('catalog-ris-label').hidden = pr;
    byId('catalog-pr-model').hidden = !pr;
    byId('catalog-pr-serial').hidden = !pr;
    form.elements.model.required = pr;
    form.elements.label.value = row?.label || '';
    form.elements.model.value = row?.model || '';
    form.elements.serial.value = row?.serial || '';
    catalogStatus.textContent = '';
    (row ? (pr ? form.elements.model : form.elements.label) : form.elements.code).focus();
  }
  function choosePrinter(id) {
    printerSelect.value = id;
    selection = null;
    risSelect.value = '';
    assignmentStatus.textContent = '';
    drawAssignment();
  }
  function showPrinter(id) {
    const panel = byId('p-printer');
    if (panel.hidden) document.querySelector('button[aria-controls="p-printer"]').click();
    choosePrinter(id);
    printerSelect.focus();
  }
  function changes(card, row) {
    if (!Array.isArray(row.history) || !row.history.length) return;
    const details = node('details');
    details.append(node('summary', 'Historial de cambios de la ficha (' + row.history.length + ')'));
    for (const change of row.history) {
      const prev = change.previous || {};
      const fields = [prev.machine, prev.code, prev.label, prev.model, prev.serial, prev.ris && 'RIS ' + prev.ris];
      if (Object.hasOwn(prev, 'archived')) fields.push(archived(prev) ? 'Archivado' : 'Activo');
      const reason = change.reason || {ris_edit:'Edición de la ficha RIS',ris_archive:'Cambio de estado del RIS'}[change.action];
      details.append(node('p', [date(change.changedAt), reason, change.actor && 'Responsable ' + change.actor, ...fields].filter(Boolean).join(' · ')));
    }
    card.append(details);
  }
  function drawCatalog() {
    const list = byId('catalog-list');
    list.replaceChildren();
    const canManage = state?.canManage === true;
    for (const id of ['catalog-new-ris','catalog-new-pr']) {
      byId(id).hidden = !canManage;
      byId(id).disabled = !available();
    }
    if (!state) return;
    const query = byId('catalog-search').value.trim().toLocaleLowerCase('es');
    const includeArchived = byId('catalog-archived').checked;
    const revision = state.revision;
    for (const kind of ['ris', 'pr']) {
      const pr = kind === 'pr';
      const rows = (pr ? state.printers : state.ris).filter(row =>
        (includeArchived || !archived(row)) &&
        [row.code,row.label,row.machine,row.model,row.serial,row.ris].some(value =>
          String(value || '').toLocaleLowerCase('es').includes(query))
      ).sort(sortBy(pr ? 'machine' : 'code'));
      list.append(node('h3', (pr ? 'Printers PR' : 'Máquinas RIS') + ' (' + rows.length + ')'));
      if (!rows.length) list.append(node('p', 'Sin equipos para esta selección.'));
      for (const row of rows) {
        const card = node('article'), buttons = node('div');
        buttons.className = 'catalog-actions';
        card.append(node('h4', pr ? row.machine : 'RIS ' + row.code));
        if (pr) card.append(node('p', [row.model, row.serial && 'Serie ' + row.serial,
          row.ris ? 'RIS actual ' + row.ris : 'Sin asignación'].filter(Boolean).join(' · ')));
        else if (row.label) card.append(node('p', row.label));
        if (archived(row)) card.append(node('p', canManage ? 'Archivado · Reactiva el equipo para editar su ficha.' : 'Archivado'));
        if (pr) buttons.append(action('Ver asignaciones', () => showPrinter(row.recordId)));
        if (canManage) {
          const editButton = action('Editar ficha', () => edit(kind, row));
          editButton.disabled = !available() || archived(row);
          const archiveButton = action((archived(row) ? 'Reactivar ' : 'Archivar ') + (pr ? 'equipo' : 'máquina RIS'), () => {
            if (!available() || !confirm('¿' + archiveButton.textContent + ' ' + (pr ? row.machine : row.code) + '?')) return;
            void run(catalogStatus, () => pr ?
              window.__itechPrinterArchive(row.recordId, !archived(row), revision) :
              api.mutate({action:'ris_archive', id:row.recordId, archived:!archived(row)}, revision));
          });
          archiveButton.disabled = !available();
          buttons.append(editButton, archiveButton);
        }
        if (pr) window.__itechModuleUI?.cleanupControl?.(buttons, 'printer', row, catalogStatus);
        card.append(buttons);
        changes(card, row);
        list.append(card);
      }
    }
  }
  function setOptions(select, label, rows, key, describe) {
    const selected = select.value;
    select.replaceChildren(new Option(label, ''));
    for (const row of rows) select.add(new Option(describe(row), row[key]));
    if (rows.some(row => row[key] === selected)) select.value = selected;
  }
  function drawAssignment() {
    const rows = [...(state?.printers || [])].sort(sortBy('machine'));
    setOptions(printerSelect, 'Seleccionar PR', rows, 'recordId', row => row.machine + (archived(row) ? ' · Archivado' : ''));
    const printer = rows.find(row => row.recordId === printerSelect.value);
    const active = printer && current(printer.recordId);
    const activeRis = active?.ris || printer?.ris || '';
    const controls = byId('assignment-controls'), details = byId('assignment-details'), history = byId('assignment-history');
    controls.hidden = !printer || archived(printer) || !state?.canAssign;
    details.replaceChildren();
    history.replaceChildren();
    const destinations = (state?.ris || []).filter(row => !archived(row) && row.code !== activeRis).sort(sortBy('code'));
    setOptions(risSelect, 'Seleccionar RIS', destinations, 'recordId', row => 'RIS ' + row.code + (row.label ? ' · ' + row.label : ''));
    if (!printer) {
      selection = null;
      risSelect.value = '';
      return;
    }
    if (selection && (selection.id !== printer.recordId || selection.origin !== activeRis || !risSelect.value)) {
      selection = null;
      risSelect.value = '';
      assignmentStatus.textContent = 'La asignación cambió. Revisa el RIS actual y selecciona el destino.';
    }
    details.append(node('p', 'PR permanente · ' + printer.machine),
      node('p', 'RIS actual · ' + (activeRis || 'Sin asignar')),
      node('p', 'Estado · ' + (archived(printer) ? 'Archivado' : activeRis ? 'Asignado' : 'Disponible para asignación')));
    if (activeRis) details.append(node('p', 'Fecha de instalación · ' + date(active?.startedAt)));
    const submit = assignment.querySelector('button[type=submit]');
    submit.textContent = activeRis ? 'Confirmar traslado' : 'Confirmar asignación';
    submit.disabled = !available() || !risSelect.value || !selection;
    risSelect.disabled = !available() || !destinations.length;
    if (state && !state.canAssign) details.append(node('p', 'Consulta de asignaciones. Se requiere un técnico o supervisor autorizado para confirmar traslados.'));
    if (!controls.hidden && !destinations.length) details.append(node('p', 'No hay otro RIS activo disponible.'));
    history.append(node('h3', 'Historial de asignaciones'));
    const records = currentRows().filter(row => row.printerId === printer.recordId).sort((a,b) =>
      (Date.parse(b.startedAt || b.observedAt) || 0) - (Date.parse(a.startedAt || a.observedAt) || 0));
    if (!records.length) { history.append(node('p', 'Sin asignaciones documentadas.')); return; }
    const timeline = node('ol');
    for (const row of records) {
      const entry = node('li');
      const heading = row.source === 'legacy_observed' ? 'Asignación observada · RIS ' + row.ris :
        row.fromRis ? 'Traslado · RIS ' + row.fromRis + ' → RIS ' + row.ris : 'Asignación inicial · RIS ' + row.ris;
      entry.append(node('strong', heading), node('p','Instalación · ' + date(row.startedAt)),
        node('p',row.endedAt ? 'Fin · ' + date(row.endedAt) : 'Vigente'));
      if (row.source === 'legacy_observed' && row.observedAt) entry.append(node('p','Observada el ' + date(row.observedAt)));
      if (row.actor) entry.append(node('p','Registrado por · ' + row.actor));
      timeline.append(entry);
    }
    history.append(timeline);
  }
  function draw() {
    drawCatalog();
    drawAssignment();
    form.querySelector('button[type=submit]').disabled = !available() || !state?.canManage;
    updateRecovery();
  }
  function updateRecovery() {
    const c = context();
    for (const id of ['catalog-recover', 'assignment-recover']) {
      const recovery = byId(id);
      recovery.hidden = !c?.pending || !['catalog','printer_archive'].includes(c.pending.request?.action);
      recovery.disabled = working || !!c?.busy || navigator.onLine === false;
    }
  }
  async function refresh() {
    if (!owner || owner !== context()?.owner) return;
    const attempt = ++ticket;
    try {
      const next = await api.state();
      if (attempt !== ticket || owner !== context()?.owner) return;
      state = next;
      if (!state.canManage) closeEditor();
      draw();
    } catch (err) {
      if (attempt !== ticket || owner !== context()?.owner) return;
      state = null;
      catalogStatus.textContent = assignmentStatus.textContent = 'Catálogo no disponible. ' + err.message;
      draw();
    }
  }
  function session() {
    ++ticket;
    ++accountEpoch;
    owner = context()?.owner || null;
    state = null;
    working = false;
    selection = null;
    closeEditor();
    assignment.reset();
    byId('catalog-search').value = '';
    byId('catalog-archived').checked = false;
    catalogStatus.textContent = assignmentStatus.textContent = '';
    draw();
    if (owner) void refresh();
  }
  async function run(status, execute, after) {
    const account = owner, identity = context(), start = accountEpoch;
    const sameSession = () => start === accountEpoch && context()?.owner === account && owner === account;
    if (!account || identity?.owner !== account || working) return;
    working = true;
    status.textContent = 'Verificando operación…';
    draw();
    try {
      const result = await execute();
      if (!sameSession()) return;
      if (after) after();
      await refresh();
      if (!sameSession()) return;
      status.textContent = 'Operación confirmada · R' + result.result.revision + (result.refreshed ? '' : ' · Recarga los datos del servidor.');
    } catch (err) {
      if (sameSession()) {
        await refresh();
        if (sameSession()) status.textContent = err.message;
      }
    } finally {
      if (sameSession()) { working = false; draw(); }
    }
  }
  byId('catalog-refresh').onclick = refresh;
  byId('assignment-refresh').onclick = refresh;
  byId('catalog-new-ris').onclick = () => edit('ris');
  byId('catalog-new-pr').onclick = () => edit('pr');
  byId('catalog-cancel').onclick = closeEditor;
  byId('catalog-search').oninput = drawCatalog;
  byId('catalog-archived').onchange = drawCatalog;
  form.onsubmit = event => {
    event.preventDefault();
    if (!draft || !available() || !state.canManage) return;
    if (draft.revision !== state.revision) {
      catalogStatus.textContent = 'Otro usuario actualizó los datos. Vuelve a abrir la ficha antes de guardar.';
      return;
    }
    const {kind,id,revision} = draft;
    const request = {action:kind + (id ? '_edit' : '_create')};
    if (id) request.id = id;
    else request.code = form.elements.code.value.trim();
    if (kind === 'ris') request.label = form.elements.label.value.trim();
    else {
      request.model = form.elements.model.value.trim();
      request.serial = form.elements.serial.value.trim();
    }
    void run(catalogStatus, () => api.mutate(request, revision), closeEditor);
  };
  printerSelect.onchange = () => choosePrinter(printerSelect.value);
  risSelect.onchange = () => {
    const printer = state?.printers.find(row => row.recordId === printerSelect.value);
    selection = printer && risSelect.value ? {
      id:printer.recordId, risId:risSelect.value, origin:current(printer.recordId)?.ris || printer.ris || '', revision:state.revision
    } : null;
    drawAssignment();
  };
  assignment.onsubmit = event => {
    event.preventDefault();
    if (!available() || !state.canAssign || !selection || !risSelect.value) return;
    if (selection.revision !== state.revision) {
      risSelect.value = '';
      selection = null;
      drawAssignment();
      assignmentStatus.textContent = 'Hay una revisión nueva. Revisa el PR y vuelve a seleccionar el destino.';
      return;
    }
    const {id,risId,origin,revision} = selection;
    const printer = state.printers.find(row => row.recordId === id);
    const ris = state.ris.find(row => row.recordId === risId);
    if (!printer || !ris || archived(printer) || archived(ris)) return;
    const question = origin ? '¿Trasladar ' + printer.machine + ' del RIS ' + origin + ' al RIS ' + ris.code + '?' :
      '¿Asignar ' + printer.machine + ' al RIS ' + ris.code + '?';
    if (confirm(question)) void run(assignmentStatus, () => api.mutate({action:'assign',id,risId}, revision), () => {
      selection = null; risSelect.value = '';
    });
  };
  byId('catalog-recover').onclick = () => void run(catalogStatus, () => api.recover());
  byId('assignment-recover').onclick = () => void run(assignmentStatus, () => api.recover());
  window.__itechCatalogUI = {refresh,session};
  session();
})();
