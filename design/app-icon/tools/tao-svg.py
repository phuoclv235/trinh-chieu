import math, os, sys
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
# macOS icon grid: body 824x824 at (100,100) in 1024 canvas; superellipse n=5
def squircle(x0=100, y0=100, s=824, n=5.0, steps=720):
    cx, cy, a = x0+s/2, y0+s/2, s/2
    pts=[]
    for i in range(steps):
        t=2*math.pi*i/steps; c,sn=math.cos(t),math.sin(t)
        x=cx+a*math.copysign(abs(c)**(2/n),c); y=cy+a*math.copysign(abs(sn)**(2/n),sn)
        pts.append(f"{x:.2f},{y:.2f}")
    return "M"+" L".join(pts)+" Z"
SQ = squircle()
HEAD = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
<defs>
 <clipPath id="body"><path d="{SQ}"/></clipPath>
 <filter id="drop" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur in="SourceAlpha" stdDeviation="14"/><feOffset dy="12"/><feComponentTransfer><feFuncA type="linear" slope="0.38"/></feComponentTransfer><feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>
 <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1c1f27"/><stop offset="1" stop-color="#0b0c10"/></linearGradient>
 <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff" stop-opacity="0.16"/><stop offset="0.5" stop-color="#ffffff" stop-opacity="0.03"/><stop offset="1" stop-color="#ffffff" stop-opacity="0.07"/></linearGradient>
'''
def wrap(defs, body):
    return HEAD+defs+f'''</defs>
<g filter="url(#drop)"><path d="{SQ}" fill="url(#bg)"/></g>
<g clip-path="url(#body)">{body}</g>
<path d="{SQ}" fill="none" stroke="url(#rim)" stroke-width="3"/>
</svg>'''

# ---------- A. Khung sáng có thập tự (cửa sổ ánh sáng) ----------
# 16:9-ish screen 600x360 centered at y ~ 470; panes separated by dark cross gap
X0,Y0,W,H=212,300,600,380; g=26; vx=512; hy=Y0+int(H*0.36)
panes=[(X0,Y0,vx-g/2-X0,hy-g/2-Y0),(vx+g/2,Y0,X0+W-(vx+g/2),hy-g/2-Y0),
       (X0,hy+g/2,vx-g/2-X0,Y0+H-(hy+g/2)),(vx+g/2,hy+g/2,X0+W-(vx+g/2),Y0+H-(hy+g/2))]
defsA='''<radialGradient id="glowA" cx="512" cy="430" r="470" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#ffd3a8"/><stop offset="0.38" stop-color="#f0814a"/><stop offset="1" stop-color="#7a2e10"/></radialGradient>
<radialGradient id="haloA" cx="512" cy="490" r="420" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#f0814a" stop-opacity="0.30"/><stop offset="1" stop-color="#f0814a" stop-opacity="0"/></radialGradient>
<linearGradient id="floorA" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f0814a" stop-opacity="0.28"/><stop offset="1" stop-color="#f0814a" stop-opacity="0"/></linearGradient>
<filter id="blurA"><feGaussianBlur stdDeviation="22"/></filter>'''
r=10
bodyA='<rect x="0" y="0" width="1024" height="1024" fill="url(#haloA)"/>'
bodyA+=''.join(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{r}" fill="url(#glowA)"/>' for x,y,w,h in panes)
# floor reflection: trapezoid
bodyA+=f'<path d="M{X0} {Y0+H+34} L{X0+W} {Y0+H+34} L{X0+W+90} 930 L{X0-90} 930 Z" fill="url(#floorA)" filter="url(#blurA)"/>'
bodyA+=f'<rect x="{X0}" y="{Y0+H+30}" width="{W}" height="4" rx="2" fill="#f7b58c" opacity="0.55"/>'
open(f"{out}/a-khung-sang.svg","w").write(wrap(defsA,bodyA))

# ---------- B. Xem trước -> Lên màn (hai khung lệch) ----------
defsB='''<linearGradient id="liveB" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffb07f"/><stop offset="0.55" stop-color="#f0814a"/><stop offset="1" stop-color="#b8501f"/></linearGradient>
<filter id="glowB" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="26"/></filter>'''
bodyB=''
bodyB+='<rect x="210" y="250" width="440" height="280" rx="22" fill="none" stroke="#8f8e94" stroke-opacity="0.75" stroke-width="16"/>'
bodyB+='<rect x="380" y="430" width="440" height="280" rx="22" fill="#f0814a" opacity="0.55" filter="url(#glowB)"/>'
bodyB+='<rect x="374" y="424" width="452" height="292" rx="26" fill="#0b0c10"/>'
bodyB+='<rect x="380" y="430" width="440" height="280" rx="22" fill="url(#liveB)"/>'
bodyB+='<circle cx="776" cy="474" r="15" fill="#fff4ea"/>'
open(f"{out}/b-xem-truoc-len-man.svg","w").write(wrap(defsB,bodyB))

# ---------- C. Bàn trộn (ba cần gạt) ----------
defsC='''<linearGradient id="knobC" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3a3e49"/><stop offset="1" stop-color="#22252c"/></linearGradient>
<linearGradient id="knobLive" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffb07f"/><stop offset="1" stop-color="#d9652e"/></linearGradient>
<filter id="glowC" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="30"/></filter>'''
bodyC=''
xs=[332,512,692]; pos=[600,360,520]
for i,(x,p) in enumerate(zip(xs,pos)):
    live = i==1
    bodyC+=f'<rect x="{x-7}" y="230" width="14" height="564" rx="7" fill="#08090b" stroke="#363944" stroke-width="3"/>'
    if live:
        bodyC+=f'<rect x="{x-7}" y="{p}" width="14" height="{794-p}" rx="7" fill="#f0814a" opacity="0.9"/>'
        bodyC+=f'<rect x="{x-86}" y="{p-46}" width="172" height="92" rx="20" fill="#f0814a" opacity="0.6" filter="url(#glowC)"/>'
    bodyC+=f'<rect x="{x-80}" y="{p-40}" width="160" height="80" rx="16" fill="url(#{"knobLive" if live else "knobC"})" stroke="{"#ffd2b5" if live else "#4a4e5a"}" stroke-width="3"/>'
    bodyC+=f'<rect x="{x-56}" y="{p-3}" width="112" height="6" rx="3" fill="{"#7a2e10" if live else "#101116"}"/>'
open(f"{out}/c-ban-tron.svg","w").write(wrap(defsC,bodyC))

X0,Y0,W,H=190,280,644,420; g=44; hy=Y0+int(H*0.36)
panes=[(X0,Y0,vx-g/2-X0,hy-g/2-Y0),(vx+g/2,Y0,X0+W-(vx+g/2),hy-g/2-Y0),(X0,hy+g/2,vx-g/2-X0,Y0+H-(hy+g/2)),(vx+g/2,hy+g/2,X0+W-(vx+g/2),Y0+H-(hy+g/2))]
bodyS='<rect x="0" y="0" width="1024" height="1024" fill="url(#haloA)"/>'+''.join(f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="14" fill="url(#glowA)"/>' for x,y,w,h in panes)
open(f"{out}/a-khung-sang-nho.svg","w").write(wrap(defsA,bodyS))
