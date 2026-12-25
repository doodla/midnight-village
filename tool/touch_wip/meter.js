// The meter: how a page really runs on the phone in your hand. One file, no
// dependencies, no knowledge of what draws. Load it before the page's own scripts.
//
//   await meter.rest()       at the start, with nothing moving: the screen's own rate
//   meter.start('deal')      something begins to move
//   meter.picture()          a new picture was handed to the screen (its time, if known)
//   meter.end('deal')        it stands still again
//   meter.work(ms)           script time spent on a picture outside requestAnimationFrame
//   await meter.finish()     the numbers at the end; a rate that was not sound is measured again first
//   meter.result()           the numbers now; meter.line(), meter.text() say them
//   meter.reset()            a new run (the rate is kept)
//
// The rate is the median gap between the page's own frames, taken from quiet ones (no picture
// since the frame before) if there are enough. It is sound only if there were, and if it is at least
// 50 a second: a page that draws through its rest would else pass its own slowness off as the
// screen's. Without a sound rate there is no share and no missed count, only waits in ms.
//
// Each moment, in periods of the screen: a gap runs from one picture to the next, the first
// from start(). missed = max(0, round(gap / period) - 1); on time = shown / (shown + missed).
// The gap from the last picture to end() is not judged but told (tail; text() prints one over
// 50 ms), so call end() where the movement ends. Two pictures within half a period reach the screen as one.
// 'whole' is every moment together (moments that overlap count once) and every touch; it is
// always in the result, and start('whole') / end('whole') do nothing.
// A touch is a pointerdown, from the event's own timeStamp to the first picture after it; one
// with no picture within a second is counted as unanswered. An element with data-meter="off"
// (the page's own buttons) is not listened to.
// While the page is hidden nothing counts.
//
// It sees a picture being handed over, never the screen: what the browser does with it after
// (its compositor, the graphics chip, the display) is not in any number here.
(function (root, make) {
  if (typeof module === 'object' && module.exports) module.exports = make;
  else root.meter = make(root);
})(typeof self === 'undefined' ? this : self, function makeMeter(page) {
  'use strict';
  const REST_GAPS = 60;
  const REST_LIMIT = 10000;
  const MOVING = 100;
  const LONG = 50;
  const NO_ANSWER = 1000;
  const RATE_CHANGED = 0.2;
  const SLOWEST_SCREEN = 50;
  const WHOLE = 'whole';

  const now = () => page.performance.now();
  const frame = page.requestAnimationFrame.bind(page);
  const hidden = () => page.document.visibilityState === 'hidden';

  let period = null;
  let restDisturbed = false;
  let pictures = 0;
  let moments;
  let open;
  let touches;
  let work;

  const blank = () => ({
    runs: 0, gaps: [], script: [], touch: [], unanswered: 0, tail: 0, hidden: false,
  });

  function reset() {
    moments = new Map([[WHOLE, blank()]]);
    open = new Map();
    touches = [];
    work = { ms: 0, pictured: false, at: null, began: null };
  }
  reset();

  function median(values) {
    if (!values.length) return null;
    const sorted = [...values].sort((a, b) => a - b);
    const half = sorted.length >> 1;
    return sorted.length % 2 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2;
  }

  // The screen's own rate, nothing drawn. A picture or a hidden page starts the count again; if it
  // never stays quiet, every frame's gap serves, and the rate is not sound.
  function rest() {
    return new Promise((done) => {
      const began = now();
      const all = [];
      let gaps = [];
      let before = null;
      let last = null;
      let seen = pictures;
      frame(function tick(at) {
        if (before !== null && !hidden()) all.push(at - before);
        before = hidden() ? null : at;
        const late = now() - began > REST_LIMIT;
        if ((seen !== pictures || hidden()) && !late) {
          seen = pictures;
          gaps = [];
          last = null;
        } else if (last !== null) {
          gaps.push(at - last);
        }
        last = at;
        if (gaps.length < REST_GAPS && !(late && all.length)) return frame(tick);
        restDisturbed = gaps.length < REST_GAPS;
        period = median(restDisturbed ? all : gaps);
        done(period);
      });
    });
  }

  const hz = () => period && Math.round(1000 / period);
  const sound = () => period !== null && !restDisturbed && hz() >= SLOWEST_SCREEN;

  async function finish() {
    if (!sound()) await rest();
    return result();
  }

  function start(name) {
    if (name === WHOLE) return;
    if (open.has(name)) end(name);
    if (!moments.has(name)) moments.set(name, blank());
    moments.get(name).runs++;
    if (hidden()) moments.get(name).hidden = true;
    const at = hidden() ? null : now();
    if (!open.size) {
      open.set(WHOLE, at);
      work.ms = 0;
      work.pictured = false;
      if (work.began !== null) work.began = now();
    }
    open.set(name, at);
  }

  function end(name) {
    if (name === WHOLE || !open.has(name)) return;
    const spent = work.ms + (work.began === null ? 0 : now() - work.began);
    if (work.pictured) moments.get(name).script.push(spent);
    stop(name);
    if (open.size > 1) return;
    closeWork();
    stop(WHOLE);
  }

  function stop(name) {
    const last = open.get(name);
    if (last !== null) moments.get(name).tail = Math.max(moments.get(name).tail, now() - last);
    open.delete(name);
  }

  function picture(at = now()) {
    pictures++;
    if (hidden()) return;
    dropOldTouches(at);
    const answered = touches.filter((touch) => at >= touch.at);
    touches = touches.filter((touch) => at < touch.at);
    for (const touch of answered) {
      for (const name of new Set([WHOLE, ...(open.size ? open.keys() : touch.during)])) {
        moments.get(name).touch.push(at - touch.at);
      }
    }
    for (const [name, last] of open) {
      if (last !== null) moments.get(name).gaps.push(Math.max(0, at - last));
      open.set(name, at);
    }
    work.pictured = true;
  }

  function dropOldTouches(at) {
    touches = touches.filter((touch) => {
      if (at - touch.at <= NO_ANSWER) return true;
      for (const name of new Set([WHOLE, ...touch.during])) moments.get(name).unanswered++;
      return false;
    });
  }

  // Script time goes to the picture it made: the work since the picture before, closed when
  // the next frame begins (a picture handed over outside its frame still gets its frame's work).
  function closeWork() {
    if (work.began !== null) {
      work.ms += now() - work.began;
      work.began = now();
    }
    if (!work.pictured) return;
    for (const name of open.keys()) moments.get(name).script.push(work.ms);
    work.ms = 0;
    work.pictured = false;
  }

  page.requestAnimationFrame = (callback) => frame((at) => {
    if (at !== work.at) closeWork();
    work.at = at;
    work.began = now();
    try {
      return callback(at);
    } finally {
      work.ms += now() - work.began;
      work.began = null;
    }
  });

  page.addEventListener('pointerdown', (event) => {
    if (event.target?.closest?.('[data-meter="off"]')) return;
    touches.push({ at: event.timeStamp, during: [...open.keys()] });
  }, { capture: true, passive: true });

  page.document.addEventListener('visibilitychange', () => {
    touches = [];
    work.ms = 0;
    work.pictured = false;
    for (const name of open.keys()) {
      open.set(name, null);
      moments.get(name).hidden = true;
    }
  });

  function judged(name, moment, beat) {
    let shown = 0;
    let missed = 0;
    for (const gap of moment.gaps) {
      const periods = Math.round(gap / beat);
      if (periods > 0) shown++;
      missed += Math.max(0, periods - 1);
    }
    return {
      name,
      runs: moment.runs,
      shown,
      missed: sound() ? missed : null,
      onTime: shown && sound() ? (100 * shown) / (shown + missed) : null,
      over50: moment.gaps.filter((gap) => gap > LONG).length,
      worst: moment.gaps.length ? Math.max(...moment.gaps) : null,
      touch: summed(moment.touch, { unanswered: moment.unanswered }),
      script: summed(moment.script),
      tail: moment.tail,
      hidden: moment.hidden,
    };
  }

  const summed = (values, more) => ({
    count: values.length,
    median: median(values),
    worst: values.length ? Math.max(...values) : null,
    ...more,
  });

  function result() {
    dropOldTouches(now());
    const whole = moments.get(WHOLE);
    const running = median(whole.gaps.filter((gap) => gap <= MOVING));
    const beat = period ?? running ?? 1000 / 60;
    const all = [...moments].map(([name, moment]) => judged(name, moment, beat));
    return {
      rate: {
        period,
        hz: hz(),
        sound: sound(),
        measured: period !== null,
        disturbed: restDisturbed,
        running,
        changed: period !== null && running !== null && Math.abs(running - period) > RATE_CHANGED * period,
      },
      moments: all.slice(1),
      whole: all[0],
    };
  }

  // Never rounded up: 100 only when no frame was missed.
  const share = (moment) => (moment.onTime === null ? '-' : String(Math.floor(moment.onTime)));
  const ms = (value) => (value === null ? '-' : String(Math.round(value)));

  function line(r = result()) {
    if (r.whole.worst === null) return 'Nothing moved.';
    if (!r.rate.sound) return `Could not tell the screen's own rate; longest wait ${ms(r.whole.worst)} ms`;
    return `Smooth: ${share(r.whole)} of 100 frames on time, screen ${r.rate.hz} times a second`;
  }

  function text(r = result()) {
    const rows = [['moment', 'on time %', 'missed', 'over 50 ms', 'worst gap ms', 'touch ms (worst)', 'script ms (worst)', '']];
    for (const m of [...r.moments, r.whole]) {
      rows.push([
        m.name + (m.hidden ? ' (page was hidden)' : ''),
        share(m), m.missed === null ? '-' : String(m.missed), String(m.over50), ms(m.worst),
        `${ms(m.touch.median)} (${ms(m.touch.worst)})`, `${ms(m.script.median)} (${ms(m.script.worst)})`,
        m.tail > LONG ? `${ms(m.tail)} ms from the last picture to the end` : '',
      ]);
    }
    const wide = rows[0].map((_, i) => Math.max(...rows.map((row) => row[i].length)));
    const rate = r.rate.measured
      ? `Screen at rest: ${r.rate.hz} a second (${r.rate.period.toFixed(2)} ms)${r.rate.disturbed ? ', measured while something moved' : ''}${r.rate.sound ? '' : ', not to be trusted'}`
      : 'Screen at rest: not measured';
    const changed = r.rate.changed
      ? [`Pictures came every ${ms(r.rate.running)} ms, but the screen at rest runs at ${ms(r.rate.period)} ms:`
        + ' it changed its rate, or most frames were late. Read the shares with care.']
      : [];
    return [
      line(r),
      `${rate}; the run's median gap: ${r.rate.running === null ? '-' : `${r.rate.running.toFixed(2)} ms`}`,
      ...changed,
      ...rows.map((row) => row.map((cell, i) => cell.padEnd(wide[i])).join('  ').trimEnd()),
    ].join('\n');
  }

  return { rest, finish, start, end, picture, work: (spent) => { if (open.size) work.ms += spent; }, reset, result, line, text };
});
