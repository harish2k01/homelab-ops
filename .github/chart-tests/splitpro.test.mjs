import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { parseAllDocuments } from 'yaml';

const docs = parseAllDocuments(execFileSync('helm', ['template', 'splitpro', 'charts/splitpro', '--namespace', 'splitpro'], { encoding: 'utf8' }))
  .map(d => d.toJSON())
  .filter(Boolean);
const find = (kind, name) => docs.find(d => d.kind === kind && d.metadata.name === name);
const pod = find('Deployment', 'splitpro').spec.template.spec;
const app = pod.containers.find(c => c.name === 'splitpro');
const env = Object.fromEntries(app.env.map(e => [e.name, e.value ?? e.valueFrom]));

test('splitpro: only invited people can sign in', () => {
  assert.equal(env.INVITE_ONLY, 'true');
  assert.equal(env.DISABLE_EMAIL_SIGNUP, 'true');
});

test('splitpro: the only way in is the rate-limited proxy', () => {
  assert.equal(env.HOSTNAME, '127.0.0.1');
  assert.equal(app.ports, undefined);
  assert.equal(find('Service', 'splitpro').spec.ports[0].targetPort, 'http');
  assert.equal(pod.containers.find(c => c.name === 'proxy').ports[0].name, 'http');
  const conf = find('ConfigMap', 'splitpro-proxy').data['default.conf'];
  assert.match(conf, /location ~\* \^\/api\/auth\/callback \{\s+limit_req zone=code_attempts/);
  assert.match(conf, /location ~\* \^\/api\/auth\/signin \{\s+limit_req zone=code_emails/);
});

test('splitpro: credentials come only from Secrets', () => {
  assert.ok(docs.every(d => d.kind !== 'Secret'));
  assert.deepEqual(app.envFrom, [{ secretRef: { name: 'splitpro-secret' } }]);
  assert.deepEqual(env.DATABASE_URL, { secretKeyRef: { name: 'splitpro-postgres-app', key: 'uri' } });
  assert.ok(!app.env.some(e => /SECRET|PASSWORD/.test(e.name)));
});

test('splitpro: database has pg_cron and expires sign-in codes', () => {
  const { spec } = find('Cluster', 'splitpro-postgres');
  assert.deepEqual(spec.postgresql.shared_preload_libraries, ['pg_cron']);
  assert.equal(spec.postgresql.parameters['cron.database_name'], spec.bootstrap.initdb.database);
  assert.equal(spec.postgresql.parameters['cron.use_background_workers'], 'on');
  const sql = spec.bootstrap.initdb.postInitApplicationSQL;
  assert.match(sql[0], /pg_cron/);
  assert.match(sql.at(-1), /DELETE FROM public\."VerificationToken".*interval '15 minutes'/s);
});

test('splitpro: expenses and receipts survive app deletion', () => {
  for (const d of [find('Cluster', 'splitpro-postgres'), find('PersistentVolumeClaim', 'splitpro-data')])
    assert.equal(d.metadata.annotations['argocd.argoproj.io/sync-options'], 'Prune=false,Delete=false');
});

test('splitpro: each hostname is on the right gateway', () => {
  const route = key => find('HTTPRoute', `splitpro-${key}`).spec;
  assert.equal(route('internal').parentRefs[0].name, 'traefik-gateway');
  assert.ok(route('internal').hostnames.every(h => h.endsWith('.k8s.harish2k01.xyz')));
  assert.equal(route('external').parentRefs[0].name, 'traefik-external-gateway');
  assert.ok(route('external').hostnames.every(h => !h.includes('.k8s.')));
});
