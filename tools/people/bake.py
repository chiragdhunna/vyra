"""portrait -> scene (empty room), person (cut out), mouth/eye sheets, map.json"""
import sys,json,os
from lp_run import *
MOODS=('neutral','happy','sad')              # lower face
SHAPES=('round','plain','wide'); OPENS=(0,1/3,2/3,1)
UPPER=('neutral','happy','worried','raised','cross'); LIDS=(0,1,2)     # open, half, shut
GAZE=('left','right','up','down')
def low(m,s,o,k):
    d=dict(smile={'neutral':0,'happy':.85,'sad':max(-.7,k.get('sad_smile',-.6))}[m]); a=o*k.get("jaw",82)
    if s=='round': d.update(u=14+4*o,a=a*.75)
    elif s=='wide': d.update(e=9,a=a*.8)
    else: d.update(a=a)
    return d
def up(m,l,k):
    d={'neutral':{},'happy':dict(smile=.7),'worried':dict(brow=6,frown=1),'raised':dict(brow=16),'cross':dict(brow=-16)}[m].copy()
    w=k.get('wink',(0,9,19))[l]; d['wink']=w-(4 if m=='raised' and l==0 else 0)
    return d
def gaze(g,k):
    n=k.get('gaze',14); return {'left':dict(gx=-n),'right':dict(gx=n),'up':dict(gy=n*1.3),'down':dict(gy=-n*2.1)}[g]
def cells():
    lo=[('m',m,s,o) for m in MOODS for s in SHAPES for o in OPENS]
    hi=[('e',m,l,0) for m in UPPER for l in LIDS]+[('g',g,0,0) for g in GAZE]
    return lo,hi
def feather(w,h,p):
    x=(np.arange(w)+.5)/w*2-1; y=(np.arange(h)+.5)/h*2-1
    r=(np.abs(x)[None]**4+np.abs(y)[:,None]**4)**.25
    t=np.clip((1-r)/p,0,1); return t*t*(3-2*t)
OUTLINE={ # traced roughly by hand on the 512x896 portraits; the true edge is found near it
'vyra':[(268,108),(330,125),(375,170),(402,250),(440,330),(446,400),(430,460),(500,488),(512,500),(512,896),(0,896),(0,545),(50,500),(95,480),(108,430),(97,370),(108,300),(130,230),(160,170),(210,125)],
'kaito':[(293,80),(360,98),(410,150),(438,215),(420,290),(405,345),(385,410),(368,455),(440,478),(512,515),(512,896),(0,896),(0,560),(30,520),(110,490),(190,470),(178,430),(155,385),(138,325),(114,240),(118,190),(150,130),(200,95)],
'mirei':[(276,80),(350,100),(400,160),(435,250),(454,340),(450,440),(432,500),(420,530),(470,540),(512,560),(512,896),(0,896),(0,565),(60,535),(110,528),(92,490),(78,420),(85,320),(100,240),(130,160),(180,105)],
'sora':[(154,138),(205,138),(250,160),(290,162),(340,140),(400,130),(450,165),(480,230),(499,300),(482,345),(470,400),(420,440),(385,440),(365,478),(400,495),(470,530),(512,550),(512,896),(0,896),(0,600),(30,560),(100,530),(195,488),(165,440),(120,432),(98,385),(60,320),(50,260),(75,190),(110,155)],
'taren':[(292,74),(350,90),(395,150),(425,240),(415,300),(392,352),(440,385),(480,430),(490,455),(512,465),(512,896),(0,896),(0,505),(80,458),(110,415),(165,372),(150,335),(130,290),(138,230),(175,150),(230,95)],
}
def cutout(im,name,k):
    H,W=im.shape[:2]; o=np.zeros((H,W),np.uint8); cv2.fillPoly(o,[np.int32(OUTLINE[name])],1)
    pad=cv2.copyMakeBorder(o,60,60,60,60,cv2.BORDER_REPLICATE); el=lambda r:cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*r+1,)*2)
    r=k.get('band',20); inn=cv2.erode(pad,el(r))[60:-60,60:-60]; outr=cv2.dilate(pad,el(r))[60:-60,60:-60]
    m=np.where(inn>0,cv2.GC_FGD,np.where(outr==0,cv2.GC_BGD,np.where(o>0,cv2.GC_PR_FGD,cv2.GC_PR_BGD))).astype(np.uint8)
    # judge colours only against what is close by, in bands down the picture
    fg=np.zeros((H,W),np.float32); wt=np.zeros((H,W),np.float32)
    for y0 in range(0,H-100,100):
        y1=min(H,y0+200); mm=m[y0:y1].copy()
        if (mm==cv2.GC_FGD).sum()<200 or (mm==cv2.GC_BGD).sum()<200: res=(mm&1).astype(np.float32)
        else:
            near=cv2.dilate((mm>1).astype(np.uint8),el(26)); q=mm.copy()
            cv2.grabCut(im[y0:y1],q,None,np.zeros((1,65)),np.zeros((1,65)),4,cv2.GC_INIT_WITH_MASK); res=((q==1)|(q==3)).astype(np.float32)
        w=np.hanning(y1-y0+2)[1:-1,None].astype(np.float32); w[0 if y0==0 else slice(0,0)]=1; fg[y0:y1]+=res*w; wt[y0:y1]+=w
    fg=(fg/np.maximum(wt,1e-4)>.5).astype(np.uint8); fg=cv2.medianBlur(fg,5)
    n,l,st,_=cv2.connectedComponentsWithStats(fg); fg=(l==1+np.argmax(st[1:,4])).astype(np.uint8)
    n,l,st,_=cv2.connectedComponentsWithStats(1-fg)
    for i in range(1,n):
        if st[i,4]<900: fg[l==i]=1
    fg=cv2.GaussianBlur(fg.astype(np.float32),(0,0),1.0)
    g=im.astype(np.float32)/255; g=g.mean(2); rr=(9,9); box=lambda z:cv2.blur(z,rr); mg,ma=box(g),box(fg); A=(box(g*fg)-mg*ma)/(box(g*g)-mg*mg+4e-4); B=ma-A*mg
    a=np.clip((box(A)*g+box(B)-.12)/.76,0,1); a[outr==0]=0; a[inn>0]=1; return a
