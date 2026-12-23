"""#4064: limpador de máquinas esquecidas e escolha da zona da green, com um `aws` de mentira. Nada sai para a rede."""
import json
import os
from datetime import datetime, timedelta, timezone
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
GUARD = ROOT / '.github/scripts/chatwoot_ec2_ebs_guard.py'
DEPLOY = ROOT / '.github/workflows/deploy-hub2you-blue-green.yml'
P = '/chatwoot/prod/blue-green/'

FAKE = '''#!{python}
import json, os, sys
path = os.environ['FAKE_STATE']; state = json.load(open(path)); a = sys.argv[1:]
state['calls'].append(a[:2])
def out(value): json.dump(state, open(path, 'w')); print(json.dumps(value)); sys.exit(0)
def fail(code): json.dump(state, open(path, 'w')); sys.stderr.write('An error occurred (%s) on i-segredo arn:aws:x' % code); sys.exit(254)
if a[1] in state.get('fail', []): fail('AccessDenied')
if a[1] == 'get-parameter':
    name = a[a.index('--name') + 1]
    reads = state.setdefault('reads', {{}}); reads[name] = reads.get(name, 0) + 1
    later = state.get('later', {{}}).get(name)
    value = later if later is not None and reads[name] > 1 else state['parameters'].get(name)
    if reads[name] > state.get('fail_after', {{}}).get(name, 99): fail('ThrottlingException')
    if value is None: fail('ParameterNotFound')
    if '--query' in a: json.dump(state, open(path, 'w')); print(value); sys.exit(0)
    out({{'Parameter': {{'Value': value, 'LastModifiedDate': state['changed'].get(name, '2026-12-01T09:36:18.257000-03:00')}}}})
if '--query' in a:
    query = a[a.index('--query') + 1]
    if query == 'Reservations[0].Instances[0]':
        out({{'SubnetId': 'subnet-a', 'SecurityGroups': [{{'GroupId': 'sg-1'}}], 'IamInstanceProfile': {{'Arn': 'arn:aws:x/perfil'}}}})
    print('subnet-a\tsubnet-d' if 'SubnetId' in query else 'valor'); sys.exit(0)
if a[1] == 'describe-instances':
    assert 'Name=instance-state-name,Values=stopped' in a and 'Name=tag:Name,Values=pref-*' in a
    only = a[a.index('--instance-ids') + 1] if '--instance-ids' in a else None
    if only in state.get('restarted', []): out({{'Reservations': []}})
    out({{'Reservations': [{{'Instances': [i]}} for i in state['instances'] if only in (None, i['InstanceId'])]}})
if a[1] == 'terminate-instances':
    state['terminated'].append(a[a.index('--instance-ids') + 1]); out({{}})
raise SystemExit('chamada inesperada: %s' % a)
'''


def machine(name, hours, reason=None):
    stopped = datetime.now(timezone.utc) - timedelta(hours=hours)
    return {'InstanceId': name, 'LaunchTime': '2026-12-12T11:58:00+00:00',
            'StateTransitionReason': f'User initiated ({stopped:%Y-%m-%d %H:%M:%S} GMT)' if reason is None else reason}


class Base(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        fake = self.dir / 'aws'
        fake.write_text(FAKE.format(python=sys.executable))
        fake.chmod(0o755)
        self.state = {'calls': [], 'terminated': [], 'instances': [], 'changed': {}, 'parameters': {
            P + 'current-instance-id': 'i-atual', P + 'previous-instance-id': 'i-rollback'}}

    def execute(self, command, **env):
        path = self.dir / 'state.json'
        path.write_text(json.dumps(self.state))
        done = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False,
                              env={**os.environ, 'PATH': f'{self.dir}:{os.environ["PATH"]}', 'FAKE_STATE': str(path), **env})
        self.state = json.loads(path.read_text())
        return done


