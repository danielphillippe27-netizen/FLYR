import json, subprocess, urllib.request
from pathlib import Path
root=Path(__file__).resolve().parents[3]
env={}
for line in (root/'Wolfgrid-WEB/.env.local').read_text().splitlines():
    if '=' in line and not line.startswith('#'):
        key,value=line.split('=',1);env[key]=value.strip().strip('\"').strip("'")
ref=env['NEXT_PUBLIC_SUPABASE_URL'].split('//')[1].split('.')[0]
token=subprocess.check_output(['security','find-generic-password','-s','Supabase CLI','-a','supabase','-w'],text=True).strip()
def query(sql, readonly=True):
    req=urllib.request.Request(f'https://api.supabase.com/v1/projects/{ref}/database/query',data=json.dumps({'query':sql,'read_only':readonly}).encode(),headers={'Authorization':'Bearer '+token,'Content-Type':'application/json'})
    return json.load(urllib.request.urlopen(req))
farm='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b'
import sys
if '--apply' in sys.argv:
    if not Path(__file__).with_name('before.json').exists(): raise RuntimeError('Backup required')
    print(query(Path(__file__).with_name('repair.sql').read_text(), readonly=False))
    sys.exit(0)
snapshot=query(f"""select jsonb_build_object(
'farm', (select to_jsonb(f) from farms f where id='{farm}'),
'cycles', (select jsonb_agg(c) from farm_cycles c where farm_id='{farm}'),
'touches', (select jsonb_agg(t) from farm_touches t where farm_id='{farm}'),
'outcomes', (select jsonb_agg(a) from farm_touch_addresses a where farm_id='{farm}')
) as snapshot;""")
backup=Path(__file__).with_name('before.json')
if backup.exists(): raise RuntimeError('Backup exists; inspect before rerunning')
backup.write_text(json.dumps(snapshot,indent=2));backup.chmod(0o600)
s=snapshot[0]['snapshot']
print(json.dumps({'active_cycle':s['farm']['active_cycle_number'],'touch_cycles':sorted(set(t['cycle_number'] for t in s['touches'])),'outcomes':len(s['outcomes'])}))
