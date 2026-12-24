// The page saves its own numbers while someone plays: one row a run, in the artifact's own
// database (collection "runs", the owner alone reads and writes it). Nobody presses anything.
//
//   const saver = Saver(() => row, 'name of the page')
//   saver.begin()     a new run
//   saver.stage(name) how far this run has come
//   saver.quiet()     nothing moves: save soon, unless it moves again first (saver.moving())
//   saver.now()       save at once (the run is over, or the page is being left)
//
// A save never falls into a movement. A row that could not be sent stays in this browser and
// goes at the next opening.
globalThis.Saver = (row, page) => {
  const KEEP = 'mv-runs:' + page, STILL = 250;
  let id = '', began = '', stages = [], timer = 0, sending = false, still = true, db = null;
  const waiting = new Map(), sent = new Map();
  try { for (const [k, v] of Object.entries(JSON.parse(localStorage.getItem(KEEP) || '{}'))) waiting.set(k, v); } catch { /* no storage: only this visit */ }
  const keep = () => { try { localStorage.setItem(KEEP, JSON.stringify(Object.fromEntries([...waiting].slice(-20)))); } catch { /* as above */ } };
  async function send() {
    if (sending || !waiting.size) return;
    sending = true;
    try {
      db ??= await globalThis.claude?.use?.('db');
      while (db && waiting.size && (still || document.hidden)) {
        const [key, data] = waiting.entries().next().value;
        await db.doc('runs/' + key).set(data);
        if (waiting.get(key) === data) waiting.delete(key);
        keep();
      }
    } catch (e) { console.warn('not saved yet', e); }
    sending = false;
  }
  // The run as it stands, written down in this browser; what sends it comes after.
  function note() {
    if (!id) return;
    const numbers = row(), same = JSON.stringify([stages, numbers]);
    if (sent.get(id) !== same) { sent.set(id, same); waiting.set(id, { page, began, saved: new Date().toISOString(), stage: stages.at(-1) ?? 'opened', stages: [...stages], ...numbers }); keep(); }
  }
  function now() { clearTimeout(timer); still = true; note(); send(); }
  send();
  document.addEventListener('visibilitychange', () => { if (document.hidden) now(); });
  addEventListener('pagehide', now);
  return {
    begin() { note(); began = new Date().toISOString(); id = began.replace(/\D/g, '') + '-' + Math.random().toString(36).slice(2, 6); stages = []; },
    stage(name) { if (stages.at(-1) !== name) stages.push(name); },
    quiet() { clearTimeout(timer); timer = setTimeout(now, STILL); },
    moving() { clearTimeout(timer); still = false; },
    now,
  };
};