class GuardTest(Base):
    def guard(self, mode='cleanup', *extra):
        done = self.execute([sys.executable, str(GUARD), '--mode', mode, '--name-prefix', 'pref-',
                             '--current-instance-parameter', P + 'current-instance-id',
                             '--previous-instance-parameter', P + 'previous-instance-id',
                             '--deploy-freeze-parameter', P + 'deploy-freeze',
                             '--deploy-freeze-released-parameter', P + 'deploy-freeze-released', *extra])
        # Log público (#2032): nenhum ID nem texto cru da AWS, em nenhum cenário.
        for leak in ('i-atual', 'i-rollback', 'i-velha', 'i-recente', 'i-sem-data', 'i-guardada', 'i-n2', 'i-segredo', 'arn:', 'Traceback'):
            self.assertNotIn(leak, done.stdout)
        return done

    def test_terminates_only_the_forgotten_machine(self):
        self.state['instances'] = [machine('i-atual', 90), machine('i-rollback', 90), machine('i-recente', 23),
                                   machine('i-sem-data', 90, reason=''), machine('i-velha', 25),
                                   {**machine('i-guardada', 90), 'Tags': [{'Key': 'Guardar', 'Value': ''}]}]
        self.assertEqual(self.guard().returncode, 0)
        self.assertEqual(self.state['terminated'], ['i-velha'])

    def test_inventory_only_lists(self):
        self.state['instances'] = [machine('i-velha', 25)]
        done = self.guard('inventory')
        self.assertIn('Máquinas esquecidas: 1', done.stdout)
        self.assertEqual(self.state['terminated'], [])

    def test_missing_pointer_or_read_error_terminates_nothing(self):
        for change in ({'parameters': {P + 'current-instance-id': 'i-atual'}}, {'fail': ['get-parameter']},
                       {'parameters': {P + 'previous-instance-id': 'i-rollback'}}, {'fail': ['describe-instances']},
                       {'parameters': {P + 'current-instance-id': 'None', P + 'previous-instance-id': 'i-rollback'}},
                       {'changed': {P + 'previous-instance-id': 'ontem'}}):
            with self.subTest(change=change):
                self.setUp()
                self.state['instances'] = [machine('i-velha', 25)]
                self.state.update(change)
                self.assertEqual(self.guard().returncode, 1)
                self.assertEqual(self.state['terminated'], [])

    def test_freeze_stops_the_cleanup_and_release_allows_it(self):
        self.state['instances'] = [machine('i-velha', 25)]
        self.state['parameters'][P + 'deploy-freeze'] = 'on:1:1:trava'
        self.assertEqual(self.guard().returncode, 0)
        self.assertEqual(self.state['terminated'], [])
        self.state['parameters'][P + 'deploy-freeze-released'] = 'on:1:1:trava'
        self.guard()
        self.assertEqual(self.state['terminated'], ['i-velha'])

    def test_unknown_freeze_terminates_nothing(self):
        self.state['instances'] = [machine('i-velha', 25)]
        self.state['parameters'][P + 'deploy-freeze'] = 'talvez'
        self.assertEqual(self.guard().returncode, 1)
        self.assertEqual(self.state['terminated'], [])

    def test_machine_that_became_the_rollback_meanwhile_stays(self):
        self.state['instances'] = [machine('i-velha', 25)]
        self.state['later'] = {P + 'previous-instance-id': 'i-velha'}
        self.assertEqual(self.guard().returncode, 0)
        self.assertEqual(self.state['terminated'], [])

    def test_deploy_in_progress_terminates_nothing(self):
        # A de rollback (i-n2) está parada há dias e o deploy acabou de trocar o ponteiro para a blue, que ainda roda.
        recent = (datetime.now(timezone.utc) - timedelta(minutes=5)).isoformat()
        for name in ('current-instance-id', 'previous-instance-id'):
            with self.subTest(changed=name):
                self.setUp()
                self.state['instances'] = [machine('i-n2', 90)]
                self.state['changed'] = {P + name: recent}
                self.assertEqual(self.guard().returncode, 0)
                self.assertEqual(self.state['terminated'], [])

    def test_failed_deploy_with_both_pointers_on_the_blue_terminates_nothing(self):
        self.state['instances'] = [machine('i-n2', 90)]
        self.state['parameters'][P + 'previous-instance-id'] = 'i-atual'
        self.assertEqual(self.guard().returncode, 1)
        self.assertEqual(self.state['terminated'], [])

    def test_read_error_between_two_machines_keeps_the_second(self):
        # Leituras de PREVIOUS: a da lista, a da primeira máquina e a da segunda, que falha.
        self.state['instances'] = [machine('i-velha', 90), machine('i-n2', 80)]
        self.state['fail_after'] = {P + 'previous-instance-id': 2}
        self.assertEqual(self.guard().returncode, 1)
        self.assertEqual(self.state['terminated'], ['i-velha'])

    def test_machine_restarted_after_the_list_stays(self):
        self.state['instances'] = [machine('i-velha', 90), machine('i-n2', 80)]
        self.state['restarted'] = ['i-velha']
        self.assertEqual(self.guard().returncode, 0)
        self.assertEqual(self.state['terminated'], ['i-n2'])

    def test_never_accepts_less_than_a_day(self):
        self.assertEqual(self.guard('cleanup', '--min-stopped-hours', '1').returncode, 2)


class GreenSubnetTest(Base):
    """Roda o passo inteiro do deploy que descobre a infraestrutura e olha a sub-rede entregue ao run-instances."""

    def choose(self):
        lines = DEPLOY.read_text().splitlines()
        start = lines.index('        run: |', lines.index('      - name: Discover current infrastructure')) + 1
        end = next(i for i in range(start, len(lines)) if lines[i] and not lines[i].startswith('          '))
        script = '\n'.join(line[10:] for line in lines[start:end])
        files = {name: str(self.dir / name) for name in ('GITHUB_ENV', 'BASH_ENV')}
        done = self.execute(['bash', '-eo', 'pipefail', '-c', script], ALB_NAME='alb', RUNNER_TEMP=str(self.dir),
                            PREVIOUS_INSTANCE_PARAMETER=P + 'previous-instance-id',
                            PREVIOUS_TG_PARAMETER=P + 'previous-target-group-arn',
                            GREEN_SUBNET_PARAMETER=P + 'green-subnet-id', **files)
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertNotIn('subnet-', done.stdout)
        self.assertNotIn('arn:', done.stdout)
        exported = (self.dir / 'deploy-estado.sh').read_text().splitlines()
        return next(line for line in exported if line.startswith('export SUBNET_ID=')).partition('=')[2], done.stdout

    def test_without_parameter_keeps_the_blue_subnet(self):
        self.assertEqual(self.choose()[0], 'subnet-a')

    def test_parameter_enabled_in_the_load_balancer_wins(self):
        self.state['parameters'][P + 'green-subnet-id'] = 'subnet-d'
        self.assertEqual(self.choose()[0], 'subnet-d')

    def test_subnet_outside_the_load_balancer_is_ignored_with_a_warning(self):
        for value in ('subnet-c', 'subnet', 'us-east-1d', 'subnet-a subnet-d', '*'):
            with self.subTest(value=value):
                self.state['parameters'][P + 'green-subnet-id'] = value
                subnet, log = self.choose()
                self.assertEqual(subnet, 'subnet-a')
                self.assertIn('::warning::', log)

    def test_read_error_keeps_the_blue_subnet(self):
        self.state['parameters'][P + 'green-subnet-id'] = 'subnet-d'
        self.state['fail'] = ['get-parameter']
        self.assertEqual(self.choose()[0], 'subnet-a')


if __name__ == '__main__':
    unittest.main()
