"""Read VVAPROF4 counters while replay is blocked at each phase boundary."""
import argparse
from pathlib import Path
import struct
import subprocess


def snapshot(path):
    with path.open('rb') as stream:
        header = stream.read(160)
        magic, count, period, serial = struct.unpack_from('<8sQQQ', header)
        if magic != b'VVAPROF4' or period != 1_000_000:
            raise ValueError('expected a 1 ms VVAPROF4 profile')
        rows = list(struct.iter_unpack('<8Q', stream.read(64 * count)))
        offset = stream.tell()
        names = stream.read(struct.unpack_from('<Q', header, 32)[0] - offset)
        counters = []
        for _, _, own, inclusive, _, start, size, _ in rows:
            at = start - offset
            counters.append((names[at:at+size].decode(), own, inclusive))
        return serial, counters


def report(before, after, output):
    total = after[0] - before[0]
    deltas = []
    for i, (name, own, incl) in enumerate(after[1]):
        old_name, old_own, old_incl = before[1][i]
        if name != old_name or not 0 <= own-old_own <= incl-old_incl <= total:
            raise ValueError('inconsistent counters')
        if incl > old_incl:
            deltas.append((incl-old_incl, own-old_own, i, name))
    print(output, 'samples', total)
    with output.open('x') as table:
        print('inclusive', 'self', 'symbol', 'name', sep='\t', file=table)
        for row in sorted(deltas, reverse=True):
            print(*row, sep='\t', file=table)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('compiler', type=Path)
    parser.add_argument('host', type=Path)
    parser.add_argument('input', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--through', type=int)
    args = parser.parse_args()
    args.output.mkdir()
    marks = {}
    cmd = [args.host, args.input]
    if args.through is not None:
        cmd.append(str(args.through))
    with subprocess.Popen(cmd, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as child:
        samples = Path(f'{args.host}.samples.{child.pid:020d}')
        try:
            for phase in ('original', 'inline', 'candidate', 'end'):
                if child.stdout.readline().strip() != phase:
                    raise RuntimeError(f'missing marker {phase}')
                marks[phase] = snapshot(samples)
                child.stdin.write('.')
                child.stdin.flush()
            output, _ = child.communicate()
        except BaseException:
            child.kill()
            raise
        if child.returncode:
            raise RuntimeError(f'replay exited {child.returncode}')
    print(output, end='')
    with (args.output / 'whole.txt').open('x') as out:
        subprocess.run([args.compiler, 'profile', samples], check=True, stdout=out)
    report(marks['original'], marks['inline'], args.output / 'original.tsv')
    report(marks['candidate'], marks['end'], args.output / 'candidate.tsv')


if __name__ == '__main__':
    main()
