import json,subprocess,re,sys
d=json.loads(subprocess.check_output('xcrun simctl list devices available -j',shell=True))['devices']
pat=re.compile(sys.argv[1] if len(sys.argv)>1 else r'^iPhone (17|16) Pro$')
best=None
for rt in sorted(d):
    if 'iOS' not in rt: continue
    for x in d[rt]:
        if pat.search(x['name']): best=(x['udid'],x['name'],rt)
print(best,file=sys.stderr); print(best[0])
