(() => {
  const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');
  let pending = 0;
  let frame = 0;
  let target;
  let previousWheel;

  function step() {
    frame = 0;
    if (!target.isConnected) {
      pending = 0;
      return;
    }

    const delta = Math.abs(pending) <= 1 ? pending : pending * 0.28;
    pending -= delta;
    target.dispatchEvent(new WheelEvent('wheel', {
      bubbles: true,
      cancelable: true,
      composed: true,
      clientX: previousWheel.clientX,
      clientY: previousWheel.clientY,
      deltaY: delta,
    }));
    if (pending) frame = requestAnimationFrame(step);
  }

  window.addEventListener('wheel', (event) => {
    const mode = event.deltaMode;
    const delta = event.deltaY;
    // Touch, precision trackpad events, pinch zoom and horizontal scrolling
    // already have their own motion. Only interpolate coarse mouse-wheel steps.
    if (!event.isTrusted || !event.cancelable || reducedMotion.matches ||
        event.ctrlKey || event.metaKey || event.shiftKey || event.altKey ||
        event.deltaX || !delta || (mode === 0 && Math.abs(delta) < 48)) return;

    const path = event.composedPath();
    if (!path.some((node) => node.localName === 'flutter-view')) return;
    if (path.some((node) => node.localName === 'input' ||
        node.localName === 'textarea' || node.isContentEditable)) return;

    event.preventDefault();
    event.stopImmediatePropagation();
    if (target !== path[0] || Math.sign(pending) !== Math.sign(delta)) pending = 0;
    target = path[0];
    previousWheel = event;
    pending += delta * (mode === 1 ? 16 : mode === 2 ? innerHeight : 1);
    if (!frame) frame = requestAnimationFrame(step);
  }, {capture: true, passive: false});
})();
