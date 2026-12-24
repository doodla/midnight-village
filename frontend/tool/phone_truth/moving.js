// Tells the meter when the app moves. A stretch runs from the app asking the page for a frame
// while it stood still, to its last picture with no further frame asked for. Standing still, and
// the made-up answers' time on their way, are in no stretch, so they cannot flatter the share.
// Stretches go to the moment they fall in: the last step played, or the touch after it.
// The first picture of a stretch holds what the app builds at the change; the later ones only move
// it. So each moment also has its two longest waits apart, `starts()`: what the meter calls the
// moment's worst gap is the longer of the two.
// Not seen: the app's work on a message before it asks for a frame.
// It tells the page too: `onMoving` and `onStill`, in any stretch, and `onMoment` as a moment begins.
// Load it after meter.js and before the app.
(function (root, make) {
  if (typeof module === 'object' && module.exports) module.exports = make;
  else root.moving = make(root, root.meter);
})(typeof self === 'undefined' ? this : self, function makeMoving(page, meter) {
  'use strict';
  const STILL = 35;
  const NO_PICTURE = 500;
  const MOMENTS = {
    table: 'table', deal: 'deal', hold: 'deal', night: 'card-night', talk: 'night-talk', vote: 'talk-vote', end: 'vote-end',
  };
  const TOUCHED = { deal: 'hold', hold: 'hold', night: 'night-pick', vote: 'vote-pick' };

  let step = null;
  let name = null;
  let open = null;
  let asked = 0;
  let owed = null;
  let check = null;
  let awake = false;
  const tell = { still: () => {}, moving: () => {}, moment: () => {} };
  let since = 0;
  let first = true;
  const waits = {};

  function begin() {
    since = page.performance.now();
    first = true;
    meter.start(name);
  }

  function to(next) {
    if (next === name) return;
    name = next;
    if (name) tell.moment(name);
    if (open === null) return;
    const before = open;
    open = name;
    if (name) begin();
    meter.end(before);
  }

  function count() {
    const now = page.performance.now();
    if (since === null || page.document.visibilityState === 'hidden') {
      since = now;
      return;
    }
    const wait = (waits[open] ??= { first: 0, later: 0 });
    const which = first ? 'first' : 'later';
    wait[which] = Math.max(wait[which], now - since);
    since = now;
    first = false;
  }

  function later(ms) {
    page.clearTimeout(check);
    check = page.setTimeout(settle, ms);
  }

  function settle() {
    if (asked || !awake) return;
    const waited = owed === null ? 0 : page.performance.now() - owed;
    if (owed !== null && waited < NO_PICTURE) return later(NO_PICTURE - waited);
    owed = null;
    if (open !== null) meter.end(open);
    open = null;
    awake = false;
    tell.still();
  }

  const frame = page.requestAnimationFrame;
  page.requestAnimationFrame = (callback) => {
    asked++;
    if (!awake) {
      awake = true;
      tell.moving();
    }
    if (open === null && name) {
      open = name;
      begin();
    }
    return frame.call(page, (at) => {
      asked--;
      owed = page.performance.now();
      try {
        return callback(at);
      } finally {
        if (!asked) later(STILL);
      }
    });
  };

  page.document.addEventListener('visibilitychange', () => { since = null; });

  page.addEventListener('pointerdown', (event) => {
    if (!event.target?.closest?.('[data-meter="off"]') && TOUCHED[step]) to(TOUCHED[step]);
  }, { capture: true, passive: true });

  return {
    /** A picture was put on the visible canvas. */
    picture() {
      owed = null;
      meter.picture();
      if (open !== null) count();
      if (!asked) later(STILL);
    },
    /** The game went on to [next]; one that is no moment ends the measuring. */
    step(next) {
      step = next;
      const moment = MOMENTS[next] ?? null;
      if (next === 'hold' && name === 'hold') return;
      to(moment);
    },
    still: () => !awake,
    starts: () => waits,
    set onStill(listener) { tell.still = listener; },
    set onMoving(listener) { tell.moving = listener; },
    set onMoment(listener) { tell.moment = listener; },
  };
});
