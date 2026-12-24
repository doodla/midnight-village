// Tells the meter when the app moves. A stretch runs from the app asking the page for a frame
// while it stood still, to its last picture with no further frame asked for. Standing still, and
// the made-up answers' time on their way, are in no stretch, so they cannot flatter the share.
// Stretches go to the moment they fall in: the last step played, or the touch after it.
// Not seen: the app's work on a message before it asks for a frame.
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
    slide: 'slide',
  };
  const TOUCHED = { deal: 'hold', hold: 'hold', night: 'night-pick', vote: 'vote-pick' };

  let step = null;
  let name = null;
  let open = null;
  let asked = 0;
  let owed = null;
  let check = null;
  let onStill = () => {};

  function to(next) {
    if (next === name) return;
    name = next;
    if (open === null) return;
    const before = open;
    open = name;
    if (name) meter.start(name);
    meter.end(before);
  }

  function later(ms) {
    page.clearTimeout(check);
    check = page.setTimeout(settle, ms);
  }

  function settle() {
    if (asked || open === null) return;
    const waited = owed === null ? 0 : page.performance.now() - owed;
    if (owed !== null && waited < NO_PICTURE) return later(NO_PICTURE - waited);
    owed = null;
    meter.end(open);
    open = null;
    onStill();
  }

  const frame = page.requestAnimationFrame;
  page.requestAnimationFrame = (callback) => {
    asked++;
    if (open === null && name) {
      open = name;
      meter.start(name);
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

  page.addEventListener('pointerdown', (event) => {
    if (!event.target?.closest?.('[data-meter="off"]') && TOUCHED[step]) to(TOUCHED[step]);
  }, { capture: true, passive: true });

  return {
    /** A picture was put on the visible canvas. */
    picture() {
      owed = null;
      meter.picture();
      if (!asked) later(STILL);
    },
    /** The game went on to [next]; one that is no moment ends the measuring. */
    step(next) {
      step = next;
      const moment = MOMENTS[next] ?? null;
      if (next === 'hold' && name === 'hold') return;
      to(moment);
    },
    still: () => open === null,
    set onStill(listener) { onStill = listener; },
  };
});
