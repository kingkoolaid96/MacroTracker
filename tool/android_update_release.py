#!/usr/bin/env python3
"""Offline verification and release metadata for MacroTracker Android APKs."""

import argparse
import hashlib
import json
import re
import subprocess
import zipfile
import zlib
from pathlib import Path
from urllib.parse import quote


ASSET_NAME = 'MacroTracker-update-arm64.apk'
SIGNING_CERT = 'c7fda3f7d75f09e2350645e1823dabed814cf8c191f3b89e07215c6d336f0c73'


def run_android_tool(name, command):
    try:
        return subprocess.run(command, check=True, capture_output=True, text=True,
                              timeout=120).stdout
    except (OSError, subprocess.SubprocessError, UnicodeError) as exc:
        raise ValueError(f'{name} failed: {exc}') from exc


def verify(apk, aapt, apksigner):
    if not apk.is_file():
        raise ValueError('APK must be an existing regular file')
    original = apk.stat()
    size = original.st_size
    if not 0 < size <= 500 * 1024 * 1024:
        raise ValueError('APK size must be greater than zero and at most 500 MiB')
    try:
        with zipfile.ZipFile(apk) as archive:
            entries = archive.infolist()
            names = [entry.filename for entry in entries]
            if len(names) != len(set(names)):
                raise ValueError('APK ZIP has duplicate entries')
            flutter = [entry for entry in entries
                       if entry.filename == 'lib/arm64-v8a/libflutter.so']
            if len(flutter) != 1 or flutter[0].file_size == 0:
                raise ValueError('APK is missing the Flutter arm64 library')
            bad_entry = archive.testzip()
            if bad_entry is not None:
                raise ValueError(f'APK ZIP integrity check failed for {bad_entry}')
    except (zipfile.BadZipFile, EOFError, RuntimeError, NotImplementedError, zlib.error) as exc:
        raise ValueError(f'APK ZIP integrity check failed: {exc}') from exc
    badging = run_android_tool('aapt', [aapt, 'dump', 'badging', str(apk)])
    signatures = run_android_tool('apksigner', [apksigner, 'verify', '--verbose',
                                                '--print-certs', str(apk)])
    counts = re.findall(r'^Number of signers: ([0-9]+)\r?$', signatures, re.MULTILINE)
    signers = re.findall(r'^Signer #([0-9]+) certificate SHA-256 digest: ([^\r\n]*)\r?$',
                         signatures, re.MULTILINE)
    if (counts != ['1'] or len(signers) != 1 or signers[0][0] != '1'
            or signers[0][1].lower() != SIGNING_CERT):
        raise ValueError('APK signer does not match the required single signing certificate')
    lines = re.findall(r'^package:.*$', badging, re.MULTILINE)
    if len(lines) != 1:
        raise ValueError('Could not read a unique APK package from aapt output')
    names = re.findall(r"(?:^|\s)name='([^']*)'", lines[0])
    if names != ['org.macrotracker.macro_tracker']:
        raise ValueError('APK package does not match org.macrotracker.macro_tracker')
    versions = re.findall(r"(?:^|\s)versionCode='([^']*)'", lines[0])
    majors = re.findall(r"(?:^|\s)versionCodeMajor='([^']*)'", lines[0])
    if (len(versions) != 1 or not re.fullmatch(r'[0-9]{1,10}', versions[0])
            or majors not in ([], ['0'])):
        raise ValueError('Invalid APK version code')
    code = int(versions[0])
    if not 3 <= code <= 2100000000:
        raise ValueError('APK version code must be between 3 and 2100000000')
    digest = hashlib.sha256()
    with apk.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(chunk)
    current = apk.stat()
    fields = ('st_dev', 'st_ino', 'st_size', 'st_mtime_ns', 'st_ctime_ns')
    if any(getattr(original, field) != getattr(current, field) for field in fields):
        raise ValueError('APK changed during verification; retry with a stable file')
    return {'version_code': code, 'tag': f'android-update-{code}',
            'asset_name': ASSET_NAME, 'size_bytes': size,
            'sha256': digest.hexdigest()}


def git_output(*args):
    try:
        return subprocess.run(['git', *args], check=True, capture_output=True,
                              text=True, timeout=120).stdout
    except (OSError, subprocess.SubprocessError, UnicodeError) as exc:
        raise ValueError('git command failed') from exc


