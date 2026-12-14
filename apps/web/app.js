'use strict';

const http = require('node:http');
const {timingSafeEqual} = require('node:crypto');

function readCatalog(url) {
  return new Promise((resolve, reject) => {
    const request = http.get(url, {timeout: 3000}, response => {
      let body = '';
      response.setEncoding('utf8');
      response.on('data', chunk => { body += chunk; });
      response.on('error', reject);
      response.on('end', () => {
        if (response.statusCode !== 200) {
          reject(new Error(`Catalog returned HTTP ${response.statusCode}`));
          return;
        }
        try {
          resolve(JSON.parse(body));
        } catch (error) {
          reject(error);
        }
      });
    });
    request.on('timeout', () => request.destroy(new Error('Catalog request timed out')));
    request.on('error', reject);
  });
}

function createHandler({app, catalogUrl, diagnosticKey, reportError}) {
  if (!['app-a', 'app-b'].includes(app) || !diagnosticKey || !reportError) {
    throw new Error('Application identity, diagnostic secret and error reporter are required');
  }
  return async (request, response) => {
    response.setHeader('Content-Type', 'application/json');
    const path = new URL(request.url, 'http://localhost').pathname;
    if (path === '/healthz') {
      response.end('{"status":"healthy"}');
      return;
    }
    if (path === '/simulate-error' || path === `/${app}/simulate-error`) {
      const provided = Buffer.from(request.headers['x-assessment-key'] || '');
      const expected = Buffer.from(diagnosticKey);
      if (provided.length !== expected.length || !timingSafeEqual(provided, expected)) {
        response.writeHead(403);
        response.end('{"error":"forbidden"}');
        return;
      }
      const error = new Error(`Controlled assessment exception in ${app}`);
      reportError(error);
      response.writeHead(500);
      response.end('{"error":"controlled assessment exception"}');
      return;
    }
    if (!['/', `/${app}`].includes(path)) {
      response.writeHead(404);
      response.end('{"error":"not found"}');
      return;
    }
    if (app === 'app-b') {
      response.end(JSON.stringify({application: app, service: 'catalog', items: ['logging', 'metrics', 'dashboards']}));
      return;
    }
    try {
      const catalog = await readCatalog(catalogUrl);
      response.setHeader('Content-Type', 'text/html');
      const escaped = JSON.stringify(catalog).replace(/[&<>"]/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;'}[c]));
      response.end(`<h1>Application A</h1><p>Storefront calling Application B</p><pre>${escaped}</pre><a href="/app-b">Catalog</a>`);
    } catch (error) {
      reportError(error);
      response.writeHead(503);
      response.end('{"error":"catalog unavailable"}');
    }
  };
}

module.exports = {createHandler};
