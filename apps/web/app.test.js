'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const {createHandler} = require('./app');

async function serve(t, options) {
  const server = http.createServer(createHandler(options));
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  return `http://127.0.0.1:${server.address().port}`;
}

test('storefront calls the independent catalog application', async t => {
  const catalog = await serve(t, {app: 'app-b', diagnosticKey: 'test-only', reportError: assert.fail});
  const storefront = await serve(t, {app: 'app-a', catalogUrl: `${catalog}/app-b`, diagnosticKey: 'test-only', reportError: assert.fail});
  const response = await fetch(`${storefront}/app-a`);
  assert.equal(response.status, 200);
  assert.match(await response.text(), /Storefront calling Application B/);
});

test('catalog failures are reported and returned as explicit 503s', async t => {
  const reported = [];
  const catalog = await serve(t, {app: 'app-b', diagnosticKey: 'test-only', reportError: assert.fail});
  const storefront = await serve(t, {app: 'app-a', catalogUrl: `${catalog}/missing`, diagnosticKey: 'test-only', reportError: e => reported.push(e)});
  assert.equal((await fetch(`${storefront}/app-a`)).status, 503);
  assert.match(reported[0].message, /Catalog returned HTTP 404/);
});

test('diagnostic exceptions require the Secret Manager key', async t => {
  const reported = [];
  const url = await serve(t, {app: 'app-b', diagnosticKey: 'test-only', reportError: e => reported.push(e)});
  assert.equal((await fetch(`${url}/simulate-error`)).status, 403);
  assert.equal(reported.length, 0);
  assert.equal((await fetch(`${url}/simulate-error`, {headers: {'x-assessment-key': 'test-only'}})).status, 500);
  assert.equal(reported.length, 1);
});
