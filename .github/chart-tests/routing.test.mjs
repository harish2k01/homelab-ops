import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { parseAllDocuments } from 'yaml';

for (const [name, namespace, publicHost] of [['portfolio-next', 'portfolio', ['harish2k01.xyz', 'www.harish2k01.xyz']], ['portfolio-v3', 'portfolio', ['harish2k01.xyz', 'www.harish2k01.xyz']], ['portfolio-tracker', 'portfolio-tracker', null], ['railwatch', 'railwatch', null], ['firefly-mcp', 'firefly-iii', ['firefly-mcp.harish2k01.xyz']]]) {
  test(`${name}: local app routes stay on the intended Gateways`, () => {
    const docs = parseAllDocuments(execFileSync('helm', ['template', name, `charts/${name}`, '--namespace', namespace], { encoding: 'utf8' })).map(d => d.toJSON()).filter(Boolean);
    const routes = docs.filter(d => d.kind === 'HTTPRoute');
    // RailWatch keeps its pre-chart route name, so it is the internal route.
    const internal = routes.find(r => r.metadata.name.endsWith('-internal') || r.metadata.name === name);
    assert.ok(internal);
    assert.ok(internal.spec.parentRefs.every(p => p.name === 'traefik-gateway'));
    assert.ok(internal.spec.hostnames.every(h => h.includes('.k8s.')));
    const external = routes.find(r => r.metadata.name.endsWith('-external'));
    if (publicHost) {
      assert.deepEqual(external.spec.hostnames, publicHost);
      assert.ok(external.spec.parentRefs.every(p => p.name === 'traefik-external-gateway'));
    } else assert.equal(external, undefined);
  });
}

test('portfolio-v3: only the mail sender holds the mail password, and gets no visitors', () => {
  const docs = parseAllDocuments(execFileSync('helm', ['template', 'portfolio-v3', 'charts/portfolio-v3', '--namespace', 'portfolio'], { encoding: 'utf8' })).map(d => d.toJSON()).filter(Boolean);
  const find = (kind, name) => docs.find(d => d.kind === kind && d.metadata.name === name);
  const web = find('Deployment', 'portfolio-v3').spec.template;
  const sender = find('Deployment', 'portfolio-v3-contact').spec.template;
  const secrets = pod => (pod.spec.volumes ?? []).filter(v => v.secret).map(v => v.secret.secretName);
  assert.deepEqual(secrets(web), []);
  assert.deepEqual(secrets(sender), ['portfolio-v3-contact']);
  assert.equal(sender.spec.containers[0].image, web.spec.containers[0].image);
  const picks = (service, pod) => Object.entries(find('Service', service).spec.selector).every(([k, v]) => pod.metadata.labels[k] === v);
  assert.ok(picks('portfolio-v3', web) && !picks('portfolio-v3', sender));
  assert.ok(picks('portfolio-v3-contact', sender) && !picks('portfolio-v3-contact', web));
  for (const route of docs.filter(d => d.kind === 'HTTPRoute'))
    assert.ok(route.spec.rules.every(r => r.backendRefs.every(b => b.name === 'portfolio-v3')));
});
