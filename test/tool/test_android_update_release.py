"""Offline tests for Android update preparation; no GitHub calls are made."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import zipfile


ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / 'tool' / 'android_update_release.py'
FINGERPRINT = 'c7fda3f7d75f09e2350645e1823dabed814cf8c191f3b89e07215c6d336f0c73'


class ReleaseCliTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.apk = self.directory / 'arbitrary input.apk'
        with zipfile.ZipFile(self.apk, 'w') as archive:
            archive.writestr('lib/arm64-v8a/libflutter.so', b'fixture')
        self.aapt = self.fake_tool('aapt', "package: name='org.macrotracker.macro_tracker' versionCode='3' versionName='1.0.0'\n")
        self.signer = self.fake_tool('apksigner', f'Number of signers: 1\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n')

    def fake_tool(self, name, output, status=0):
        path = self.directory / name
        path.write_text(f'#!{sys.executable}\nimport sys\nsys.stdout.write({output!r})\nsys.exit({status})\n')
        path.chmod(0o700)
        return path

    def run_tool(self, *extra):
        return subprocess.run(
            [sys.executable, '-B', str(TOOL), '--verify', str(self.apk),
             '--aapt', str(self.aapt), '--apksigner', str(self.signer), *extra],
            capture_output=True, text=True, env={**os.environ, 'PYTHONDONTWRITEBYTECODE': '1'},
            timeout=30,
        )

    def test_invalid_package_and_version_are_rejected(self):
        cases = [
            ("package: name='other.app' versionCode='3'", 'package'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='2100000001'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='2'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='0'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='-3'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='abc'", 'version'),
            ("package: name='org.macrotracker.macro_tracker'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='3' versionCode='4'", 'version'),
            ("package: name='org.macrotracker.macro_tracker' versionCode='3' versionCodeMajor='1'", 'version'),
            ("garbage", 'package'),
        ]
        for output, message in cases:
            with self.subTest(output=output):
                self.fake_tool('aapt', output + '\n')
                result = self.run_tool()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn(message, result.stderr.lower())
                self.assertNotIn('Traceback', result.stderr)

    def test_untrusted_missing_or_multiple_signers_are_rejected(self):
        cases = [
            f'Signer #1 certificate SHA-256 digest: {"0" * 64}\n',
            '',
            f'Signer #1 certificate SHA-256 digest: {FINGERPRINT}\nSigner #2 certificate SHA-256 digest: {FINGERPRINT}\n',
            f'Signer #1 certificate SHA-256 digest: {FINGERPRINT}\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n',
            f'Signer #2 certificate SHA-256 digest: {FINGERPRINT}\n',
            f'Signer #1 certificate SHA-256 digest: {FINGERPRINT[:-1]}\n',
        ]
        for output in cases:
            with self.subTest(output=output):
                self.fake_tool('apksigner', 'Number of signers: 1\n' + output)
                result = self.run_tool()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn('sign', result.stderr.lower())
                self.assertNotIn('Traceback', result.stderr)

    def test_apksigner_failure_is_reported(self):
        self.fake_tool('apksigner', f'Signer #1 certificate SHA-256 digest: {FINGERPRINT}\n', status=1)
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('apksigner', result.stderr.lower())
        self.assertNotIn('Traceback', result.stderr)

    def test_invalid_zip_or_missing_arm64_flutter_library_are_rejected(self):
        fixtures = [
            ('not a zip', b'not a zip'),
            ('corrupt member', self.apk.read_bytes().replace(b'fixture', b'fixTure')),
        ]
        for name, contents in fixtures:
            with self.subTest(name=name):
                self.apk.write_bytes(contents)
                result = self.run_tool()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn('Traceback', result.stderr)
        for name, entries in [
            ('wrong arch', [('lib/armeabi-v7a/libflutter.so', b'fixture')]),
            ('empty library', [('lib/arm64-v8a/libflutter.so', b'')]),
            ('duplicate member', [('lib/arm64-v8a/libflutter.so', b'a'), ('lib/arm64-v8a/libflutter.so', b'b')]),
        ]:
            with self.subTest(name=name):
                import warnings
                with warnings.catch_warnings():
                    warnings.simplefilter('ignore', UserWarning)
                    with zipfile.ZipFile(self.apk, 'w') as archive:
                        for member, contents in entries:
                            archive.writestr(member, contents)
                result = self.run_tool()
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertNotIn('Traceback', result.stderr)

    def test_over_500_mib_is_rejected_before_external_tools(self):
        with self.apk.open('wb') as stream:
            stream.truncate(500 * 1024 * 1024 + 1)
        self.aapt.unlink()
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('size', result.stderr.lower())
        self.assertNotIn('Traceback', result.stderr)

    def test_apk_changed_during_verification_is_rejected(self):
        output = f'Number of signers: 1\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n'
        self.signer.write_text(
            f'#!{sys.executable}\nimport sys\n'
            "with open(sys.argv[-1], 'ab') as stream: stream.write(b'x')\n"
            f'sys.stdout.write({output!r})\n'
        )
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('changed', result.stderr.lower())
        self.assertNotIn('Traceback', result.stderr)

    def test_inconsistent_signer_count_is_rejected(self):
        self.fake_tool('apksigner', f'Number of signers: 2\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n')
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('sign', result.stderr.lower())

    def test_disappearing_apk_fails_without_traceback(self):
        output = f'Number of signers: 1\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n'
        self.signer.write_text(
            f'#!{sys.executable}\nimport os, sys\n'
            'os.remove(sys.argv[-1])\n'
            f'sys.stdout.write({output!r})\n'
        )
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('failed', result.stderr.lower())
        self.assertNotIn('Traceback', result.stderr)

    def test_subprocesses_use_verify_and_badging_without_shell(self):
        spec = importlib.util.spec_from_file_location('release_tool', TOOL)
        assert spec is not None and spec.loader is not None
        release = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(release)
        badging = "package: name='org.macrotracker.macro_tracker' versionCode='3'\n"
        signer = f'Number of signers: 1\nSigner #1 certificate SHA-256 digest: {FINGERPRINT}\n'
        with mock.patch.object(release.subprocess, 'run', side_effect=[
            subprocess.CompletedProcess([], 0, badging),
            subprocess.CompletedProcess([], 0, signer),
        ]) as run:
            release.verify(self.apk, str(self.aapt), str(self.signer))
        self.assertEqual(run.call_count, 2)
        self.assertEqual(run.call_args_list[0].args[0],
                         [str(self.aapt), 'dump', 'badging', str(self.apk)])
        self.assertEqual(run.call_args_list[1].args[0],
                         [str(self.signer), 'verify', '--verbose', '--print-certs', str(self.apk)])
        for call in run.call_args_list:
            self.assertTrue(call.kwargs['check'])
            self.assertFalse(call.kwargs.get('shell', False))

    def test_publish_requires_explicit_branch(self):
        result = self.run_tool('--publish')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('--branch', result.stderr)

    def test_publish_requires_explicit_source_commit(self):
        result = self.run_tool('--publish', '--branch', 'main')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('--source-commit', result.stderr)

    def test_unimplemented_publisher_never_reports_success(self):
        result = self.run_tool('--publish', '--branch', 'main', '--source-commit', 'a' * 40)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('not implemented', result.stderr.lower())

    def test_verify_accepts_any_input_name_and_reports_release_metadata(self):
        result = self.run_tool()
        self.assertEqual(result.returncode, 0, result.stderr)
        metadata = json.loads(result.stdout)
        self.assertEqual(metadata['version_code'], 3)
        self.assertEqual(metadata['tag'], 'android-update-3')
        self.assertEqual(metadata['asset_name'], 'MacroTracker-update-arm64.apk')
        self.assertEqual(metadata['size_bytes'], self.apk.stat().st_size)
        self.assertEqual(metadata['sha256'], hashlib.sha256(self.apk.read_bytes()).hexdigest())


class PublisherTests(unittest.TestCase):
    def setUp(self):
        spec = importlib.util.spec_from_file_location('release_publisher', TOOL)
        self.release = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.release)
        self.commit = 'a' * 40
        self.meta = {'version_code': 3, 'tag': 'android-update-3',
                     'asset_name': 'MacroTracker-update-arm64.apk',
                     'size_bytes': 1, 'sha256': 'b' * 64}

    def test_gh_only_recognizes_actual_http_404_as_missing(self):
        responses = [
            (1, 'HTTP/2.0 404 Not Found\n\n{"message":"Not Found"}'),
            (1, 'HTTP/2.0 403 Forbidden\n\n{"message":"Not Found"}'),
            (1, ''),
        ]
        for index, (status, output) in enumerate(responses):
            with self.subTest(index=index), mock.patch.object(
                    self.release.subprocess, 'run', return_value=subprocess.CompletedProcess([], status, output, '')) as run:
                if index == 0:
                    self.assertIsNone(self.release.gh_request('GET', 'x', allow_missing=True))
                else:
                    with self.assertRaises(ValueError):
                        self.release.gh_request('GET', 'x', allow_missing=True)
                self.assertFalse(run.call_args.kwargs.get('shell', False))

    def clean_git(self, *args):
        if args[0] == 'status':
            return ''
        if args[0] == 'rev-parse':
            return self.commit + '\n'
        if args[0] == 'remote':
            return 'https://github.com/kingkoolaid96/MacroTracker.git\n'
        raise AssertionError(args)

    def clean_gh(self, method, path, **kwargs):
        self.assertEqual(method, 'GET')
        if path == 'repos/kingkoolaid96/MacroTracker':
            return {'full_name': 'kingkoolaid96/MacroTracker', 'permissions': {'push': True}}
        if '/branches/' in path:
            return {'commit': {'sha': self.commit}}
        if '/git/ref/tags/' in path or '/releases/tags/' in path:
            return None
        if '/tags?' in path or '/releases?' in path:
            return []
        raise AssertionError(path)

    def test_clean_preflight_checks_exact_remote_branch(self):
        with mock.patch.object(self.release, 'git_output', side_effect=self.clean_git), \
             mock.patch.object(self.release, 'gh_request', side_effect=self.clean_gh) as gh:
            self.release.preflight('release/test', self.commit, self.meta)
        self.assertTrue(any('/branches/release%2Ftest' in c.args[1] for c in gh.call_args_list))
        self.assertTrue(any('/releases?' in c.args[1] for c in gh.call_args_list))
        self.assertTrue(any('/tags?' in c.args[1] for c in gh.call_args_list))

    def test_preflight_rejects_dirty_tree_before_network(self):
        with mock.patch.object(self.release, 'git_output', return_value=' M changed\n', create=True), \
             mock.patch.object(self.release, 'gh_request', create=True) as gh:
            with self.assertRaisesRegex(ValueError, 'clean'):
                self.release.preflight('main', self.commit, self.meta)
        gh.assert_not_called()


if __name__ == '__main__':
    unittest.main()
