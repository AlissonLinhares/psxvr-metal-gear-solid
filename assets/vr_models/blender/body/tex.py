"""Paints the sneaking suit in UV space from rest-pose positions: albedo, roughness, height."""
import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import numpy as np, numba as nb
from scipy.ndimage import gaussian_filter as gf, distance_transform_edt as edt
from PIL import Image
import base
import sys
N=int(sys.argv[1]) if len(sys.argv)>1 and __name__=='__main__' else 2048
b=base.build(); P=b["P"]; F=b["F"]; FT=b["FT"]; T=b["T"]; J=b["J"]
def wmap(names):
    w=np.zeros(len(P))
    for k,v in b["W"].items():
        if any(k.startswith(n) for n in names):
            a=np.array(v); w[a[:,0].astype(int)]+=a[:,1]
    return w
wa=wmap(["upperarm","lowerarm","wrist","shoulder01"]); wl=wmap(["upperleg","lowerleg","foot"])
A=np.column_stack([P,wa,wl]).astype(np.float32)
tri=np.concatenate([F[:,[0,1,2]],F[:,[0,2,3]]]); tt=np.concatenate([FT[:,[0,1,2]],FT[:,[0,2,3]]])
@nb.njit(cache=True)
def rast(tri,tt,T,A,N):
    out=np.zeros((N,N,A.shape[1]),np.float32); m=np.zeros((N,N),np.uint8)
    for k in range(len(tri)):
        x=T[tt[k],0]*N-.5; y=(1-T[tt[k],1])*N-.5
        d=(y[1]-y[2])*(x[0]-x[2])+(x[2]-x[1])*(y[0]-y[2])
        if abs(d)<1e-9: continue
        for j in range(max(int(y.min())-1,0),min(int(y.max())+2,N)):
            for i in range(max(int(x.min())-1,0),min(int(x.max())+2,N)):
                a=((y[1]-y[2])*(i-x[2])+(x[2]-x[1])*(j-y[2]))/d; c=((y[2]-y[0])*(i-x[2])+(x[0]-x[2])*(j-y[2]))/d; e=1-a-c
                if a>-.02 and c>-.02 and e>-.02:
                    m[j,i]=1
                    for q in range(A.shape[1]): out[j,i,q]=a*A[tri[k,0],q]+c*A[tri[k,1],q]+e*A[tri[k,2],q]
    return out,m
R,M=rast(tri,tt,T,A,N); idx=np.nonzero(M)
X,Y,Z,WA,WL=[R[...,i][idx] for i in range(5)]; AX=np.abs(X)
rng=np.random.default_rng(3)
def noise3(p,f,seed):
    g=np.random.default_rng(seed).random((32,32,32)).astype(np.float32)
    q=p*f; i=np.floor(q).astype(int); t=(q-i).astype(np.float32); t=t*t*(3-2*t); r=0
    for a in(0,1):
        for c in(0,1):
            for e in(0,1): r=r+g[(i[:,0]+a)%32,(i[:,1]+c)%32,(i[:,2]+e)%32]*(t[:,0] if a else 1-t[:,0])*(t[:,1] if c else 1-t[:,1])*(t[:,2] if e else 1-t[:,2])
    return r*2-1
p3=np.stack([X,Y,Z],1); S=lambda a,c,x:(lambda t:t*t*(3-2*t))(np.clip((x-a)/(c-a),0,1))
arm=WA>.5; leg=(WL>.5)&~arm&(Z<.95); tor=~arm&~leg
def axis(a,c):
    a=np.array(a);c=np.array(c);L=np.linalg.norm(c-a);u=(c-a)/L; q=np.stack([AX,Y,Z],1)-a; t=q@u; r=q-t[:,None]*u; return t/L,r,L,u
sh,elb,wri=[J[k] for k in("upperarm01.R____head","lowerarm01.R____head","wrist.R____head")]
hp,kn,ft=[J[k] for k in("upperleg01.R____head","lowerleg01.R____head","foot.R____head")]
h=np.zeros(len(X),np.float32); mid=np.zeros(len(X),np.int8)   # 0 fabric, 1 rubber panel, 2 ribbed dark
stitch=np.zeros(len(X),np.float32)
def seam(f,mask,s,w=.0016,st=True):
    global h
    g=np.exp(-(f/w)**2)*mask; h-=g*1.0
    h+=np.exp(-((np.abs(f)-.0042)/.002)**2)*.30*mask
    if st:
        on=((np.abs(f)-.0062)**2<.0008**2)&(np.mod(s,.0062)<.0042)&mask; stitch[on]=1; h[on]+=.35
def panel(f,mask,m,s,raise_=.7,st=True):
    global h
    i=(f<0)&mask; mid[i]=m; h+=S(.0,-.004,f)*mask*raise_; seam(f,mask,s,st=st)
def ribs(mask,c,per,amp):
    global h; h+=mask*amp*(np.abs(np.sin(np.pi*c/per))**.6-.5)
