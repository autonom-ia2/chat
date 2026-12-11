"""Exercise the apt installer without sudo, apt or network access."""
import os
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name('apt-install.sh')


class AptMirrorTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = SCRIPT.read_text()
        command = next(shlex.split(line) for line in source.splitlines() if line.strip().startswith('sudo sed '))
        cls.sed_args = [arg for arg in command[2:-1] if arg != '-i']

    def rewrite(self, text):
        return subprocess.run(['sed', *self.sed_args], input=text, text=True, capture_output=True, check=True).stdout

    def test_cloud_mirrors_use_official_https_preserving_paths_and_priorities(self):
        mirrors = (
            'http://us-east-2.ec2.archive.ubuntu.com/ubuntu/\tpriority:1\n'
            'https://eu-west-1.ec2.archive.ubuntu.com/ubuntu/\tpriority:2\n'
            'http://azure.archive.ubuntu.com/ubuntu/\tpriority:3\n'
        )
        expected = ''.join(f'https://archive.ubuntu.com/ubuntu/\tpriority:{priority}\n' for priority in range(1, 4))

        self.assertEqual(self.rewrite(mirrors), expected)

    def test_other_hosts_are_unchanged(self):
        mirrors = (
            'https://archive.ubuntu.com/ubuntu/\tpriority:1\n'
            'https://security.ubuntu.com/ubuntu/\tpriority:2\n'
            'https://mirror.example.com/ubuntu/\tpriority:3\n'
            'https://us-east-2.ec2.archive.ubuntu.com.example.org/ubuntu/\tpriority:4\n'
        )

        self.assertEqual(self.rewrite(mirrors), mirrors)

    def test_rewrite_is_idempotent(self):
        mirrors = self.rewrite('http://us-east-2.ec2.archive.ubuntu.com/ubuntu/\tpriority:1\n')

        self.assertEqual(self.rewrite(mirrors), mirrors)


# Fakes for the commands the installer calls. State lives in $STUB: "instalados" ("package version" per line) and
# "chamadas" (one line per apt-get/dpkg call). A fake .deb is named after its package and holds its version (1.0
# when empty). Knobs: STUB_UPDATE_RC, STUB_SEM_INDICE, STUB_CACHE_RC (apt-get
# --no-download), STUB_DPKG_RC (dpkg -i).
STUBS = {
    'sudo': 'exec env "$@"',
    'timeout': 'shift 3; exec "$@"',
    'sleep': 'exit 0',
    'dpkg-query': '\n'.join([
        'linha=$(grep "^${@: -1} " "$STUB/instalados" | tail -1) || exit 1',
        'case $2 in *Version*) printf "installed %s" "${linha#* }" ;; *) printf installed ;; esac',
    ]),
    'dpkg-deb': '\n'.join([
        '[ "$3" = Package ] && exec basename "$2" .deb',
        'versao=$(cat "$2"); echo "${versao:-1.0}"',
    ]),
    'apt-cache': '[ -z "${STUB_SEM_INDICE:-}" ]',
    'dpkg': '\n'.join([
        'echo "dpkg $*" >> "$STUB/chamadas"',
        'if [ "$1" = --compare-versions ]; then',
        '  [ "$2" = "$4" ] || [ "$(printf "%s\\n" "$2" "$4" | sort -V | tail -1)" = "$2" ]; exit',
        'fi',
        '[ "$1" = -i ] || exit 0',
        '[ "${STUB_DPKG_RC:-0}" = 0 ] || exit "$STUB_DPKG_RC"',
        'shift; for deb in "$@"; do versao=$(cat "$deb"); echo "$(basename "$deb" .deb) ${versao:-1.0}" >> "$STUB/instalados"; done',
    ]),
    'apt-get': '\n'.join([
        'echo "apt-get $*" >> "$STUB/chamadas"',
        'case " $* " in',
        '  *" update "*) exit "${STUB_UPDATE_RC:-0}" ;;',
        '  *" --no-download "*)',
        '    case " $* " in *.deb*) [ "${STUB_CACHE_RC:-0}" = 0 ] || exit "$STUB_CACHE_RC" ;; *)',
        '      # Only checking: fails (would need to download) when a requested name is not installed or provided.',
        '      for a in "$@"; do case $a in -*|install|*=*) ;; *)',
        '        real=$(grep "^$a " "$STUB/provides" 2>/dev/null | cut -d" " -f2); real=${real:-$a}',
        '        grep -q "^$real " "$STUB/instalados" || exit 100 ;; esac; done; exit 0 ;; esac ;;',
        '  *" --download-only "*)',
        '    for a in "$@"; do case $a in Dir::Cache::archives=*) dir=${a#*=} ;; esac; done',
        '    touch "$dir/ffmpeg.deb" "$dir/libavcodec60.deb"; exit 0 ;;',
        'esac',
        'for a in "$@"; do case $a in',
        '  *.deb) versao=$(cat "$a"); echo "$(basename "$a" .deb) ${versao:-1.0}" >> "$STUB/instalados" ;;',
        '  -*|install|*=*) ;;',
        '  *) echo "$a 1.0" >> "$STUB/instalados" ;;',
        'esac; done',
    ]),
}


class AptInstallTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for name, body in STUBS.items():
            path = self.bin / name
            path.write_text(f'#!/usr/bin/env bash\n{body}\n')
            path.chmod(0o755)
        (self.root / 'instalados').write_text('libc6 2.0\nlibx265 1.0\n')
        (self.root / 'chamadas').write_text('')
        self.debs = self.root / 'debs'
        self.debs.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, *args, **knobs):
        env = {**os.environ, 'PATH': f'{self.bin}:{os.environ["PATH"]}', 'STUB': str(self.root), 'APT_ESPERA': '0',
               'APT_MIRRORS': str(self.root / 'sem-mirrors'), **knobs}
        return subprocess.run(['bash', str(SCRIPT), *args], env=env, text=True, capture_output=True)

    def calls(self):
        return (self.root / 'chamadas').read_text().splitlines()

    def installed(self):
        return [line.split()[0] for line in (self.root / 'instalados').read_text().splitlines()]

    def network_installs(self):
        return [call for call in self.calls() if ' install --fix-broken ' in call]

    def test_cache_installs_without_network_and_keeps_what_the_image_has(self):
        for name in ('ffmpeg', 'libavcodec60', 'libc6'):
            (self.debs / f'{name}.deb').touch()
        (self.debs / 'libx265.deb').write_text('1.1')

        result = self.run_script('--do-cache', str(self.debs), 'ffmpeg')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        installs = [call for call in self.calls() if call.startswith('apt-get')]
        self.assertEqual(len(installs), 2, self.calls())
        self.assertIn(f'Dir::Cache::archives={self.debs} install --no-download -y ', installs[0])
        self.assertFalse(any(call.startswith('dpkg -i') for call in self.calls()))
        self.assertTrue(installs[-1].endswith('install --no-download -y ffmpeg'), installs)
        # Older than the image: kept. Newer than the image: upgraded from the cache.
        self.assertNotIn('libc6.deb', installs[0])
        self.assertIn('libx265.deb', installs[0])
        self.assertIn('ffmpeg.deb', installs[0])
        self.assertIn('ffmpeg', self.installed())

    def test_empty_cache_falls_back_to_network(self):
        result = self.run_script('--do-cache', str(self.debs), 'ffmpeg')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.network_installs()), 1)
        self.assertIn('ffmpeg', self.installed())

    def test_virtual_package_name_is_satisfied_by_its_provider(self):
        (self.root / 'provides').write_text('libvips42 libvips42t64\n')
        (self.debs / 'libvips42t64.deb').touch()

        result = self.run_script('--do-cache', str(self.debs), 'libvips42')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.network_installs(), [])
        self.assertIn('instalados do cache pelo apt-get', result.stdout)

    def test_cache_missing_a_requested_package_falls_back_to_network(self):
        (self.debs / 'libavcodec60.deb').touch()

        result = self.run_script('--do-cache', str(self.debs), 'ffmpeg')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.network_installs()), 1)

    def test_cache_refused_by_apt_installs_with_dpkg_without_network(self):
        (self.debs / 'ffmpeg.deb').touch()

        result = self.run_script('--do-cache', str(self.debs), 'ffmpeg', STUB_CACHE_RC='100')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue(any(call.startswith('dpkg -i ') for call in self.calls()))
        self.assertEqual(self.network_installs(), [])
        self.assertFalse(any(' update ' in call for call in self.calls()))
        self.assertIn('ffmpeg', self.installed())

    def test_broken_cache_falls_back_to_network(self):
        (self.debs / 'ffmpeg.deb').touch()

        result = self.run_script('--do-cache', str(self.debs), 'ffmpeg', STUB_CACHE_RC='100', STUB_DPKG_RC='1')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.network_installs()), 1)
        self.assertIn('ffmpeg', self.installed())

    def test_third_party_repository_error_does_not_block_install(self):
        result = self.run_script('ffmpeg', STUB_UPDATE_RC='100')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('ffmpeg', self.installed())

    def test_missing_index_retries_and_fails_without_installing(self):
        result = self.run_script('ffmpeg', STUB_SEM_INDICE='1')

        self.assertEqual(result.returncode, 1)
        self.assertEqual(sum(' update ' in call for call in self.calls()), 3)
        self.assertEqual(self.network_installs(), [])
        self.assertIn('apt não instalou', result.stdout)

    def test_apt_options_pass_through_and_are_not_checked_as_packages(self):
        result = self.run_script('--no-install-recommends', 'xauth')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('--no-install-recommends xauth', self.calls()[-1])
        self.assertIn('xauth', self.installed())

    def test_download_fills_the_cache_folder_without_installing(self):
        result = self.run_script('--baixar-para', str(self.debs), 'ffmpeg')

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(sorted(p.name for p in self.debs.iterdir()), ['ffmpeg.deb', 'libavcodec60.deb'])
        self.assertNotIn('ffmpeg', self.installed())


if __name__ == '__main__':
    unittest.main()