def gh_request(method, path, payload=None, allow_missing=False, upload=None):
    command = ['gh', 'api', '--include', '--method', method, path]
    data = None
    if payload is not None:
        command += ['--input', '-']
        data = json.dumps(payload)
    if upload is not None:
        command += ['--header', 'Content-Type: application/octet-stream', '--input', str(upload)]
    try:
        result = subprocess.run(command, input=data, capture_output=True, text=True, timeout=180)
    except (OSError, subprocess.SubprocessError, UnicodeError) as exc:
        raise ValueError('GitHub request failed; remote state may have changed') from exc
    match = re.match(r'HTTP/\S+\s+(\d{3})[^\n]*\n', result.stdout)
    status = int(match.group(1)) if match else None
    if result.returncode != 0 or status is None or not 200 <= status < 300:
        if allow_missing and method == 'GET' and status == 404:
            return None
        raise ValueError(f'GitHub request failed (HTTP {status or "unknown"}); remote state may have changed')
    parts = result.stdout.split('\n\n', 1)
    if len(parts) != 2:
        raise ValueError('GitHub returned malformed HTTP response')
    try:
        return json.loads(parts[1])
    except ValueError as exc:
        raise ValueError('GitHub returned malformed JSON') from exc


REPOSITORY = 'repos/kingkoolaid96/MacroTracker'


def list_all(resource):
    items = []
    for page in range(1, 10001):
        batch = gh_request('GET', f'{REPOSITORY}/{resource}?per_page=100&page={page}')
        if not isinstance(batch, list) or len(batch) > 100:
            raise ValueError(f'malformed GitHub {resource} listing')
        items.extend(batch)
        if len(batch) < 100:
            return items
    raise ValueError(f'GitHub {resource} listing did not terminate')


def preflight(branch, source_commit, metadata):
    if git_output('status', '--porcelain=v1', '--untracked-files=all'):
        raise ValueError('working tree must be clean')
    if not re.fullmatch(r'[0-9a-f]{40}', source_commit):
        raise ValueError('source commit must be a full lowercase commit SHA')
    if git_output('rev-parse', '--verify', 'HEAD').strip() != source_commit:
        raise ValueError('HEAD differs from declared source commit')
    if git_output('remote', 'get-url', 'origin').strip() not in (
        'https://github.com/kingkoolaid96/MacroTracker.git',
        'https://github.com/kingkoolaid96/MacroTracker',
        'git@github.com:kingkoolaid96/MacroTracker.git',
        'git@github.com:kingkoolaid96/MacroTracker',
        'ssh://git@github.com/kingkoolaid96/MacroTracker.git',
        'ssh://git@github.com/kingkoolaid96/MacroTracker',
    ):
        raise ValueError('origin is not the required GitHub repository')
    if not branch or branch.startswith('-'):
        raise ValueError('invalid branch')
    repository = gh_request('GET', REPOSITORY)
    if (not isinstance(repository, dict)
            or repository.get('full_name') != 'kingkoolaid96/MacroTracker'
            or repository.get('permissions', {}).get('push') is not True):
        raise ValueError('GitHub repository identity or write access cannot be verified')
    remote = gh_request('GET', f'{REPOSITORY}/branches/{quote(branch, safe="")}')
    if not isinstance(remote, dict) or remote.get('commit', {}).get('sha') != source_commit:
        raise ValueError('remote branch does not match declared source commit')
    tag = metadata['tag']
    if gh_request('GET', f'{REPOSITORY}/git/ref/tags/{tag}', allow_missing=True) is not None:
        raise ValueError('tag already exists')
    if gh_request('GET', f'{REPOSITORY}/releases/tags/{tag}', allow_missing=True) is not None:
        raise ValueError('release already exists')
    for resource, key in (('tags', 'name'), ('releases', 'tag_name')):
        for item in list_all(resource):
            if not isinstance(item, dict) or not isinstance(item.get(key), str):
                raise ValueError(f'malformed GitHub {resource} entry')
            name = item[key]
            if name.startswith('android-update-'):
                suffix = name[len('android-update-'):]
                if not re.fullmatch(r'[0-9]{1,10}', suffix):
                    raise ValueError('malformed Android channel tag')
                if int(suffix) >= metadata['version_code']:
                    raise ValueError('version code is not above existing channel tags/releases')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify', required=True, type=Path, metavar='APK')
    parser.add_argument('--aapt', required=True)
    parser.add_argument('--apksigner', required=True)
    parser.add_argument('--publish', action='store_true')
    parser.add_argument('--branch')
    parser.add_argument('--source-commit')
    args = parser.parse_args()
    if args.publish and not args.branch:
        parser.error('--publish requires --branch')
    if args.publish and not args.source_commit:
        parser.error('--publish requires --source-commit')
    if args.publish:
        parser.error('Publishing is not implemented; no release was created')
    try:
        result = verify(args.verify, args.aapt, args.apksigner)
    except (ValueError, OSError) as exc:
        parser.exit(1, f'Verification failed: {exc}\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
