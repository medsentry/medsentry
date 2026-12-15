import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const workerSource = readFileSync(
  new URL('../web/sw.js', import.meta.url),
  'utf8',
);

test('SKIP_WAITING message activates the new deployment', () => {
  const listeners = new Map();
  let skipWaitingCalls = 0;
  const self = {
    addEventListener(type, listener) {
      listeners.set(type, listener);
    },
    location: { origin: 'https://medsentry.test' },
    registration: { scope: 'https://medsentry.test/' },
    skipWaiting() {
      skipWaitingCalls++;
    },
  };

  vm.runInNewContext(workerSource, {
    self,
    caches: {
      open: async () => ({
        match: async () => null,
        put: async () => {},
      }),
      keys: async () => [],
      delete: async () => true,
    },
    fetch: async () => new Response('ok'),
    Request,
    Response,
    URL,
    console,
    setTimeout,
    clearTimeout,
  });

  listeners.get('message')({
    data: { type: 'SKIP_WAITING' },
  });

  assert.equal(skipWaitingCalls, 1);
});
