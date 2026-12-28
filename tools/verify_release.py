#!/usr/bin/env python3
"""Build two independent git archives and verify release bytes, contents and smoke provenance."""

import argparse
import hashlib
import io
import json
import os
import platform
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parent.parent
LABELS = ('linux-x86_64', 'linux-aarch64', 'darwin-arm64', 'ruby-x86_64', 'ruby-aarch64')
ZIP = 'windows-x86_64'


def command(args, cwd=ROOT, env=None):
    return subprocess.check_output(args, cwd=cwd, env=env, text=True).strip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_digest(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def run(args, cwd, env):
    print('+ ' + ' '.join(map(str, args)), flush=True)
    subprocess.run(args, cwd=cwd, env=env, check=True)


def git(*args):
    return command(['git', *args])


def archive_source(revision, destination):
    data = subprocess.check_output(['git', 'archive', '--format=tar', revision], cwd=ROOT)
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        archive.extractall(destination, filter='data')
    return digest(data)


def archive_names(version):
    return [f'sapphire-{version}-{label}.tar.gz' for label in LABELS] + [f'sapphire-{version}-{ZIP}.zip']


def checksums(directory, names):
    expected = {name: file_digest(directory / name) for name in names}
    lines = (directory / 'SHA256SUMS').read_text().splitlines()
    actual = {}
    for line in lines:
        value, name = line.split('  ', 1)
        if name in actual or len(value) != 64 or any(c not in '0123456789abcdef' for c in value):
            raise ValueError(f'invalid or duplicate checksum: {line}')
        actual[name] = value
    if actual != expected:
        raise ValueError(f'{directory}/SHA256SUMS does not match the six archives')
    return expected


def member_path(name):
    path = PurePosixPath(name)
    if path.is_absolute() or '..' in path.parts or not path.parts:
        raise ValueError(f'unsafe archive member: {name}')
    return path.as_posix()


def contents(path, destination):
    result = {}
    if path.suffix == '.zip':
        with zipfile.ZipFile(path) as archive:
            for info in archive.infolist():
                name = member_path(info.filename)
                if name in result or info.is_dir() or (info.external_attr >> 16) & 0o170000 == stat.S_IFLNK:
                    raise ValueError(f'invalid or duplicate ZIP member: {name}')
                result[name] = {'sha256': digest(archive.read(info)), 'mode': 0o644, 'type': 'file'}
    else:
        with tarfile.open(path) as archive:
            for info in archive:
                name = member_path(info.name)
                if name in result:
                    raise ValueError(f'duplicate tar member: {name}')
                if info.uid != 0 or info.gid != 0 or info.uname or info.gname:
                    raise ValueError(f'noncanonical archive owner: {name}')
                if info.isfile():
                    data = archive.extractfile(info).read()
                    result[name] = {'sha256': digest(data), 'mode': info.mode, 'type': 'file'}
                elif info.isdir():
                    result[name] = {'mode': info.mode, 'type': 'dir'}
                elif info.issym():
                    target = PurePosixPath(info.linkname)
                    if target.is_absolute() or '..' in target.parts:
                        raise ValueError(f'unsafe archive link: {name} -> {info.linkname}')
                    result[name] = {'link': info.linkname, 'mode': info.mode, 'type': 'symlink'}
                else:
                    raise ValueError(f'unexpected tar member: {name}')
            archive.extractall(destination, filter='data')
    if path.suffix == '.zip':
        with zipfile.ZipFile(path) as archive:
            archive.extractall(destination)
    return dict(sorted(result.items()))


def contents_digest(entries):
    return digest(json.dumps(entries, sort_keys=True, separators=(',', ':')).encode())


def smoke(directory, version, versions):
    results = {}
    host = platform.system(), platform.machine().lower()
    runners = {
        'linux-x86_64': [] if host in (('Linux', 'x86_64'), ('Linux', 'amd64')) else None,
        'linux-aarch64': [] if host in (('Linux', 'aarch64'), ('Linux', 'arm64')) else
                         [shutil.which('qemu-aarch64')] if shutil.which('qemu-aarch64') else None,
    }
    for label in LABELS:
        root = directory / f'sapphire-{version}-{label}'
        if label.startswith('ruby-'):
            for name in ('sapphire', 'hydro'):
                path = root / 'bin' / f'{name}.exe'
                data = path.read_bytes()
                if data[:4] != b'EXE1':
                    raise ValueError(f'{path} is not an EXE1 image')
            results[label] = {'status': 'inspected', 'checks': ['EXE1 magic: sapphire, hydro']}
            continue
        if label == 'darwin-arm64':
            for name in ('sapphire', 'hydro', 'defogger'):
                data = (root / 'bin' / name).read_bytes()
                magic, cpu, _, _, ncmds, _ = struct.unpack_from('<IIIIII', data)
                if magic != 0xfeedfacf or cpu != 0x0100000c:
                    raise ValueError(f'{name}: invalid Mach-O arm64 header')
                offset, commands = 32, set()
                for _ in range(ncmds):
                    cmd, size = struct.unpack_from('<II', data, offset)
                    commands.add(cmd)
                    offset += size
                if not {0x1d, 0x80000022} <= commands and not {0x1d, 0x80000034} <= commands:
                    raise ValueError(f'{name}: missing Mach-O signature or dyld fixups')
            results[label] = {'status': 'inspected', 'checks': ['Mach-O arm64, LC_CODE_SIGNATURE, dyld fixups']}
            continue
        if label == 'linux-aarch64' and runners[label] is None:
            for name in ('sapphire', 'hydro', 'defogger'):
                data = (root / 'bin' / name).read_bytes()[:20]
                if data[:5] != b'\x7fELF\x02' or struct.unpack_from('<H', data, 18)[0] != 183:
                    raise ValueError(f'{name}: invalid ELF64 AArch64 header')
            results[label] = {'status': 'skipped', 'reason': 'qemu-aarch64 unavailable', 'checks': ['ELF64 AArch64 headers']}
            continue
        runner = runners[label]
        if runner is None:
            results[label] = {'status': 'skipped', 'reason': f'not native on {host[0]} {host[1]}'}
            continue
        checks = []
        for name in ('sapphire', 'hydro', 'defogger'):
            executable = root / 'bin' / name
            output = command([*runner, str(executable), '--version' if name == 'defogger' else 'version'], cwd=directory)
            if not output.startswith(name + ' ' + versions[name] + ' '):
                raise ValueError(f'{name}: unexpected packaged version: {output!r}')
            checks.append(f'{name} version {versions[name]}')
        output = command([*runner, str(root / 'bin' / 'defogger'), 'hardware', 'hw', 'list'], cwd=directory)
        if 'nvme' not in output.splitlines():
            raise ValueError('packaged defogger hardware smoke failed')
        checks.append('defogger hardware hw list: nvme')
        asm = directory / f'{label}.asm'
        asm.write_text('import "std/abi/exe.asm" as wire\nexport answer, function\nregion text, alloc, exec\nanswer:\nret\nend\n')
        obj = directory / f'{label}.o'
        abi = 'sysv_x64' if label == 'linux-x86_64' else 'aapcs64'
        command([*runner, str(root / 'bin' / 'sapphire'), 'build', '--target', abi, '--emit', 'obj', str(asm), '-o', str(obj)], cwd=directory)
        if obj.read_bytes()[:4] != b'\x7fELF':
            raise ValueError('packaged sapphire failed to build ELF64 from std import')
        checks.append('sapphire build --emit obj (packaged std import)')
        hydro = directory / f'{label}.hydro'
        hydro.write_text('function answer(): i64\nreturn 42\nend\n')
        emitted = directory / f'{label}-hydro.asm'
        command([*runner, str(root / 'bin' / 'hydro'), 'compile', str(hydro), '-o', str(emitted)], cwd=directory)
        if not emitted.stat().st_size:
            raise ValueError('packaged hydro did not emit assembly')
        checks.append('hydro compile')
        if label == 'linux-x86_64':
            output = command([str(root / 'bin' / 'defogger'), '-e', 'help'], cwd=directory)
            if 'break ' not in output:
                raise ValueError('packaged defogger live help failed')
            checks.append('defogger -e help')
        results[label] = {'status': 'passed', 'runner': runner, 'checks': checks}
    with zipfile.ZipFile(directory / f'sapphire-{version}-{ZIP}.zip') as archive:
        image = archive.read('defogger.exe')
        if image[:2] != b'MZ' or image[struct.unpack_from('<I', image, 60)[0]:][:6] != b'PE\0\0\x64\x86':
            raise ValueError('invalid packaged Windows PE32+')
        checksum = archive.read('SHA256SUMS').decode().splitlines()
        if checksum != [f'{digest(image)}  defogger.exe']:
            raise ValueError('invalid packaged Windows checksum')
    results[ZIP] = {'status': 'inspected', 'checks': ['PE32+ x86-64', 'embedded SHA256SUMS']}
    return results


def version_info(tree):
    values = tomllib.loads((tree / 'version.toml').read_text())['toolchain']
    return {'sapphire': values['sapphire'], 'hydro': values['hydro'], 'stdlib': values['stdlib'], 'defogger': values['sapphire']}


def verify_outputs(left, right, work, version, versions):
    names = archive_names(version)
    hashes = checksums(left, names)
    if hashes != checksums(right, names):
        different = [name for name in names if file_digest(left / name) != file_digest(right / name)]
        raise ValueError('archive hashes differ: ' + ', '.join(different))
    entries = {}
    for index, name in enumerate(names):
        one, two = work / f'unpack-{index}-a', work / f'unpack-{index}-b'
        one.mkdir(); two.mkdir()
        a = contents(left / name, one)
        b = contents(right / name, two)
        if a != b:
            raise ValueError(f'unpacked contents differ: {name}')
        if name.endswith('.tar.gz'):
            base = name.removesuffix('.tar.gz')
            for required in ('README.md', 'RELEASE_NOTES.md', 'version.toml'):
                if f'{base}/{required}' not in a:
                    raise ValueError(f'{name}: missing {required}')
            if 'ruby' not in name:
                for required in ('std/manifest.toml', 'skills/sapphire/SKILL.md', 'docs/sapphire-2.0-migration.md'):
                    if f'{base}/{required}' not in a:
                        raise ValueError(f'{name}: missing {required}')
        entries[name] = {'sha256': hashes[name], 'contents_sha256': contents_digest(a), 'contents': a}
    # The archives are extracted separately from both source trees. The ZIP is also
    # copied into the smoke directory for its embedded checksum verification.
    smoke_dir = work / 'smoke'
    smoke_dir.mkdir()
    for name in names:
        if name.endswith('.zip'):
            shutil.copy2(left / name, smoke_dir / name)
        else:
            with tarfile.open(left / name) as archive:
                archive.extractall(smoke_dir, filter='data')
    results = smoke(smoke_dir, version, versions)
    if any(value['status'] == 'skipped' for value in results.values()):
        print('NOTE: skipped execution is recorded in provenance; it is not a pass', flush=True)
    return entries, results


def tool_versions():
    result = {'python': platform.python_version(), 'platform': platform.platform(), 'machine': platform.machine()}
    for name, args in {'git': ['--version'], 'make': ['--version'], 'qemu-aarch64': ['--version'], 'gzip': ['--version']}.items():
        if shutil.which(name):
            try:
                result[name] = command([name, *args]).splitlines()[0]
            except subprocess.CalledProcessError:
                result[name] = 'present; version unavailable'
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', default='HEAD', help='Git revision to archive (default: HEAD)')
    parser.add_argument('--version', help='Release tag (default: v<manifest Sapphire version>)')
    parser.add_argument('--out', default='build/release-verification', help='Output under the checkout; never /tmp')
    parser.add_argument('--keep', action='store_true', help='Keep both clean source trees and logs')
    parser.add_argument('--require-execution', action='store_true', help='Fail if either Linux host cannot execute')
    parser.add_argument('--studio', action='store_true', help='Bundle Studio from an explicit pinned offline checkout')
    parser.add_argument('--milotic-dir', help='Pinned local Milotic checkout (required with --studio)')
    args = parser.parse_args()
    if args.studio and not args.milotic_dir:
        parser.error('--studio requires --milotic-dir; no network is used')
    if args.milotic_dir and not args.studio:
        parser.error('--milotic-dir requires --studio')
    revision = git('rev-parse', '--verify', args.revision + '^{commit}')
    epoch = git('show', '-s', '--format=%ct', revision)
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if out == ROOT or ROOT in out.parents:
        pass
    else:
        parser.error('--out must stay under the checkout')
    if args.milotic_dir:
        milotic = Path(args.milotic_dir).resolve()
        if command(['git', '-C', str(milotic), 'rev-parse', 'HEAD']) != '754819ea2f4dbec33846118d0a76f04c181f0d25':
            parser.error('Milotic checkout does not match the pinned Studio revision')
        if command(['git', '-C', str(milotic), 'status', '--porcelain']):
            parser.error('Milotic checkout is dirty')
    work = Path(tempfile.mkdtemp(prefix='work-', dir=out))
    success = False
    try:
        trees = [work / 'tree-a', work / 'tree-b']
        for tree in trees:
            tree.mkdir()
        source_hashes = [archive_source(revision, tree) for tree in trees]
        if source_hashes[0] != source_hashes[1]:
            raise ValueError('independent source archive hashes differ')
        versions = version_info(trees[0])
        version = args.version or 'v' + versions['sapphire']
        if version != 'v' + versions['sapphire'] and not (version.startswith('ci-') and version[3:]):
            raise ValueError(f'{version} disagrees with revision manifest (v{versions["sapphire"]})')
        env = dict(os.environ, SOURCE_DATE_EPOCH=epoch, DEFOGGER_COMMIT=revision,
                   GIT_CEILING_DIRECTORIES=str(work), SAPPHIRE_RELEASE_STAGE=str(work), TZ='UTC', LC_ALL='C')
        env.pop('MILOTIC_DIR', None)
        if args.studio:
            env['MILOTIC_DIR'] = str(milotic)
        for name in ('SAPPHIRE_CACHE_DIR', 'HYDRO_CACHE_DIR', 'MAKEFLAGS', 'MAKEOVERRIDES', 'STUDIO', 'HOST_ABI'):
            env.pop(name, None)
        results = []
        for index, tree in enumerate(trees):
            output = work / f'dist-{index}'
            output.mkdir()
            home = work / f'home-{index}'
            home.mkdir()
            command = ['make', 'release', f'VERSION={version}', f'OUT_DIR={output}',
                       f'MILOTIC_DIR={milotic if args.studio else ""}']
            if args.studio:
                command.append('STUDIO=1')
            with (work / f'build-{index}.log').open('w') as log:
                print('+', *command, flush=True)
                subprocess.run(command, cwd=tree, env=dict(env, HOME=str(home), XDG_CACHE_HOME=str(home / '.cache')),
                               stdout=log, stderr=subprocess.STDOUT, check=True)
            results.append(output)
        entries, smokes = verify_outputs(*results, work, version, versions)
        if args.require_execution and any(smokes[label]['status'] != 'passed' for label in ('linux-x86_64', 'linux-aarch64')):
            raise ValueError('Linux x86-64 and AArch64 execution are required')
        provenance = {'schema': 1, 'status': 'passed', 'revision': revision, 'version': version, 'versions': versions,
                      'source_archive_sha256': source_hashes, 'source_date_epoch': int(epoch),
                      'tools': tool_versions(), 'studio': str(milotic) if args.studio else None,
                      'studio_revision': command(['git', '-C', str(milotic), 'rev-parse', 'HEAD']) if args.studio else None,
                      'archives': entries, 'smoke': smokes}
        for name in archive_names(version):
            shutil.copy2(results[0] / name, out / name)
        shutil.copy2(results[0] / 'SHA256SUMS', out / 'SHA256SUMS')
        (out / 'PROVENANCE.json').write_text(json.dumps(provenance, indent=2, sort_keys=True) + '\n')
        (out / 'CONTENTS-SHA256SUMS').write_text(''.join(f'{entry["contents_sha256"]}  {name}\n' for name, entry in entries.items()))
        print(f'PASS: two independent clean archives, six archive hashes, unpacked contents and packaged smoke; {out}/PROVENANCE.json', flush=True)
        success = True
        return 0
    except (ValueError, subprocess.CalledProcessError) as error:
        print(f'FAIL: {error}\nBuild logs and clean trees: {work}', file=sys.stderr)
        return 1
    finally:
        if not args.keep and success:
            shutil.rmtree(work)


if __name__ == '__main__':
    raise SystemExit(main())
