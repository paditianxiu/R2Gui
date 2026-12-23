#!/usr/bin/env python3
"""Compile and embed the processor specifications as read-only ELF data."""

from pathlib import Path
import json
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


def main():
    compiler, source, assembly, header, blob, *processors = sys.argv[1:]
    assembly = Path(assembly)
    header = Path(header)
    blob = Path(blob).resolve()
    records = {}
    with tempfile.TemporaryDirectory(dir=assembly.parent) as temporary:
        tree = Path(temporary)
        for processor in ['DATA', *processors]:
            shutil.copytree(Path(source) / processor, tree / processor)
        with blob.open('wb') as data:
            for processor in processors:
                languages = tree / processor / 'data' / 'languages'
                subprocess.run([compiler, '-a', str(languages)], check=True)
                names = set()
                for definition in languages.glob('*.ldefs'):
                    names.add(definition.name)
                    for language in ET.parse(definition).iter('language'):
                        names.update([language.attrib['slafile'], language.attrib['processorspec']])
                        names.update(item.attrib['spec'] for item in language.findall('compiler'))
                for name in sorted(names):
                    if Path(name).name != name:
                        raise ValueError(f'Unexpected SLEIGH filename: {name}')
                    content = (languages / name).read_bytes()
                    if name in records:
                        raise ValueError(f'Duplicate SLEIGH filename: {name}')
                    records[name] = (data.tell(), len(content))
                    data.write(content)
    # The assembler includes the binary directly instead of compiling megabytes
    # of byte literals. The C table describes the byte ranges in that blob.
    assembly.write_text(
        '.section .rodata\n.global r2gui_sleigh_blob\n.hidden r2gui_sleigh_blob\n'
        f'r2gui_sleigh_blob:\n.incbin {json.dumps(str(blob))}\n'
        '.section .note.GNU-stack,""\n', encoding='utf-8')
    header.write_text(
        'extern const unsigned char r2gui_sleigh_blob[];\n'
        'static const struct { const char *name; size_t offset, size; } '
        'r2gui_sleigh_files[] = {\n'
        + ''.join(f'    {{{json.dumps(name)}, {offset}, {size}}},\n'
                  for name, (offset, size) in records.items())
        + '};\n', encoding='utf-8')


if __name__ == '__main__':
    main()
