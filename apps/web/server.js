'use strict';

const app = process.env.APP_NAME;
const projectId = process.env.GOOGLE_CLOUD_PROJECT;
const {NodeSDK} = require('@opentelemetry/sdk-node');
const {HttpInstrumentation} = require('@opentelemetry/instrumentation-http');
const {resourceFromAttributes} = require('@opentelemetry/resources');
const {OTLPTraceExporter} = require('@opentelemetry/exporter-trace-otlp-http');
const {GoogleAuth} = require('google-auth-library');
const {diag, DiagConsoleLogger, DiagLogLevel} = require('@opentelemetry/api');
diag.setLogger(new DiagConsoleLogger(), DiagLogLevel.WARN);
const auth = new GoogleAuth({scopes: 'https://www.googleapis.com/auth/cloud-platform'});
const telemetry = new NodeSDK({
  traceExporter: new OTLPTraceExporter({
    url: 'https://telemetry.googleapis.com/v1/traces',
    headers: async () => {
      const client = await auth.getClient();
      return Object.fromEntries((await client.getRequestHeaders()).entries());
    }
  }),
  resource: resourceFromAttributes({
    'gcp.project_id': projectId,
    'service.name': app,
    'service.version': 'assessment-v2',
    'k8s.cluster.name': process.env.CLUSTER_NAME
  }),
  instrumentations: [new HttpInstrumentation({ignoreIncomingRequestHook: request => request.url === '/healthz'})]
});
telemetry.start();
const http = require('node:http');
const profiler = require('@google-cloud/profiler');
const {ErrorReporting} = require('@google-cloud/error-reporting');
const {SecretManagerServiceClient} = require('@google-cloud/secret-manager');
const {createHandler} = require('./app');

async function main() {
  const secrets = new SecretManagerServiceClient({projectId});
  const [version] = await secrets.accessSecretVersion({
    name: `projects/${projectId}/secrets/gke-assessment-diagnostic-key/versions/latest`
  });
  const diagnosticKey = version.payload.data.toString('utf8').trim();
  const errors = new ErrorReporting({projectId, reportMode: 'always', serviceContext: {service: app, version: 'assessment-v2'}});
  const reportError = error => {
    console.error(JSON.stringify({severity: 'ERROR', service: app, message: error.stack}));
    errors.report(error);
  };
  await profiler.start({projectId, serviceContext: {service: app, version: 'assessment-v2'}});
  const handler = createHandler({
    app,
    catalogUrl: process.env.CATALOG_URL || 'http://app-b/app-b',
    diagnosticKey,
    reportError
  });
  const server = http.createServer(handler);
  server.listen(3000, '0.0.0.0', () => {
    console.log(JSON.stringify({severity: 'INFO', service: app, message: 'Listening on port 3000; Secret Manager loaded and telemetry initialized'}));
  });
  process.on('SIGTERM', () => server.close(async () => {
    await telemetry.shutdown();
    process.exit(0);
  }));
}

main().catch(error => {
  console.error(JSON.stringify({severity: 'CRITICAL', service: app, message: error.stack}));
  process.exit(1);
});
