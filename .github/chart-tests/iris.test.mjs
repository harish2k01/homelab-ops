import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { parseAllDocuments } from 'yaml';

const render = (...args) =>
  parseAllDocuments(execFileSync('helm', ['template', 'iris', 'charts/iris', '--namespace', 'iris', ...args], { encoding: 'utf8' }))
    .map(d => d.toJSON())
    .filter(Boolean);
const names = (docs, kind) => docs.filter(d => d.kind === kind).map(d => d.metadata.name).sort();

test('iris: one locked-down pod with its tokens from external Secrets', () => {
  const docs = render();
  const dep = docs.find(d => d.kind === 'Deployment');
  assert.ok(dep.spec.replicas <= 1, 'one writer for the history file');
  assert.equal(dep.spec.strategy.type, 'Recreate');
  const c = dep.spec.template.spec.containers[0];
  assert.equal(c.securityContext.readOnlyRootFilesystem, true);
  assert.deepEqual(c.envFrom, [{ secretRef: { name: 'iris-auth' } }, { secretRef: { name: 'iris-integrations', optional: true } }]);
  assert.ok(!c.env.some(e => /TOKEN|JSON/.test(e.name)), 'secrets come only from the Secrets');
  assert.ok(docs.every(d => d.kind !== 'Secret'), 'the chart never creates a Secret');
});

test('iris: the history survives app deletion and is backed up', () => {
  const { metadata } = render().find(d => d.kind === 'PersistentVolumeClaim');
  assert.equal(metadata.annotations['argocd.argoproj.io/sync-options'], 'Delete=false');
  assert.equal(metadata.labels['recurring-job-group.longhorn.io/backup'], 'enabled');
});

test('iris: switching actions off removes the role that allows them', () => {
  assert.deepEqual(names(render(), 'ClusterRole'), ['iris-actions', 'iris-readonly']);
  const off = render('--set', 'actions.enabled=false');
  assert.deepEqual(names(off, 'ClusterRole'), ['iris-readonly']);
  assert.deepEqual(names(off, 'ClusterRoleBinding'), ['iris-readonly']);
  assert.equal(off.find(d => d.kind === 'Deployment').spec.template.spec.containers[0].env.find(e => e.name === 'ACTIONS_ENABLED').value, 'false');
});

test('iris: the read-only role cannot read Secrets, and no route reaches the rack feed', () => {
  const docs = render();
  const role = docs.find(d => d.kind === 'ClusterRole' && d.metadata.name === 'iris-readonly');
  assert.ok(role.rules.every(r => !r.resources.includes('secrets') && r.verbs.every(v => ['get', 'list', 'watch'].includes(v))));
  for (const route of docs.filter(d => d.kind === 'HTTPRoute'))
    for (const rule of route.spec.rules) for (const ref of rule.backendRefs) assert.deepEqual([ref.name, ref.port], ['iris-backend', 8080]);
});
