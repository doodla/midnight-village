import numpy as np, math, cv2
from PIL import Image, ImageDraw
A='/tmp/claude-0/-home-user-midnight-village/cc3a1997-e789-5dc1-9986-acfab1047181/scratchpad/mock/art/'
L='docs/design/art/layers/'
rng=np.random.default_rng(11)
moon=np.array(Image.open(L+'night-village/moon.png').convert('RGBA')).astype(float)
ys,xs=np.where(moon[...,3]>250); cy,cx=int(ys.mean()),int(xs.mean())
g=moon[cy-70:cy+70,cx-70:cx+70,:3].mean(-1); g=g/g.mean()
def grain(h,w):
    t=np.concatenate([g,g[:,::-1]],1); t=np.concatenate([t,t[::-1]],0)
    return np.tile(t,(h//t.shape[0]+1,w//t.shape[1]+1))[:h,:w]
def paper(mask,col):
    h,w=mask.shape; gr=grain(h,w)
    rgb=np.clip(np.array(col)[None,None,:]*gr[...,None],0,255)
    return np.dstack([rgb,mask]).astype('uint8')
def cut(size,poly,jit=1.6,ss=3):
    im=Image.new('L',(size*ss,size*ss),0); d=ImageDraw.Draw(im)
    d.polygon([((x+rng.normal(0,jit))*ss,(y+rng.normal(0,jit))*ss) for x,y in poly],fill=255)
    return np.array(im.resize((size,size),Image.LANCZOS))
SZ=420; c=SZ/2
def circle(r,n=90): return [(c+r*math.cos(2*math.pi*i/n),c+r*math.sin(2*math.pi*i/n)) for i in range(n)]
layers=[]
for i in range(16):
    a=2*math.pi*i/16+0.04*rng.normal(); long=i%2==0
    r0,r1=118,(200 if long else 168); wdt=(0.105 if long else 0.085)
    poly=[(c+r0*math.cos(a-wdt),c+r0*math.sin(a-wdt)),(c+r1*math.cos(a),c+r1*math.sin(a)),(c+r0*math.cos(a+wdt),c+r0*math.sin(a+wdt))]
    layers.append(paper(cut(SZ,poly,1.2),(227,161,58) if long else (240,205,130)))
layers.append(paper(cut(SZ,circle(112),1.0),(176,112,38)))
layers.append(paper(cut(SZ,circle(100),0.9),(236,176,72)))
out=Image.new('RGBA',(SZ,SZ),(0,0,0,0))
for lay in layers:
    im=Image.fromarray(lay); a=np.array(im.getchannel('A')).astype(float)*.5
    sh=np.zeros((SZ,SZ,4),'uint8'); sh[...,:3]=(42,29,43); sh[...,3]=np.roll(np.roll(a,4,0),-3,1)
    out.alpha_composite(Image.fromarray(sh)); out.alpha_composite(im)
out.save(A+'sun_warm.png'); out.resize((210,210),Image.LANCZOS).save(A+'sun_warm.webp',quality=90)
sky=np.array(Image.open(L+'dawn-gallows/sky_plate.png').convert('RGB')).astype(float)
lum=sky[20:150].mean(-1); gs=lum/cv2.GaussianBlur(lum,(0,0),25)
def plate(name,cols,edges):
    W,H=1024,768; gr=np.tile(np.concatenate([gs,gs[::-1]],0),(3,1))[:H,:W]
    img=np.zeros((H,W,3)); img[:]=cols[0]; x=np.arange(W); Y=np.arange(H)[:,None]
    for k,e in enumerate(edges):
        edge=np.cumsum(rng.normal(0,1.1,W)); edge=edge-np.linspace(edge[0],edge[-1],W)+e+8*np.sin(x/90+k)
        m=Y>edge[None,:]; img[(Y>edge[None,:]-5)&~m]*=0.82
        img[m]=cols[k+1]; img[m&(Y<edge[None,:]+2.5)]=np.clip(np.array(cols[k+1])*1.12,0,255)
    img=np.clip(img*gr[...,None],0,255).astype('uint8'); Image.fromarray(img).save(A+name+'.webp',quality=90); Image.fromarray(img).save(A+name+'.png')
plate('sky_evening',[(58,44,92),(132,88,118),(214,150,96)],[250,400])
plate('sky_reddusk',[(74,30,52),(140,46,40),(226,160,132)],[230,390])
plate('sky_night',[(21,23,47),(27,29,60),(33,34,70)],[300,470])
