async function observeRevision(reader, expectedRevision, mutate) {
  await reader.realtime.setAuth((await reader.auth.getSession()).data.session.access_token);
  let ready, observed;
  const subscribed = new Promise(resolve => { ready = resolve; });
  const changed = new Promise(resolve => { observed = resolve; });
  const channel = reader.channel('qa-revision-' + expectedRevision)
    .on('system', {}, message => {
      if (message.status === 'ok' && message.extension === 'postgres_changes') ready();
    })
    .on('postgres_changes', {event:'UPDATE', schema:'public', table:'itech_workspace', filter:'id=eq.main'}, event => {
      if (Number(event.new.revision) === expectedRevision) observed(event.new);
    });
  let timer;
  try {
    channel.subscribe();
    const deadline = new Promise((_, reject) => {
      timer = setTimeout(() => reject(Error('Realtime timeout waiting for revision ' + expectedRevision)), 45000);
    });
    await Promise.race([subscribed, deadline]);
    const response = await mutate();
    if (response.error) throw new Error(response.error.message);
    const result = response.data;
    const event = await Promise.race([changed, deadline]);
    return { result, event };
  } finally {
    clearTimeout(timer);
    await reader.removeChannel(channel);
  }
}

module.exports = {observeRevision};
