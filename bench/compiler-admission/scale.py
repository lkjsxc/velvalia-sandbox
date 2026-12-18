"""Scale independent dimensions of the two-function sealed fallback."""
import argparse
import json
from pathlib import Path
import subprocess


def fixture(types, callers, policy):
    base = Path(__file__).with_name('sealed.vvair').read_text()
    if types < 8 or callers < 1:
        raise ValueError('need at least 8 types and 1 caller')
    extra = ''.join(f'type "Extra{i}" int 64 signed\n' for i in range(8, types))
    base = base.replace('fn "member"', extra + 'fn "member"')
    if policy == 'open':
        base = base.replace('struct sealed copy', 'struct copy').replace('seal-members 7 0\n', '')
    elif policy == 'member':
        base = base.replace('seal-members 7 0\n', 'seal-members 7 0 1\n')
    # Only probe calls member. The remaining changed functions touch no seals.
    base += '''fn "constant" 0 3
local "result" 3 let
@30:1 int 0 42
@31:1 return 0
endfn
'''
    return base + ''.join(f'''fn "caller{i}" 0 3
local "result" 3 let
@40:1 call 0 2
@41:1 return 0
endfn
''' for i in range(1, callers))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('compiler', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('types', type=int)
    parser.add_argument('callers', type=int)
    args = parser.parse_args()
    args.output.mkdir()
    print("policy limit check_body_ms inline_rejected")
    for policy in ('fallback', 'member', 'open'):
        source = args.output / (policy + '.vvair')
        source.write_text(fixture(args.types, args.callers, policy))
        command = [args.compiler, 'build', source, '--entry', 'probe', '--no-store', '--stats']
        for limit in (0, 64):
            image = args.output / f'{policy}-{limit}'
            run = subprocess.run(command + ['--inline-limit', str(limit), '-o', image],
                                 capture_output=True, text=True, check=True)
            stats, = [json.loads(s.removeprefix('VELVALIA_STATS ')) for s in run.stderr.splitlines()
                      if s.startswith('VELVALIA_STATS ')]
            rejected = int(limit > 0 and policy == 'fallback')
            expected = dict(check_attempts=1 + int(limit > 0), inline_rejected=rejected,
                            inline_accepted=int(limit > 0) - rejected,
                            inline_functions=args.callers if limit else 0,
                            inline_calls=args.callers if limit else 0)
            if any(stats[k] != v for k, v in expected.items()):
                raise RuntimeError((source, limit, stats))
            if rejected and image.read_bytes() != (args.output / 'fallback-0').read_bytes():
                raise RuntimeError('fallback changed the native image')
            print(policy, limit, stats['check_body_ms'], stats['inline_rejected'])
        for engine in ('native', 'interpreter'):
            result = subprocess.check_output([args.compiler, 'run', source, '--entry', 'probe',
                                              '--engine', engine, '--inline-limit', '64', '--no-store'])
            if result != b'42\n':
                raise RuntimeError((policy, engine, result))


if __name__ == '__main__':
    main()
