#!/usr/bin/env python3
# holemap.py -- host side: reads `virtprobe.ahk <kind> logical x,w0-w1,y,h0-h1 corner=1` output on stdin and
# prints a map of logical width (columns, last two digits) by height (rows): R = desktop shows in the 4
# pixels inside the right frame edge, B = inside the bottom edge, . = neither (docs/design.md section 8).
# grid of hole (H) / no hole (.) per logical w (columns) and h (rows), right side and bottom side
def isbd(c):
    v=int(c,16); r,g,b=v>>16,(v>>8)&255,v&255
    return g<=20 and abs(r-b)<=12 and r>=40
rows={}
for l in sys.stdin:
    try: d=json.loads(l)
    except: continue
    m=re.match(r'log x(\d+) w(\d+) y(\d+) h(\d+)',d['tag'])
    if not m: continue
    w,h=int(m[2]),int(m[4])
    px=d['rightPx']
    R=px.split(' R ')[1].split(' B ')[0].split(' | ')[0].split()
    B=px.split(' B ')[1].split(' | ')[0].split()
    hr = any(isbd(c) for c in R); hb = any(isbd(c) for c in B)
    rows.setdefault(h,{})[w]=('R' if hr else '')+('B' if hb else '') or '.'
ws=sorted({w for r in rows.values() for w in r})
print('h\\w '+' '.join(f'{w%100:>2}' for w in ws))
for h in sorted(rows):
    print(f'{h:>4} '+' '.join(f'{rows[h].get(w,"?"):>2}' for w in ws))
