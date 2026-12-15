import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const startupSource = readFileSync(
  new URL('../web/app_startup.js', import.meta.url),
  'utf8',
);

test('activates a waiting deployment and reloads after it takes control', async () => {
  const windowListeners = new Map();
  const serviceWorkerListeners = new Map();
  const postedMessages = [];
  let reloads = 0;
  let updateFound;

  const waitingWorker = {
    postMessage(message) {
      postedMessages.push(message);
    },
  };
  const installingWorker = {
    state: 'installing',
    postMessage(message) {
      postedMessages.push(message);
    },
  };
  const registration = {
    scope: 'https://medsentry.test/',
    installing: installingWorker,
    waiting: waitingWorker,
    active: { scriptURL: 'https://medsentry.test/sw.js' },
  };

  const window = {
    location: {
      baseURI: 'https://medsentry.test/',
      href: 'https://medsentry.test/certificates',
      port: '',
      search: '',
      reload() {
        reloads++;
      },
    },
    addEventListener(type, listener) {
      windowListeners.set(type, listener);
    },
    dispatchEvent() {},
    matchMedia() {
      return { matches: false };
    },
    navigator: {},
    setTimeout() {
      return 1;
    },
    clearTimeout() {},
  };

  const navigator = {
    serviceWorker: {
      controller: { scriptURL: 'https://medsentry.test/sw.js' },
      addEventListener(type, listener) {
        serviceWorkerListeners.set(type, listener);
      },
      register: async () => registration,
    },
  };

  const document = {
    baseURI: 'https://medsentry.test/',
    getElementById() {
      return null;
    },
    querySelector() {
      return null;
    },
  };

  vm.runInNewContext(startupSource, {
    window,
    navigator,
    document,
    sessionStorage: {
      getItem() {
        return null;
      },
      setItem() {},
      removeItem() {},
    },
    localStorage: {
      getItem() {
        return null;
      },
    },
    URL,
    console,
    setTimeout,
    clearTimeout,
    CustomEvent: class {},
  });

  await windowListeners.get('load')();
  await Promise.resolve();
  updateFound = registration.onupdatefound;
  updateFound();

  installingWorker.state = 'installed';
  installingWorker.onstatechange();

  assert.equal(postedMessages.length, 1);
  assert.equal(postedMessages[0].type, 'SKIP_WAITING');

  serviceWorkerListeners.get('controllerchange')();
  assert.equal(reloads, 1);
});
