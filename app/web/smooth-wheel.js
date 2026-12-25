(() => {
  const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
  let pending = 0;
  let velocity = 0;
  let frame = 0;
  let lastTime = 0;
  let target;
  let view;
  let previousWheel;

  function cancel() {
    if (frame) cancelAnimationFrame(frame);
    frame = 0;
    pending = 0;
    velocity = 0;
    lastTime = 0;
    target = view = previousWheel = null;
  }

  // A critically damped spring eases in and out without overshooting. The
  // analytical time step behaves the same at 60 Hz and 120 Hz, and repeated
  // notches add to the target without restarting the animation.
  function step(time) {
    frame = 0;
    if (!target?.isConnected || !view?.isConnected || reducedMotion.matches) {
      cancel();
      return;
    }
    const dt = Math.min(34, Math.max(1, time - lastTime)) / 1000;
    lastTime = time;
    const omega = 26;
    const decay = Math.exp(-omega * dt);
    const old = pending;
    let remaining = (old + (omega * old - velocity) * dt) * decay;
    velocity = (velocity + (omega * omega * old - omega * velocity) * dt) * decay;
    if (Math.sign(remaining) !== Math.sign(old) || Math.abs(remaining) <= 0.75) {
      remaining = 0;
      velocity = 0;
    }
    const delta = old - remaining;
    pending = remaining;
    // Send the ordinary wheel event through Flutter so nested scrollables,
    // sheets and boundary handling retain their normal hit-tested behavior.
    target.dispatchEvent(new WheelEvent('wheel', {
      bubbles: true,
      cancelable: true,
      composed: true,
      view: window,
      clientX: previousWheel.clientX,
      clientY: previousWheel.clientY,
      deltaMode: WheelEvent.DOM_DELTA_PIXEL,
      deltaY: delta,
    }));
    if (pending) frame = requestAnimationFrame(step);
    else cancel();
  }

  function isCoarseWheel(event) {
    if (event.deltaMode !== WheelEvent.DOM_DELTA_PIXEL) return true;
    const delta = Math.abs(event.deltaY);
    // Chromium exposes traditional wheel notches in multiples of 120.
    // Keep precision scrolling native even when a trackpad moves quickly.
    const legacy = Math.abs(event.wheelDeltaY || 0);
    if (legacy) return delta >= 24 && Math.abs(legacy / 120 - Math.round(legacy / 120)) < 0.001;
    // Wheel vs trackpad is not explicitly identified by DOM WheelEvent.
    // On browsers without legacy notch info, use a conservative heuristic.
    return delta >= 48 && Number.isInteger(delta);
  }

  window.addEventListener('wheel', (event) => {
    // Ignore our own synthetic frames before clearing any queued movement.
    if (!event.isTrusted) return;
    const path = event.composedPath();
    const nextView = path.find(node => node.localName === 'flutter-view');
    if (!event.cancelable || reducedMotion.matches || !nextView ||
        event.ctrlKey || event.metaKey || event.shiftKey || event.altKey ||
        event.deltaX || !event.deltaY || !isCoarseWheel(event) ||
        path.some(node => node.localName === 'input' ||
                          node.localName === 'textarea' ||
                          node.isContentEditable)) {
      // A gesture, precision wheel, or native form control takes precedence.
      cancel();
      return;
    }

    event.preventDefault();
    event.stopImmediatePropagation();
    const scaled = event.deltaY * (event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 :
      event.deltaMode === WheelEvent.DOM_DELTA_PAGE ? nextView.clientHeight || innerHeight : 1);
    // Don't keep moving the old list after the wheel reverses or the user
    // moves to a different region. DOM targets may change under a steady
    // cursor as a Flutter semantics node scrolls; keep the remaining delta.
    if (view !== nextView || Math.sign(pending) !== Math.sign(scaled) ||
        (previousWheel && Math.hypot(event.clientX - previousWheel.clientX,
                                     event.clientY - previousWheel.clientY) > 16)) {
      cancel();
    }
    view = nextView;
    target = path[0];
    previousWheel = event;
    pending += scaled;
    if (!frame) {
      lastTime = performance.now();
      frame = requestAnimationFrame(step);
    }
  }, {capture: true, passive: false});

  // Never let an old animation scroll under clicks, keyboard navigation or
  // a touch/trackpad gesture. Native scrolling and browser zoom are untouched.
  window.addEventListener('pointerdown', cancel, {capture: true, passive: true});
  window.addEventListener('keydown', cancel, {capture: true, passive: true});
  window.addEventListener('blur', cancel);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) cancel();
  });
  reducedMotion.addEventListener?.('change', cancel);
})();
