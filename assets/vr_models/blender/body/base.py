"""Anatomical base: MakeHuman CC0 mesh + macro targets, in metres, Blender frame (facing +Y, right = +X)."""
import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import numpy as np, json, os
D=MAKEHUMAN
def load():
    V=[];T=[];F=[];FT=[];G=[];g=None
    for l in open(D+"3dobjs/base.obj"):
        p=l.split()
        if not p: continue
        if p[0]=='v': V.append([float(x) for x in p[1:4]])
        elif p[0]=='vt': T.append([float(x) for x in p[1:3]])
        elif p[0]=='g': g=p[1]
        elif p[0]=='f':
            q=[x.split('/') for x in p[1:]]
            F.append([int(x[0])-1 for x in q]); FT.append([int(x[1])-1 for x in q]); G.append(g)
    return np.array(V),np.array(T),F,FT,G
def tgt(V,name,w):
    for l in open(D+"targets/"+name+".target"):
        if l[0]=='#' or not l.strip(): continue
        p=l.split(); V[int(p[0])]+=w*np.array([float(x) for x in p[1:4]])
def build():
    V,T,F,FT,G=load()
    tgt(V,"macrodetails/caucasian-male-young",1)
    tgt(V,"macrodetails/universal-male-young-maxmuscle-averageweight",.72)
    tgt(V,"macrodetails/universal-male-young-maxmuscle-maxweight",.18)
    tgt(V,"macrodetails/universal-male-young-averagemuscle-averageweight",.10)
    tgt(V,"macrodetails/proportions/male-young-maxmuscle-averageweight-idealproportions",.55)
    tgt(V,"macrodetails/height/male-young-averagemuscle-averageweight-maxheight",.10)
    rig=json.load(open(D+"rigs/default.mhskel")); W=json.load(open(D+"rigs/default_weights.mhw"))["weights"]
    J={k:V[v].mean(0) for k,v in rig["joints"].items()}
    body=np.array([i for i,g in enumerate(G) if g=="body"])
    used=np.unique(np.array([F[i] for i in body]))
    foot=V[used][:,1].min()
    conv=lambda p:np.stack([-p[...,0],p[...,2],p[...,1]-foot],-1)*.1
    P=conv(V); J={k:conv(v) for k,v in J.items()}
    eye=J["eye.L____head"]; s=1.70/eye[2]
    off=np.array([0,J["neck01____head"][1]*s,0])
    P=P*s-off; J={k:v*s-off for k,v in J.items()}
    # legs straight under the hips: the base mesh stands astride, which tilted shins and boots
    def lw(pre):
        w=np.zeros(len(P))
        for k,v in W.items():
            if k.startswith(pre): a=np.array(v); w[a[:,0].astype(int)]+=a[:,1]
        return w
    wleg,wft=lw(("upperleg","lowerleg")),lw(("foot","toe")); side=P[:,0]>0
    for s_,sg in(("R",1),("L",-1)):
        hp=J[f"upperleg01.{s_}____head"].copy(); ft=J[f"foot.{s_}____head"].copy(); a=np.arctan2((ft[0]-hp[0])*sg-.012,hp[2]-ft[2])*sg
        R=np.array([[np.cos(a),0,np.sin(a)],[0,1,0],[-np.sin(a),0,np.cos(a)]]); f=lambda p:(p-hp)@R.T+hp; d=f(ft)-ft
        m=side==(sg>0); q=P[m]; P[m]=q+wleg[m,None]*(f(q)-q)+wft[m,None]*d
        for k in J:
            if k.split("____")[0].endswith("."+s_):
                if k.startswith(("upperleg","lowerleg")): J[k]=f(J[k])
                elif k.startswith(("foot","toe")): J[k]=J[k]+d
    dz=P[np.unique(np.array([F[i] for i in body]))][:,2].min(); print("feet height after straightening",dz)
    return dict(P=P,T=T,F=np.array([F[i] for i in body]),FT=np.array([FT[i] for i in body]),J=J,bones=rig["bones"],W=W,scale=s)
if __name__=="__main__":
    b=build(); P=b["P"]; u=np.unique(b["F"]); Q=P[u]
    print("scale",b["scale"],"top",Q.max(0),Q.min(0),len(u),len(b["F"]))
    for k in ["eye.L____head","neck01____head","clavicle.R____head","upperarm01.R____head","lowerarm01.R____head","wrist.R____head","lowerarm02.R____tail","pelvis.R____tail","upperleg01.R____head","lowerleg01.R____head","foot.R____head","foot.R____tail","spine03____head","root____head"]:
        if k in b["J"]: print(k,b["J"][k].round(3))
    for z in np.arange(.95,1.55,.05):
        m=(abs(Q[:,2]-z)<.02)&(abs(Q[:,0])<.2); print(round(z,2),Q[m].min(0).round(3)[:2],Q[m].max(0).round(3)[:2])
    T=b["T"]; print("uv",T.min(0),T.max(0))
