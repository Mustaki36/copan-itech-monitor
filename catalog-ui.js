/* Catálogo de máquinas RIS, equipos y conjuntos PR. */
(() => {
  'use strict';

  const byId = id => document.getElementById(id);
  const api = window.__itechCatalogAPI;
  const form = byId('catalog-edit-form');
  const typeForm = byId('catalog-type-form');
  const catalogStatus = byId('catalog-status');
  const dateFormat = new Intl.DateTimeFormat('es-PR', {
    timeZone: 'America/Puerto_Rico', dateStyle: 'medium', timeStyle: 'short'
  });
  let state = null, owner = null, ticket = 0, accountEpoch = 0, working = false;
  let draft = null, typeDraft = null;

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
  const types = () => state?.prTypes || [];
  const typeFor = row => types().find(type => type.recordId === row.typeId);
  const typeLabel = row => typeFor(row)?.label || 'Tipo sin identificar';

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
    closeTypeEditor();
    const pr = kind === 'pr';
    draft = {kind, id: row?.recordId, revision: state.revision};
    form.hidden = false;
    byId('catalog-edit-title').textContent = (row ? 'Editar ' : 'Registrar ') + (pr ? 'PR' : 'máquina RIS');
    byId('catalog-code-label').textContent = pr ? 'Identificador permanente del PR' : 'Código de máquina (RIS)';
    form.elements.code.value = row ? (pr ? row.machine : row.code) : '';
    form.elements.code.readOnly = !!row;
    form.elements.code.pattern = row ? '' : pr ? 'PR-[0-9]{1,30}' : '[0-9]{1,30}';
    if (row) form.elements.code.removeAttribute('pattern');
    form.elements.code.title = pr ? 'PR seguido de guion y número, por ejemplo PR-300.' : 'Número RIS, por ejemplo 039.';
    form.elements.code.placeholder = pr ? 'PR-300' : '039';
    byId('catalog-ris-label').hidden = pr;
    byId('catalog-pr-model').hidden = !pr;
    byId('catalog-pr-serial').hidden = !pr;
    byId('catalog-pr-type').hidden = !pr;
    const typeInput = form.elements.typeId;
    typeInput.disabled = !pr;
    typeInput.required = pr;
    setOptions(typeInput, 'Seleccionar tipo', types().filter(t => !archived(t) || t.recordId === row?.typeId).sort(sortBy('label')),
      'recordId', t => t.label);
    typeInput.value = pr && row ? row.typeId : '';
    updateModelRequirement();
    form.elements.label.value = row?.label || '';
    form.elements.model.value = row?.model || '';
    form.elements.serial.value = row?.serial || '';
    catalogStatus.textContent = '';
    (row ? (pr ? form.elements.model : form.elements.label) : form.elements.code).focus();
  }
  function updateModelRequirement() {
    const type = types().find(t => t.recordId === form.elements.typeId.value);
    form.elements.model.required = draft?.kind === 'pr' && type?.isPrinter === true;
  }
  function showAssignments(row) {
    const panel = row.isPrinter ? printerPanel : catalogPanel;
    if (row.isPrinter) {
      if (byId('p-printer').hidden) document.querySelector('button[aria-controls="p-printer"]').click();
    } else {
      byId('catalog-assignments').open = true;
    }
    panel.choose(row.recordId);
    panel.select.focus();
  }
  function closeTypeEditor() {
    typeDraft = null;
    typeForm.reset();
    typeForm.hidden = true;
  }
  function editType(type) {
    if (!available() || !state.canManage) return;
    closeEditor();
    typeDraft = {id:type?.recordId, revision:state.revision};
    byId('catalog-type-heading').textContent = type ? 'Editar nombre del tipo' : 'Nombre del nuevo tipo';
    typeForm.elements.label.value = type?.label || '';
    typeForm.hidden = false;
    typeForm.elements.label.focus();
  }
  function drawTypes() {
    const canManage = state?.canManage === true;
    const container = byId('catalog-types');
    container.hidden = !canManage;
    const list = byId('catalog-type-list');
    list.replaceChildren();
    if (!canManage) return;
    const revision = state.revision;
    byId('catalog-new-type').disabled = typeForm.querySelector('button[type=submit]').disabled = !available();
    for (const type of [...types()].sort(sortBy('label'))) {
      const entry = node('article'), buttons = node('div');
      buttons.className = 'catalog-actions';
      entry.append(node('h4', type.label));
      if (type.isPrinter) entry.append(node('p', 'Tipo utilizado en Gestión de Printers.'));
      if (archived(type)) entry.append(node('p', 'Archivado'));
      if (!type.isPrinter) {
        const rename = action('Editar nombre', () => editType(type));
        rename.disabled = !available() || archived(type);
        buttons.append(rename);
        const used = state.prs.some(pr => pr.typeId === type.recordId);
        const archive = action(archived(type) ? 'Reactivar tipo' : 'Archivar tipo', () => {
          if (!available() || !confirm('¿' + archive.textContent + ' «' + type.label + '»?')) return;
          void run(catalogStatus, () => api.mutate({action:'pr_type_archive',id:type.recordId,archived:!archived(type)},revision));
        });
        archive.disabled = !available() || (used && !archived(type));
        if (used && !archived(type)) entry.append(node('p', 'En uso por PR registrados.'));
        buttons.append(archive);
      }
      entry.append(buttons);
      list.append(entry);
    }
  }
  function changes(card, row) {
    if (!Array.isArray(row.history) || !row.history.length) return;
    const details = node('details');
    details.append(node('summary', 'Historial de cambios de la ficha (' + row.history.length + ')'));
    for (const change of row.history) {
      const prev = change.previous || {};
      const fields = [prev.machine, prev.code, prev.label, prev.typeLabel || (prev.typeId && typeLabel(prev)), prev.model, prev.serial, prev.ris && 'RIS ' + prev.ris];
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
      const rows = (pr ? state.prs : state.ris).filter(row =>
        (includeArchived || !archived(row)) &&
        [row.code,row.label,row.machine,row.model,row.serial,row.ris,pr && typeLabel(row)].some(value =>
          String(value || '').toLocaleLowerCase('es').includes(query))
      ).sort(sortBy(pr ? 'machine' : 'code'));
      list.append(node('h3', (pr ? 'Equipos y conjuntos PR' : 'Máquinas RIS') + ' (' + rows.length + ')'));
      if (!rows.length) list.append(node('p', 'Sin equipos para esta selección.'));
      for (const row of rows) {
        const card = node('article'), buttons = node('div');
        buttons.className = 'catalog-actions';
        card.append(node('h4', pr ? row.machine : 'RIS ' + row.code));
        if (pr) card.append(node('p', [typeLabel(row), row.model, row.serial && 'Serie ' + row.serial,
          row.ris ? 'RIS actual ' + row.ris : 'Sin asignación'].filter(Boolean).join(' · ')));
        else {
          if (row.label) card.append(node('p', row.label));
          const assigned = currentRows().filter(a => a.risId === row.recordId && !a.endedAt).map(a => a.pr);
          card.append(node('p', assigned.length ? 'PR asociados · ' + assigned.sort().join(', ') : 'Sin PR asociados'));
        }
        if (archived(row)) card.append(node('p', canManage ? 'Archivado · Reactiva el equipo para editar su ficha.' : 'Archivado'));
        if (pr) buttons.append(action('Ver asignaciones', () => showAssignments(row)));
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
  function assignmentPanel(formId, prefix, specialized) {
    const assignment = byId(formId);
    const select = specialized ? assignment.elements.printerId : assignment.elements.prId;
    const risSelect = assignment.elements.risId;
    const status = byId(prefix + '-status'), controls = byId(prefix + '-controls');
    const details = byId(prefix + '-details'), history = byId(prefix + '-history');
    const submit = assignment.querySelector('button[type=submit]');
    const getRows = () => specialized ? (state?.printers || []).filter(p => p.isPrinter === true) : state?.prs || [];
    const getPR = () => getRows().find(p => p.recordId === select.value);
    let selection = null;

    function choose(id) {
      select.value = id;
      selection = null;
      risSelect.value = '';
      status.textContent = '';
      drawPanel();
    }
    function drawPanel() {
      const rows = [...getRows()].sort(sortBy('machine'));
      setOptions(select, 'Seleccionar PR', rows, 'recordId', row => row.machine + (archived(row) ? ' · Archivado' : ''));
      const pr = getPR();
      const active = pr && current(pr.recordId);
      const activeRis = active?.ris || pr?.ris || '';
      controls.hidden = !pr || archived(pr) || !state?.canAssign;
      details.replaceChildren();
      history.replaceChildren();
      const destinations = (state?.ris || []).filter(row => !archived(row) && row.code !== activeRis).sort(sortBy('code'));
      setOptions(risSelect, 'Seleccionar RIS', destinations, 'recordId', row => 'RIS ' + row.code + (row.label ? ' · ' + row.label : ''));
      if (!pr) {
        selection = null;
        risSelect.value = '';
        return;
      }
      if (selection && (selection.id !== pr.recordId || selection.origin !== activeRis || !risSelect.value)) {
        selection = null;
        risSelect.value = '';
        status.textContent = 'La asignación cambió. Revisa el RIS actual y selecciona el destino.';
      }
      details.append(node('p', 'PR permanente · ' + pr.machine),node('p', 'Tipo · ' + typeLabel(pr)),
        node('p', 'RIS actual · ' + (activeRis || 'Sin asignar')),
        node('p', 'Estado · ' + (archived(pr) ? 'Archivado' : activeRis ? 'Asignado' : 'Disponible para asignación')));
      if (activeRis) details.append(node('p', 'Fecha de instalación · ' + date(active?.startedAt)));
      submit.textContent = activeRis ? 'Confirmar traslado' : 'Confirmar asignación';
      submit.disabled = !available() || !risSelect.value || !selection;
      risSelect.disabled = !available() || !destinations.length;
      if (!state.canAssign) details.append(node('p', 'Consulta de asignaciones. Se requiere un técnico o supervisor autorizado para confirmar traslados.'));
      if (!controls.hidden && !destinations.length) details.append(node('p', 'No hay otro RIS activo disponible.'));
      drawHistory(history, pr.recordId);
    }
    select.onchange = () => choose(select.value);
    risSelect.onchange = () => {
      const pr = getPR();
      selection = pr && risSelect.value ? {id:pr.recordId,risId:risSelect.value,
        origin:current(pr.recordId)?.ris || pr.ris || '',revision:state.revision} : null;
      drawPanel();
    };
    assignment.onsubmit = event => {
      event.preventDefault();
      if (!available() || !state.canAssign || !selection) return;
      if (selection.revision !== state.revision) {
        choose(select.value);
        status.textContent = 'Hay una revisión nueva. Revisa el PR y vuelve a seleccionar el destino.';
        return;
      }
      const {id,risId,origin,revision} = selection;
      const pr = getPR(), ris = state.ris.find(row => row.recordId === risId);
      if (!pr || pr.recordId !== id || !ris || archived(pr) || archived(ris)) return;
      const question = origin ? '¿Trasladar ' + pr.machine + ' del RIS ' + origin + ' al RIS ' + ris.code + '?' :
        '¿Asignar ' + pr.machine + ' al RIS ' + ris.code + '?';
      if (confirm(question)) void run(status, () => api.mutate({action:'assign',id,risId}, revision), () => {
        selection = null;
        risSelect.value = '';
      });
    };
    function reset() {
      selection = null;
      assignment.reset();
      status.textContent = '';
    }
    return {draw:drawPanel,select,choose,reset,status};
  }
  function drawHistory(history,id) {
    history.append(node('h3', 'Historial de asignaciones'));
    const records = currentRows().filter(row => row.printerId === id).sort((a,b) =>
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
  const catalogPanel = assignmentPanel('catalog-assignment-form','catalog-assignment', false);
  const printerPanel = assignmentPanel('printer-assignment-form','assignment', true);
  function draw() {
    drawCatalog();
    drawTypes();
    catalogPanel.draw();
    printerPanel.draw();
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
      if (!state.canManage) { closeEditor(); closeTypeEditor(); }
      draw();
    } catch (err) {
      if (attempt !== ticket || owner !== context()?.owner) return;
      state = null;
      catalogStatus.textContent = catalogPanel.status.textContent = printerPanel.status.textContent = 'Catálogo no disponible. ' + err.message;
      draw();
    }
  }
  function session() {
    ++ticket;
    ++accountEpoch;
    owner = context()?.owner || null;
    state = null;
    working = false;
    closeEditor();
    closeTypeEditor();
    catalogPanel.reset();
    printerPanel.reset();
    byId('catalog-assignments').open = byId('catalog-types').open = false;
    byId('catalog-search').value = '';
    byId('catalog-archived').checked = false;
    catalogStatus.textContent = catalogPanel.status.textContent = printerPanel.status.textContent = '';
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
      request.typeId = form.elements.typeId.value;
      request.model = form.elements.model.value.trim();
      request.serial = form.elements.serial.value.trim();
    }
    void run(catalogStatus, () => api.mutate(request, revision), closeEditor);
  };
  byId('catalog-new-type').onclick = () => editType();
  byId('catalog-type-cancel').onclick = closeTypeEditor;
  form.elements.typeId.onchange = updateModelRequirement;
  typeForm.onsubmit = event => {
    event.preventDefault();
    if (!typeDraft || !available() || !state.canManage) return;
    const {id,revision} = typeDraft;
    if (revision !== state.revision) {
      catalogStatus.textContent = 'Otro usuario actualizó los datos. Vuelve a abrir el tipo antes de guardar.';
      return;
    }
    const label = typeForm.elements.label.value.trim();
    if (!label) { typeForm.elements.label.focus(); return; }
    const request = id ? {action:'pr_type_edit',id,label} : {action:'pr_type_create',label};
    void run(catalogStatus, () => api.mutate(request,revision), closeTypeEditor);
  };
  byId('catalog-recover').onclick = () => void run(catalogStatus, () => api.recover());
  byId('assignment-recover').onclick = () => void run(printerPanel.status, () => api.recover());
  window.__itechCatalogUI = {refresh,session};
  session();
})();
