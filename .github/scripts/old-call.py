import re
p = 'PigKit/Sources/PlayerUI/PlayerShared.swift'
s = open(p).read()
new, n = re.subn(r'before: nil, after: nil,\s+gameId: recordedGame\([^\n]*\n', 'before: 0, after: 0)\n', s)
assert n == 1
open(p, 'w').write(new)
