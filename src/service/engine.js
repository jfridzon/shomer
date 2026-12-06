// The service's engine: the shared one in core, kept in JSON files on disk.

import { Engine as CoreEngine } from '../core/engine.js';
import { readJSON, writeJSON } from './store.js';

export function fileStore(files) {
  return { read: (k, fallback) => readJSON(files[k], fallback), write: (k, v) => writeJSON(files[k], v, 0o600) };
}

export class Engine extends CoreEngine {
  constructor(o) { super({ ...o, store: o.store || fileStore(o.files) }); }
}
