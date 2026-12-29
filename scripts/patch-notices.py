import re, sys
src = open(sys.argv[1]).read()
pat = re.compile(r'  echo "\$1 = \{ version.*?Cargo\.toml"\)\n', re.S)
new = '''  mkdir -p "$work/crates"
  curl -fsSL --retry 5 -A rattle-bootstrap "https://static.crates.io/crates/$1/$1-$2.crate" | tar -xz -C "$work/crates"
  manifest=$work/crates/$1-$2/Cargo.toml
  [ -f "$manifest" ] || fail "no manifest for $1 $2"
'''
out, n = pat.subn(lambda m: new, src)
assert n == 1, "notices.sh did not match"
open(sys.argv[2], "w").write(out)