sm=lambda a,c,k:np.maximum(a,c)+np.maximum(k-np.abs(a-c),0)**2/(4*k)   # rounded intersection
# ---- torso
yc=.012; th=np.degrees(np.arctan2(Y-yc,AX)); rr=np.hypot(AX,Y-yc); fr=tor&(Y>yc); bk=tor&(Y<=yc)
ab=sm(AX-(.052+.030*S(1.02,1.22,Z)),np.abs(Z-1.135)-.105,.03)
panel(ab,fr,1,Z)
for z0 in(1.075,1.12,1.165,1.21): seam(Z-z0-.10*(AX**1.3),fr&(ab<-.004),AX,.0022,False)
pec=sm(sm(np.abs(AX-.090)-.082,(1.262+.55*np.maximum(AX-.10,0))-Z,.018),Z-1.408+.22*AX,.018); panel(pec,fr,1,AX+Z)
seam(Z-(1.432-.10*AX),fr&(AX<.18),AX); seam(AX-.0,fr&(Z>1.26)&(Z<1.50),Z,.0022,False)
zipz=fr&(AX<.0035)&(Z>1.03)&(Z<1.50); h[zipz]+=.5*(np.mod(Z[zipz],.004)<.002)
sp=sm(AX-(.026+.012*S(1.1,1.35,Z)),np.abs(Z-1.23)-.20,.02); panel(sp,bk,2,Z); ribs((sp<-.004)&bk,Z,.012,.7)
sc=sm(sm(np.abs(AX-.105)-.050+.12*np.maximum(1.33-Z,0),np.abs(Z-1.345)-.085,.05),-(AX-.05),.03); panel(sc,bk,1,AX+Z)
lum=sm(np.abs(AX-.082)-.032,np.abs(Z-1.12)-.055,.03); panel(lum,bk,1,Z)
fl=rr*np.radians(np.abs(th+4)-(20+10*S(1.0,1.12,Z)-6*S(1.18,1.33,Z)))
fA=sm(fl,np.abs(Z-1.18)-.175,.03); keep=np.where(Y>yc,np.minimum(pec,ab),np.minimum(np.minimum(sc,lum),sp)); fA=sm(fA,.013-keep,.015); panel(fA,tor,2,Z); ribs((fA<-.004)&tor,Z,.0085,.55)

col=1.502+.02*S(.0,.06,Y)*-1-Z; panel(col,tor&(AX<.12),2,AX+Y); ribs((col<-.004)&tor&(AX<.12),Z,.007,.5)
# ---- arms (front = away from body, use outer/up direction)
t1,r1,L1,u1=axis(sh,elb); t2,r2,L2,u2=axis(elb,wri)
up=np.array([.75,-.25,.6]); 
def ang(r,u,ref):
    e=ref-u*np.dot(ref,u); e/=np.linalg.norm(e); c=np.cross(u,e); return np.degrees(np.arctan2(r@c,r@e)),np.linalg.norm(r,axis=1)
a1,d1=ang(r1,u1,up); a2,d2=ang(r2,u2,up); ua=arm&(t2<.03)|(arm&(t1<.93)); la=arm&~ua
cap=sm(d1*np.radians(np.abs(a1)-62+30*S(.2,.62,t1)),np.maximum(-t1-.10,t1-.60)*L1,.03); panel(cap,ua,1,t1*L1)
for k in(.16,.30,.44): seam((t1-k)*L1-.00012*np.abs(a1),ua&(cap<-.005),a1*.001,.002,False)
inn=sm(d1*np.radians(np.abs(np.abs(a1)-180)-34),np.maximum(.12-t1,t1-.90)*L1,.02); panel(inn,ua,2,t1*L1); ribs((inn<-.004)&ua,t1*L1,.0085,.5)
seam(d1*np.radians(np.abs(a1)-95),ua&(t1>.05)&(t1<.9),t1*L1)
elr=np.minimum(np.abs((t1-1)*L1),np.abs(t2*L2)); eb=arm&(elr<.045)
br=sm(d2*np.radians(np.abs(a2)-70+18*S(.4,.9,t2)),np.maximum(.22-t2,t2-.86)*L2,.025); panel(br,la,1,t2*L2,1.1)
for k in(.38,.52,.66): seam((t2-k)*L2+.00016*np.abs(a2),la&(br<-.006),a2*.001,.0024,False)
seam(elr-.045,arm&(np.minimum(np.abs(cap),np.minimum(np.abs(br),np.abs(inn)))>.012),a1*.001,st=False)
seam(d2*np.radians(np.abs(np.abs(a2)-180)-22),la&(t2>.22),t2*L2)
# ---- legs
t3,r3,L3,u3=axis(hp,kn); t4,r4,L4,u4=axis(kn,ft); f0=np.array([.0,1.,0]); out=np.array([1.,0,0])
a3,d3=ang(r3,u3,f0); a4,d4=ang(r4,u4,f0); o3=np.degrees(np.arctan2(r3[:,1],r3[:,0])); o4=np.degrees(np.arctan2(r4[:,1],r4[:,0]))
tl=leg&(t3<1); sl=leg&~tl
qd=sm(d3*np.radians(np.abs(a3-0)-(44-14*S(.4,.85,t3))),np.maximum(.22-t3,t3-.80)*L3,.04); panel(qd,tl,1,t3*L3)
for k in(.36,.50,.64): seam((t3-k)*L3+.0007*np.abs(a3)-.02,tl&(qd<-.006),a3*.001,.0024,False)
os_=sm(d3*np.radians(np.abs(o3)-20),np.maximum(.08-t3,t3-.88)*L3,.03); panel(os_,tl&(o3>-90),2,t3*L3); ribs((os_<-.004)&tl,t3*L3,.0085,.5)
seam(d3*np.radians(np.abs(np.abs(o3)-180)-20),tl&(t3>.12),t3*L3)
hm=sm(d3*np.radians(np.abs(np.abs(a3)-180)-30),np.maximum(.30-t3,t3-.78)*L3,.04); panel(hm,tl,1,t3*L3)
knr=np.minimum(np.abs((t3-1)*L3),np.abs(t4*L4)); seam(knr-.075,leg,a3*.001,st=False)
shn=sm(d4*np.radians(np.abs(a4)-52),np.maximum(.24-t4,t4-.80)*L4,.03); panel(shn,sl,1,t4*L4,1.1)
cf=sm(d4*np.radians(np.abs(np.abs(a4)-180)-42),np.maximum(.16-t4,t4-.62)*L4,.04); panel(cf,sl,2,t4*L4); ribs((cf<-.004)&sl,t4*L4,.010,.5)
# ---- cloth folds where the suit bends
def folds(mask,c,per,amp,seed):
    n=noise3(p3,9,seed)+.5*noise3(p3,23,seed+1); s=np.sin(2*np.pi*(c/per+.75*n)); return mask*amp*(1-np.abs(s))**1.6
