(() => {
  let loadingGoogle = false;
  function loadGoogleSignIn() {
    if (!navigator.onLine || loadingGoogle || window.google?.accounts?.oauth2) return;
    const script = document.createElement('script');
    script.src = 'https://accounts.google.com/gsi/client';
    script.async = true;
    loadingGoogle = true;
    script.onload = script.onerror = () => { loadingGoogle = false; };
    document.head.append(script);
  }
  loadGoogleSignIn();
  window.addEventListener('online', loadGoogleSignIn);
  const label = document.querySelector('#startup-label');
  const progress = document.querySelector('#startup-progress');
  const percent = document.querySelector('#startup-percent');
  const retry = document.querySelector('#startup-retry');
  let started = false;
  function stage(message, value) {
    label.textContent = message;
    if (value == null) progress.removeAttribute('value');
    else progress.value = value;
    percent.textContent = value == null ? '' : value + '%';
  }
  function launch() {
    if (started) return;
    started = true;
    stage('Opening SimpleMoney');
    const script = document.createElement('script');
    script.src = new URL('flutter_bootstrap.js', document.baseURI);
    script.onerror = () => {
      stage('Go online to finish loading SimpleMoney');
      progress.hidden = true;
      retry.hidden = false;
    };
    document.body.append(script);
  }
  retry.onclick = () => location.reload();
  window.addEventListener('flutter-first-frame', () => {
    document.querySelector('#startup')?.remove();
  }, { once: true });

  async function prepare() {
    if (document.querySelector('meta[name="simplemoney-offline"]').content !== 'enabled'
        || !navigator.serviceWorker || !window.DecompressionStream) return launch();
    const sw = navigator.serviceWorker;
    const url = new URL('offline-worker.js', document.baseURI).href;
    const controlled = () => sw.controller?.scriptURL === url;
    sw.addEventListener('controllerchange', () => { if (controlled()) launch(); });
    sw.addEventListener('message', ({ source, data }) => {
      if (started || source?.scriptURL !== url || data?.type !== 'offline-progress') return;
      if (data.phase === 'download') stage('Downloading SimpleMoney', data.percent);
      else stage('Saving for offline use', data.percent);
    });
    if (controlled()) launch();
    const registration = await sw.register(url, { updateViaCache: 'none' });
    if (controlled()) return launch();
    function watch(worker) {
      if (!worker) return;
      const changed = () => {
        if (worker.state === 'redundant') launch(); // Storage unavailable: use the online app.
        if (controlled()) launch();
      };
      worker.addEventListener('statechange', changed);
      worker.postMessage({ type: 'get-offline-progress' });
      changed();
    }
    registration.addEventListener('updatefound', () => watch(registration.installing));
    watch(registration.installing || registration.waiting || registration.active);
  }
  prepare().catch(launch);
})();
