#!/usr/bin/env python3
"""Package the native Defogger executable with reproducible ZIP metadata."""

from hashlib import sha256
from pathlib import Path
import struct
import sys
from zipfile import ZipFile, ZipInfo


def package(executable: Path, archive: Path) -> None:
    image = executable.read_bytes()
    offset, = struct.unpack_from('<I', image, 60)
    if (image[:2] != b'MZ' or image[offset:offset + 6] != b'PE\0\0\x64\x86'
            or image[offset + 24:offset + 26] != b'\x0b\x02'):
        raise ValueError('Expected an x86-64 PE32+ executable')
    name = 'defogger-windows.exe'
    checksum = f'{sha256(image).hexdigest()}  {name}\r\n'.encode('ascii')
    with ZipFile(archive, 'w') as out:
        for path, data in [(name, image), ('SHA256SUMS', checksum)]:
            entry = ZipInfo(path)  # fixed timestamp, independent of build time
            entry.create_system = 0
            entry.external_attr = 0x20
            out.writestr(entry, data)
    with ZipFile(archive) as check:
        if check.read(name) != image or check.read('SHA256SUMS') != checksum:
            raise ValueError('Windows archive verification failed')


if __name__ == '__main__':
    package(Path(sys.argv[1]), Path(sys.argv[2]))
