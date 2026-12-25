const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../web/smooth-wheel.js'), 'utf8');
function harness() {
  let now = 0;
  let id = 0;
  const frames = new Map();
  const handlers = new Map();
  const delivered = [];
  const view = { localName: 'flutter-view', isConnected: true, clientHeight: 700 };
  const target = { isConnected: true, dispatchEvent(e) {
    delivered.push(e.deltaY);
    handlers.get('wheel')(e); // synthetic events must never intercept themselves
  }};
  class WheelEvent {
    static DOM_DELTA_PIXEL = 0;
    static DOM_DELTA_LINE = 1;
    static DOM_DELTA_PAGE = 2;
    constructor(_, options = {}) {
      Object.assign(this, { isTrusted: false }, options);
      this.composedPath = () => [target, view];
    }
  }
  const reducedMotion = { matches: false };
  const window = { addEventListener: (kind, callback) => handlers.set(kind, callback) };
  const document = { addEventListener() {} };
  vm.runInNewContext(source, {
    window, document, WheelEvent, innerHeight: 900,
    matchMedia: () => reducedMotion,
    performance: { now: () => now },
    requestAnimationFrame: cb => { frames.set(++id, cb); return id; },
    cancelAnimationFrame: n => frames.delete(n),
  });
  function wheel(deltaY, opts = {}) {
    let prevented = false, stopped = false;
    handlers.get('wheel')({
      isTrusted: true, cancelable: true, deltaMode: 0,
      clientX: 20, clientY: 30, deltaX: 0, deltaY,
      composedPath: () => [target, view],
      preventDefault: () => { prevented = true; },
      stopImmediatePropagation: () => { stopped = true; },
      ...opts,
    });
    return prevented && stopped;
  }
  function tick(dt = 1000 / 60) {
    now += dt;
    const active = [...frames.values()];
    frames.clear();
    active.forEach(cb => cb(now));
  }
  function settle(dt) {
    for (let i = 0; i < 100 && frames.size; i++) tick(dt);
    assert.equal(frames.size, 0);
  }
  function sum() { return delivered.reduce((a, b) => a + b, 0); }
  return { wheel, tick, settle, sum, delivered, handlers, view, target, reducedMotion };
}
test('one wheel notch eases through several frames without changing total distance', () => {
  const h = harness();
  assert.equal(h.wheel(100, {wheelDeltaY: -120}), true);
  assert.equal(h.sum(), 0);
  h.tick();
  assert.ok(h.sum() > 0 && h.sum() < 100);
  h.settle();
  assert.ok(h.delivered.length > 4);
  assert.ok(h.delivered[0] < Math.max(...h.delivered.slice(1)));
  assert.ok(h.delivered.at(-1) < h.delivered[0]);
  assert.ok(Math.abs(h.sum() - 100) < 1e-6);
});
test('the settling curve is time-based across 60 Hz and 120 Hz', () => {
  const a = harness(), b = harness();
  a.wheel(120); b.wheel(120);
  for (let i = 0; i < 6; i++) a.tick(1000/60);
  for (let i = 0; i < 12; i++) b.tick(1000/120);
  assert.ok(Math.abs(a.sum() - b.sum()) < 0.01);
});
test('repeated notches accumulate, including legacy smaller wheel delta', () => {
  const h = harness();
  assert.equal(h.wheel(40,{wheelDeltaY:-120}), true);
  h.tick();
  assert.equal(h.wheel(100,{wheelDeltaY:-120}), true);
  h.settle();
  assert.ok(Math.abs(h.sum() - 140) < 1e-6);
});
test('reverse cancels previous residual and moves immediately in new direction', () => {
  const h = harness();
  h.wheel(120); h.tick();
  const before = h.sum();
  h.wheel(-100); h.tick();
  assert.ok(h.sum() < before);
  h.settle();
  assert.ok(Math.abs(h.sum() - (before - 100)) < 1e-6);
});
test('precision trackpad, horizontal, zoom, inputs and reduced motion stay native', () => {
  const h = harness();
  assert.equal(h.wheel(6), false);
  assert.equal(h.wheel(65,{wheelDeltaY: -78}), false);
  assert.equal(h.wheel(100,{ctrlKey: true}), false);
  assert.equal(h.wheel(100,{deltaX: 12}), false);
  assert.equal(h.wheel(100,{composedPath: () => [{localName:'input'},h.view]}), false);
  assert.equal(h.wheel(100,{composedPath: () => [{}]}), false);
  h.reducedMotion.matches = true;
  assert.equal(h.wheel(100), false);
  h.settle();
  assert.equal(h.sum(), 0);
});
test('line/page wheel modes use pixel distance and actual viewport height', () => {
  const h = harness();
  assert.equal(h.wheel(3,{deltaMode:1}), true);
  h.settle();
  assert.ok(Math.abs(h.sum() - 48) < 1e-6);
  assert.equal(h.wheel(1,{deltaMode:2}), true);
  h.settle();
  assert.ok(Math.abs(h.sum() - 748) < 1e-6);
});
test('click, keyboard, disconnected target and native scroll cancel queued wheel frames', () => {
  const h = harness();
  h.wheel(120); h.tick();
  const before = h.sum();
  h.handlers.get('pointerdown')();
  h.settle();
  assert.equal(h.sum(), before);
  h.wheel(120); h.handlers.get('keydown')();
  h.settle();
  assert.equal(h.sum(), before);
  h.wheel(120); h.target.isConnected = false;
  h.settle();
  assert.equal(h.sum(), before);
  h.target.isConnected = true;
  h.wheel(120); h.wheel(3); h.settle();
  assert.equal(h.sum(), before);
});
