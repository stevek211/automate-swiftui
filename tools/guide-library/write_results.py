#!/usr/bin/env python3
"""Write the readable tables from library/: write_results.py  (no paid calls)"""
import json, os, re
import build_guides as b
S=[('engine_oil','Oil'),('tire_rotation','Tire rotation'),('cabin_filter','Cabin filter'),('engine_air_filter','Engine air filter'),('spark_plugs','Spark plugs'),('coolant','Coolant'),('brake_fluid','Brake fluid'),('transmission_fluid','Transmission fluid'),('transfer_case_fluid','Transfer case fluid'),('differential_fluid','Differential fluid'),('drive_belt','Drive belt check'),('brake_inspection','Brake inspection'),('fuel_filter','Fuel filter'),('timing_belt','Timing belt')]
# answers found wrong or doubtful when compared with the guide by hand; marked in the table, not silently changed
BAD=json.load(open('known-problems.json'))
def cell(slug,k,v):
    m=v.get('every_months') or v.get('at_least_every_months'); d=v['due']
    if d=='miles':
        f,e=v['first_miles'],v['every_miles']; t=f'once, at {f:,} mi' if v.get('one_time') else f'{e:,} mi' if f==e or not f else f'{f:,}, then every {e:,} mi'
    elif d=='months': t=(f"{v['first_months']}, then every " if v.get('first_months') else '')+f"{v['every_months']} months"
    elif d=='not_scheduled': t='–'
    else: t='Dashboard'+(f' (max {m} mo)' if m else '')
    q=v.get('only_if_equipped')
    if q: t+=' (only with '+('AWD/4WD' if re.search(r'(?i)^(awd|4wd|(all|four)-wheel drive|transfer case)',q) else q)+')'
    return t+(' *(estimate)*' if v['status']=='estimate' else '')+(' ⚠️' if k in BAD.get(slug,{}) else '')
def table(cars,yr):
    rows=[];none=[]
    for c in cars:
        s=b.slug(c); f=f'library/{s}.json'; l=json.load(open(f)) if os.path.exists(f) else {'status':'x'}
        n=f"{c['year']} " if yr else ''; n+=f"{c['make']} {c['model']} "+(f"{c['trim']} " if c.get('trim') else '')+c['engine']
        if l['status']!='ok': none.append(n); continue
        rows.append(f"| {len(rows)+1} | [{n}](<{l['guide']['url']}>) | "+' | '.join(cell(s,k,l['services'][k]) for k,_ in S)+' |')
    return ['| # | Car | '+' | '.join(t for _,t in S)+' |','|'+'---|'*16]+rows,none
KEY=['"Only with" means the guide limits it to cars that have that part.','Intervals are for normal driving. Each car name links to its official guide.','"–" means the guide sets no normal-driving interval. "Dashboard" means the car tells the driver.','"Drive belt check" is an inspection, or a replacement if that is all the guide schedules.','']
if __name__=='__main__':
    t,n=table(json.load(open('cars-2025.json')),False)
    open('RESULTS-2025.md','w').write('\n'.join(['# Your 50 cars, read as 2025 models','',f'{len(t)-2} of 50 cars have a schedule.']+KEY+t)+'\n'); print('2025',len(t)-2,n)
    t,n=table(json.load(open('cars-older.json')),True); why=json.load(open('no-guide.json'))
    p=[f'- **{s[:4]} {why["_names"][s]}, {dict(S)[k].lower()}:** {x}' for s,d in BAD.items() for k,x in d.items()]
    open('RESULTS-OLDER.md','w').write('\n'.join(['# Your 30 older cars','',f'{len(t)-2} of 30 cars have a schedule. The other {len(n)} are listed below with no numbers.']+KEY[:-1]+(['⚠️ means I compared it with the guide and it is wrong or doubtful.'] if p else [])+['']+t+(['','## Wrong or doubtful answers','']+p if p else [])+['','## No official guide found','']+[f'- **{x}:** {why[x.split(" ",3)[1]]}' for x in n])+'\n'); print('older',len(t)-2,n)
