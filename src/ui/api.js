// How the desktop app reaches the service: HTTP to 127.0.0.1 with the token the shell passed in the URL
// fragment. On the public website the same screens run against an in-browser demo engine instead.

const TOKEN_KEY = 'shomer.token';

export function connect() {
  const m = /(?:^#|&)t=([A-Za-z0-9_\-+/=]+)/.exec(location.hash);
  if (m) {
    sessionStorage.setItem(TOKEN_KEY, decodeURIComponent(m[1]));
    history.replaceState(null, '', location.pathname + location.search);
  }
  const local = ['127.0.0.1', 'localhost'].includes(location.hostname);
  const demo = new URLSearchParams(location.search).has('demo') || !local;
  if (demo) return import('../shared/demo.js').then(d => d.demoApi());
  const token = sessionStorage.getItem(TOKEN_KEY);
  if (!token) return Promise.resolve(null);
  return Promise.resolve(realApi(token));
}

function realApi(token) {
  const H = { Authorization: `Bearer ${token}` };
  const json = async r => {
    if (r.status === 401) { sessionStorage.removeItem(TOKEN_KEY); throw Object.assign(new Error('The service restarted with a new key. Open Shomer again.'), { auth: true }); }
    const j = await r.json().catch(() => ({}));
    return j;
  };
  const req = (path, opt = {}) => fetch(path, { ...opt, headers: { ...H, ...(opt.headers || {}) }, cache: 'no-store', signal: AbortSignal.timeout(opt.timeout || 8000) }).then(json);
  return {
    demo: false,
    state: () => req('/api/state'),
    command: (cmd, password) => req('/api/command', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ cmd, password }), timeout: 30000 })
      .catch(e => ({ status: 'error', error: e.auth ? e.message : 'Shomer’s service is not answering.' })),
    pair: () => req('/api/pair', { method: 'POST' }),
    icon: d => `/api/icon?d=${encodeURIComponent(d)}&k=${encodeURIComponent(token)}`,
  };
}