def fill(im,a,grow=1.):
    """colour of what is behind (or at the rim of) a layer, pushed inwards"""
    w=np.clip(1-a*grow,0,1)[...,None].astype(np.float32); w[w<.98]=0; pyr=[(im.astype(np.float32)*w,w)]
    while min(pyr[-1][0].shape[:2])>2: pyr.append((cv2.pyrDown(pyr[-1][0]),cv2.pyrDown(pyr[-1][1])[...,None]))
    c=pyr[-1][0]/np.maximum(pyr[-1][1],1e-6)
    for q,v in reversed(pyr[:-1]):
        c=cv2.pyrUp(c,dstsize=(q.shape[1],q.shape[0])); v=np.clip(v,0,1); c=np.where(v>1e-3,(q/np.maximum(v,1e-6))*v+c*(1-v),c)
    return c

GRID=dict(m=(20,16),e=(30,18)) # squares across and down
def moves(cells,kind):
    """how far each point of the first picture has moved in every other one"""
    c,r=GRID[kind]; h,w=cells[0].shape[:2]; f=cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM); f.setFinestScale(0); f.setPatchSize(12); f.setPatchStride(3); f.setVariationalRefinementAlpha(30.)
    g=lambda z:cv2.createCLAHE(2.,(4,4)).apply(cv2.cvtColor(z,cv2.COLOR_BGR2GRAY)); xs=np.linspace(0,w-1,c+1); ys=np.linspace(0,h-1,r+1)
    gx,gy=np.meshgrid(np.arange(w,dtype=np.float32),np.arange(h,dtype=np.float32)); ex=np.minimum(gx,w-1-gx)/(w*.12); ey=np.minimum(gy,h-1-gy)/(h*.12); hold=np.clip(np.minimum(ex,ey),0,1)
    base=g(cells[REF[kind]]); out=[]
    def flow(a,b,init=None): return f.calc(a,b,init)
    for i,(cell,via) in enumerate(cells_via(cells,kind)):
        if i==REF[kind]: out.append(np.zeros((r+1,c+1,2))); continue
        fl=np.zeros((h,w,2),np.float32); prev=base
        for j in via+[i]: # through the pictures in between, so no step is large
            cur=g(cells[j]); st=flow(prev,cur); mx,my=gx+fl[...,0],gy+fl[...,1]
            fl=fl+cv2.remap(st,mx,my,cv2.INTER_LINEAR,borderMode=cv2.BORDER_REPLICATE); prev=cur
        fl=cv2.GaussianBlur(cv2.medianBlur(fl,5),(0,0),3.5 if kind=='m' else 2.2)*hold[...,None]
        out.append(np.dstack([cv2.remap(fl[...,q],*[v.astype(np.float32) for v in np.meshgrid(xs,ys)],cv2.INTER_LINEAR) for q in(0,1)]))
    return np.stack(out)
REF=dict(m=4,e=0)
def cells_via(cells,kind):
    for i in range(len(cells)):
        if kind=='m': m,sh,o=i//12,i//4%3,i%4; via=[4+x for x in range(1,o)] if o>1 else []; via=via+([4+o] if o and (m or sh!=1) else [])
        else: via=[i-1] if i<15 and i%3==2 else []; via=([i-2]+via if i%3==2 and i>2 else via) if i<15 else []
        yield cells[i],[v for v in via if v!=i]
