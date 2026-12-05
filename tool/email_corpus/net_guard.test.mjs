import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import http from 'node:http';
import { once } from 'node:events';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import './test_support.mjs';
import { fetchPublicImage, hasBadPort, isLocalHostName, isNonPublicAddress, isTrackerSize } from './net_guard.mjs';
import { imageRequests } from './common.mjs';

test('refuses local, benchmark and embedded private addresses', () => {
  for (const ip of [
    '0.0.0.0', '10.2.3.4', '100.64.0.0', '127.0.0.2', '169.254.1.1', '172.31.40.2',
    '192.0.0.1', '192.168.1.2', '198.19.2.3', '224.0.0.1', '::', '::1',
    'fc00::1234', 'fe80::1234', 'fec0::1234', 'ff01::1', '::ffff:127.0.0.1',
    '::10.0.0.1', '64:ff9b::192.168.0.1',
  ]) assert.equal(isNonPublicAddress(ip), true, ip);
  for (const ip of ['1.1.1.1', '100.128.0.1', '172.32.1.1', '2606:4700::1111']) {
    assert.equal(isNonPublicAddress(ip), false, ip);
  }
  for (const host of ['localhost', 'x.localhost.', 'example.local', 'x.home.arpa', 'x.internal']) {
    assert.equal(isLocalHostName(host), true, host);
  }
  assert.equal(isLocalHostName('localhost.example.test'), false);
  assert.equal(hasBadPort(new URL('http://example.test:25')), true);
  assert.equal(hasBadPort(new URL('https://example.test')), false);
});

test('uses the declared pixel sides for trackers', () => {
  const [small, large, background] = imageRequests(
    '<img src="https://img.example.test/t" width="10" style="width:2px; height:1px">' +
    '<img src="https://img.example.test/t" width="20" height="1">' +
    '<table background="https://img.example.test/t">',
  );
  assert.equal(isTrackerSize(small.width, small.height), true);
  assert.equal(isTrackerSize(large.width, large.height), false);
  assert.equal(isTrackerSize(background.width, background.height), false);
  assert.equal(isTrackerSize(2, null), true);
});

test('does not connect to loopback or to any host with a private DNS answer', async (t) => {
  let hits = 0;
  const server = http.createServer((_request, response) => {
    hits++;
    response.end();
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => server.close());
  const { port } = server.address();
  const options = { maxBytes: 128, timeoutMs: 1000, lookup: async () => [
    { address: '1.1.1.1', family: 4 }, { address: '127.0.0.1', family: 4 },
  ] };
  for (const host of ['127.0.0.1', 'localhost', 'mixed.example.test']) {
    assert.deepEqual(
      await fetchPublicImage('http://' + host + ':' + port + '/', options),
      { status: 'blocked-private' },
    );
  }
  assert.equal(hits, 0);
});

test('asset CLI requires public consent before checking even a missing path', () => {
  const command = fileURLToPath(new URL('./assets.mjs', import.meta.url));
  const run = spawnSync(process.execPath, [command, 'does-not-exist'], { encoding: 'utf8' });
  assert.equal(run.status, 2);
  assert.match(run.stderr, /pass --public-corpus only for public templates/);
});