back=np.clip(-np.cos(np.radians(a4)),0,1)
F_=folds(arm*np.exp(-(elr/.045)**2),(t1*L1+np.maximum(t2,0)*L2)+a1*.00012,.021,3.0,5)
F_+=folds(leg*np.exp(-(knr/.06)**2)*(.35+.65*back),t3*L3+np.maximum(t4,0)*L4,.026,3.2,7)
F_+=folds(np.exp(-((Z-.945)/.045)**2)*(Y>0)*(AX<.2)*~arm,Z*.8-AX*.9,.03,2.4,9)
F_+=folds(np.exp(-((Z-1.035)/.03)**2)*tor,Z,.022,1.6,11)
F_+=folds(np.exp(-(((AX-.18)/.035)**2+((Z-1.40)/.06)**2)),AX*.8-Z*.7,.024,2.2,13)
h+=F_*np.where(mid==1,.45,1)
h+=.35*noise3(p3,55,21)*(mid==0)+.12*noise3(p3,160,22)
# ---- colours
c=np.array([[.036,.047,.058],[.024,.029,.035],[.014,.016,.019]])[mid]
v=1+.16*noise3(p3,14,31)+.10*noise3(p3,60,33); c=c*v[:,None]
dirt=np.clip(.55*noise3(p3,7,41)+.45*noise3(p3,31,42)-.12,0,1)*(.35+.65*S(.7,.25,Z)); c=c*(1-dirt[:,None]*.5)+np.array([.085,.083,.074])*dirt[:,None]*.5
c[stitch>0]=[.050,.062,.073]
rgh=np.array([.80,.46,.62])[mid]+.07*noise3(p3,40,51)+dirt*.2
def full(a,fill):
    o=np.zeros((N,N),np.float32)+fill; o[idx]=a; i=edt(M==0,return_distances=False,return_indices=True); return o[i[0],i[1]]
if __name__=="__main__":
    H=full(h,0); H=gf(H,.7*N/4096); n=gf(H,9*N/4096); wear=np.clip((H-n)*.55-.25,0,1)   # raised edges rubbed lighter
    C=np.stack([full(c[:,i],0) for i in range(3)],-1); C=C*(1+wear[...,None]*1.1); C*=(1-np.clip((n-H)*.35,0,.6))[...,None]
    Q=full(rgh,.7)-wear*.12
    srgb=lambda x:np.where(x<.0031308,12.92*x,1.055*np.clip(x,1e-6,1)**(1/2.4)-.055)
    Image.fromarray((np.clip(srgb(C),0,1)*255).astype(np.uint8)).save(OUT+"suit_albedo.png",compress_level=1)
    Image.fromarray((np.clip(Q,0,1)*255).astype(np.uint8)).save(OUT+"suit_rough.png",compress_level=1)
    print("height",H.min(),H.max()); np.save(OUT+"h_range.npy",np.array([H.min(),H.max()]))
    Image.fromarray((np.clip((H+6)/14,0,1)*65535).astype(np.uint16)).save(OUT+"suit_height.png",compress_level=1)
    Image.fromarray((np.clip(srgb(C*3),0,1)*255).astype(np.uint8)).resize((1400,1400)).save(OUT+"t.png")