def bake(name,png,q,k,only=None,part=(0,1)):
    """q: hand-placed points: cx, eyeY, mouthY, chinY, faceW (px)"""
    im=cv2.imread(png); H,W=im.shape[:2]; cx,ey,my,ch,fw=q; d=my-ey
    cy=ey+d*.45; S=fw*k.get('crop',2.35); s=512/S
    M=np.float32([[s,0,256-cx*s],[0,s,256-cy*s]])
    cr=cv2.warpAffine(im,M,(512,512),flags=cv2.INTER_CUBIC,borderMode=cv2.BORDER_REPLICATE)
    mr=[cx-fw*.56,ey+d*.30,fw*1.12,(ch+d*.42)-(ey+d*.30)]; er=[cx-fw*.60,ey-d*.72,fw*1.20,d*1.32]
    lo,hi=cells(); jobs=lo+hi; cache=f'cache/{name}'; os.makedirs(cache,exist_ok=True)
    todo=[j for i,j in enumerate(jobs) if i%part[1]==part[0] and not os.path.exists(f'{cache}/{jobs.index(j)}.png')]
    if todo:
        lp=LP(); print(name,lp.source(cr),len(todo),flush=True)
        for j in todo:
            a=low(j[1],j[2],j[3],k) if j[0]=='m' else up(j[1],j[2],k) if j[0]=='e' else gaze(j[1],k)
            a.pop('frown',None); cv2.imwrite(f'{cache}/{jobs.index(j)}.png',lp.frame(**a))
    if part[1]>1: return
    out=f'people/{name}'; os.makedirs(out,exist_ok=True)
    def sheet_of(js,r,px,p):
        cw=int(px); chh=int(round(px*r[3]/r[2])); cols=4 if js[0][0]=='m' else 3; rows=-(-len(js)//cols); sc=cw/r[2]
        S2=np.zeros((rows*chh,cols*cw,4),np.uint8); al=(feather(cw,chh,p)*255).round().astype(np.uint8)
        inv=np.float32([[S/512*sc,0,(cx-256*S/512-r[0])*sc],[0,S/512*sc,(cy-256*S/512-r[1])*sc]])
        raw=[]
        for i,j in enumerate(js):
            f=cv2.imread(f'{cache}/{jobs.index(j)}.png'); c=cv2.warpAffine(f,inv,(cw,chh),flags=cv2.INTER_CUBIC,borderMode=cv2.BORDER_REPLICATE); raw.append(c)
            y,x=(i//cols)*chh,(i%cols)*cw; S2[y:y+chh,x:x+cw,:3]=c; S2[y:y+chh,x:x+cw,3]=al
        d=moves(raw,'m' if js[0][0]=='m' else 'e')
        return S2,[cw,chh],cols,np.clip(np.round(d*3),-127,127).astype(np.int8)
    msh,mc,mcol,mv=sheet_of(lo,mr,min(300,mr[2]*512/S),.34); esh,ec,ecol,ev=sheet_of(hi,er,min(320,er[2]*512/S),.34)
    a=cutout(im,k.get('who',name),k)
    big=cv2.dilate(a,np.ones((int(W/22),)*2)); bg=fill(im,big); m=np.clip(cv2.GaussianBlur(big,(0,0),W/160),0,1)[...,None]; bg=im*(1-m)+cv2.GaussianBlur(bg,(0,0),2)*m
    # behind them the colours were guessed; keep the camera's grain there too
    bg+=np.random.default_rng(1).normal(0,1.6,(H,W,1))*m
    rim=fill(im,1-cv2.erode((a>.97).astype(np.float32),np.ones((3,3)))); t=np.clip(a,0,1)[...,None]; edge=(t<.97); col=np.where(edge,rim*.55+im*.45,im)
    per=np.dstack([np.clip(col,0,255),a*255]).round().astype(np.uint8)
    W_=lambda n,i,qv:cv2.imwrite(f'{out}/{n}.webp',i,[cv2.IMWRITE_WEBP_QUALITY,qv])
    W_('scene',np.clip(bg,0,255).astype(np.uint8),82); W_('person',per,90); W_('mouth',msh,86); W_('eyes',esh,86)
    R1=lambda v:[round(float(x),1) for x in v]
    json.dump(dict(size=[W,H],face=R1([cx-fw*.62,ey-d*1.35,fw*1.24,(ch-ey)+d*1.45]),chin=round(ch+d*.05,1),shoulder=round(ch+d*k.get('neck',1.15),1),
        mouth=dict(rect=R1(mr),cell=mc,columns=mcol,grid=list(GRID['m'])),eyes=dict(rect=R1(er),cell=ec,columns=ecol,grid=list(GRID['e']))),open(f'{out}/map.json','w'))
    open(f'{out}/moves.bin','wb').write(mv.tobytes()+ev.tobytes()); print(mv.shape,ev.shape,np.abs(mv).max(),np.abs(ev).max())
    print(name,{f:os.path.getsize(f'{out}/{f}')//1024 for f in os.listdir(out)})
if __name__=='__main__':
    n,png,q,k=sys.argv[1],sys.argv[2],[float(v) for v in sys.argv[3].split(',')],eval(sys.argv[4])
    torch.set_num_threads(int(os.environ.get("T","4"))); bake(n,png,q,k)
