#!/usr/bin/env python3
"""Apply decided US-base prices to Play.
weekly $2.99, monthly $4.99, yearly $24.99, lifetime $39.99.
Other Play regions scaled by USD ratio. Apple pricing is applied by
tools/ios/asc_iap_align.py (USA price point + equalizations).
Modes: inspect | apply. Never submits for review."""
import json,os,sys,subprocess
mode=sys.argv[1] if len(sys.argv)>1 else 'inspect'
targets={'pro_weekly':{'USD':2.99},'pro_monthly':{'USD':4.99},'pro_yearly':{'USD':24.99},'pro_lifetime':{'USD':39.99}}
# Reuse proven .github/play_pricing.py (ported from sibling app).
sa=os.environ.get('PLAY_SA_JSON','')
if sa and not os.path.exists('play-sa.json'):
    open('play-sa.json','w').write(sa)
pkg=os.environ.get('PACKAGE_NAME','com.roidnet.photo.pdf.scan')
r=subprocess.run([sys.executable,'.github/play_pricing.py',pkg,mode,json.dumps(targets)])
sys.exit(r.returncode)
