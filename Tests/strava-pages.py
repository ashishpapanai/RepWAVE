# The scripts that drive Strava's pages are written in Apple/Phone/StravaPoster.swift.
# Android uses a copy: `python3 Tests/strava-pages.py --write` updates it, without --write it checks that they match.
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
out = root / 'Android/plugins/share/android/src/main/assets/strava-pages.js'
swift = (root / 'Apple/Phone/StravaPoster.swift').read_text()
found = re.findall(r'static let (\w+) = (helpers \+ )?(?:"""\n(.*?)\n    """|"([^"\n]*)")', swift, re.S)
def text(block, line): return (re.sub(r'^    ', '', block, flags=re.M) if block else line).replace('\\\\', '\\').strip('\n')
parts = {name: (text(b, l), bool(h)) for name, h, b, l in found}
helpers = parts.pop('helpers')[0]
assert len(parts) == 11, sorted(parts)
made = '// Made by Tests/strava-pages.py from Apple/Phone/StravaPoster.swift. Do not edit here.\n' + ''.join(
    f'//# {n}\n{helpers + chr(10) if h else ""}{t}\n' for n, (t, h) in parts.items())
if '--write' in sys.argv: out.write_text(made)
assert out.read_text() == made, 'Android is behind: run python3 Tests/strava-pages.py --write'
print('Strava page scripts: iPhone and Android match')
