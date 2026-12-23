import os,sys; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from paths import OUT,REPO,MAKEHUMAN
import bpy,sys,math,numpy as np,json
import base
from mathutils import Vector,Matrix
from mathutils.bvhtree import BVHTree
from scipy.ndimage import gaussian_filter1d as g1, gaussian_filter as gf
from skimage.measure import marching_cubes
R=REPO; O=OUT
args=dict(a.split("=") for a in sys.argv[1:] if "=" in a)
shots=args.get("shots","front").split(","); samples=int(args.get("spp",24)); scale=float(args.get("res",.6))
bpy.ops.wm.read_factory_settings(use_empty=True); S=bpy.context.scene
b=base.build(); P=b["P"]; F=b["F"]; J=b["J"]; V=lambda *a:np.array(a,float)
# ---------------------------------------------------------------- skin groups
names=["torso","clavR","clavL","armR","armL","foreR","foreL","thighR","thighL","shinR","shinL","footR","footL"]
GR=np.load(OUT+"glove_ring.npy")   # outline of the glove's own wrist opening, 128 angles
def grp(k):
    s=k[-1] if k[-2:] in(".R",".L") else ""
    if k.startswith(("clavicle","shoulder01")): return "clav"+s
    if k.startswith("upperarm"): return "arm"+s
    if k.startswith(("lowerarm","wrist","finger","metacarpal")): return "fore"+s
    if k.startswith("upperleg"): return "thigh"+s
    if k.startswith("lowerleg"): return "shin"+s
    if k.startswith(("foot","toe")): return "foot"+s
    return "torso"
WT=np.zeros((len(P),len(names)))
for k,v in b["W"].items():
    a=np.array(v); WT[a[:,0].astype(int),names.index(grp(k))]+=a[:,1]
WT/=np.maximum(WT.sum(1,keepdims=True),1e-6)
# ---------------------------------------------------------------- pose
def T(p):M=np.eye(4);M[:3,3]=p;return M
def about(p,Rm):M=np.eye(4);M[:3,:3]=Rm;return T(p)@M@T(-np.asarray(p))
def rotv(a,c):
    q=Vector(a).rotation_difference(Vector(c)); return np.array(q.to_matrix())
LOW=args.get("mode")=="low"; PARTS="mode" in args; GID=[0]
fp=args.get("pose","fp")=="fp"
wrT={"R":V(.20,.36,1.20),"L":V(-.21,.33,1.15)} if fp else {"R":V(.43,.13,.985),"L":V(-.42,.13,.975)}
hdir={"R":V(-.22,1,.10),"L":V(.30,1,.04)} if fp else {"R":V(-.05,.35,-1),"L":V(.05,.38,-1)}
B={n:np.eye(4) for n in names}
fore={}
for s,sg in(("R",1),("L",-1)):
    sh,el,wr=[J[f"{n}.{s}____head"] for n in("upperarm01","lowerarm01","wrist")]
    la=np.linalg.norm(el-sh); lb=np.linalg.norm(wr-el); t=wrT[s]; d=t-sh; D=min(np.linalg.norm(d),(la+lb)*.995); u=d/np.linalg.norm(d)
    x=(la*la-lb*lb+D*D)/(2*D); pole=V(.45*sg,-.35,-1) if fp else V(.35*sg,-1,-.1); q=pole-u*(pole@u); q/=np.linalg.norm(q)
    E=sh+u*x+q*math.sqrt(max(la*la-x*x,0)); Wp=sh+u*D
    A=about(sh,rotv(el-sh,E-sh)); B["arm"+s]=A; B["clav"+s]=about(J[f"clavicle.{s}____head"],np.array(Matrix.Rotation(math.radians(sg*(3 if fp else 8)),3,'Y')))
    e2=(A@np.append(wr,1))[:3]; B["fore"+s]=about(E,rotv(e2-E,Wp-E))@A; fore[s]=(E,Wp)
    hp,kn,ft=[J[f"{n}.{s}____head"] for n in("upperleg01","lowerleg01","foot")]
    L=about(hp,np.array(Matrix.Rotation(math.radians(0),3,'Y'))); B["thigh"+s]=L; B["shin"+s]=L
    fa=(L@np.append(ft,1))[:3]; Ft=T(fa-ft)@about(ft,np.array(Matrix.Rotation(math.radians(0),3,'Z'))); B["foot"+s]=Ft
if PARTS: B={n:np.eye(4) for n in names}
MB=np.stack([B[n] for n in names])
def pose(p,w):
    M=np.einsum('vb,bij->vij',w,MB); return np.einsum('vij,vj->vi',M,np.column_stack([p,np.ones(len(p))]))[:,:3]
# ---------------------------------------------------------------- materials
def nodes(name):
    m=bpy.data.materials.new(name); m.use_nodes=True; return m,m.node_tree,m.node_tree.nodes["Principled BSDF"]
def mat(name,c,rough=.7,metal=0,weave=0,grain=.15,gscale=260,wear=.0):
    m,t,p=nodes(name); N=t.nodes; L=t.links
    tc=N.new("ShaderNodeTexCoord"); n=N.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value=gscale; n.inputs["Detail"].default_value=4; L.new(tc.outputs["Object"],n.inputs["Vector"])
    big=N.new("ShaderNodeTexNoise"); big.inputs["Scale"].default_value=14; big.inputs["Detail"].default_value=6; L.new(tc.outputs["Object"],big.inputs["Vector"])
    r=N.new("ShaderNodeMapRange"); r.inputs[1].default_value=.3; r.inputs[2].default_value=.7; r.inputs[3].default_value=.72; r.inputs[4].default_value=1.28; L.new(big.outputs[0],r.inputs[0])
    mx=N.new("ShaderNodeVectorMath"); mx.operation='SCALE'; mx.inputs[0].default_value=c; L.new(r.outputs[0],mx.inputs["Scale"]); src=mx.outputs[0]
    if wear:
        ge=N.new("ShaderNodeNewGeometry"); cr=N.new("ShaderNodeMapRange"); cr.inputs[1].default_value=.53; cr.inputs[2].default_value=.62; cr.inputs[4].default_value=wear; L.new(ge.outputs["Pointiness"],cr.inputs[0])
        k=N.new("ShaderNodeMix"); k.data_type='RGBA'; L.new(cr.outputs[0],k.inputs[0]); L.new(src,k.inputs[6]); k.inputs[7].default_value=(*[min(x*3.2+.03,1) for x in c],1); src=k.outputs[2]
    L.new(src,p.inputs["Base Color"]); p.inputs["Metallic"].default_value=metal
    rr=N.new("ShaderNodeMapRange"); rr.inputs[3].default_value=max(rough-.1,.05); rr.inputs[4].default_value=min(rough+.1,1); L.new(big.outputs[0],rr.inputs[0]); L.new(rr.outputs[0],p.inputs["Roughness"])
    bp=N.new("ShaderNodeBump"); bp.inputs["Distance"].default_value=.0006; bp.inputs["Strength"].default_value=grain; L.new(n.outputs[0],bp.inputs["Height"]); last=bp
    if weave:
        for ax in("X","Z"):
            w=N.new("ShaderNodeTexWave"); w.bands_direction=ax; w.inputs["Scale"].default_value=weave; L.new(tc.outputs["Object"],w.inputs["Vector"]); q=N.new("ShaderNodeBump"); q.inputs["Distance"].default_value=.0005; q.inputs["Strength"].default_value=.28; L.new(w.outputs["Fac"],q.inputs["Height"]); L.new(last.outputs[0],q.inputs["Normal"]); last=q
    L.new(last.outputs[0],p.inputs["Normal"]); return m
def suitmat():
    m,t,p=nodes("suit"); N=t.nodes;L=t.links; im={}
    for k,cs in(("albedo","sRGB"),("rough","Non-Color"),("height","Non-Color")):
        i=N.new("ShaderNodeTexImage"); i.image=bpy.data.images.load(O+f"suit_{k}.png"); i.image.colorspace_settings.name=cs; i.interpolation='Cubic' if k=="height" else 'Linear'; im[k]=i
    L.new(im["albedo"].outputs[0],p.inputs["Base Color"]); L.new(im["rough"].outputs[0],p.inputs["Roughness"])
    uv=N.new("ShaderNodeUVMap"); vo=N.new("ShaderNodeTexVoronoi"); vo.inputs["Scale"].default_value=700; L.new(uv.outputs[0],vo.inputs["Vector"])
    q=N.new("ShaderNodeBump"); q.inputs["Distance"].default_value=.0009; q.inputs["Strength"].default_value=.35; L.new(vo.outputs[0],q.inputs["Height"])
    d=N.new("ShaderNodeBump"); d.inputs["Distance"].default_value=.014*1.15; L.new(im["height"].outputs[0],d.inputs["Height"]); L.new(q.outputs[0],d.inputs["Normal"]); L.new(d.outputs[0],p.inputs["Normal"])
    p.inputs["Sheen Weight"].default_value=.12; return m
suit=suitmat()
web=mat("web",(.020,.022,.021),.82,0,230,.3); web2=mat("web2",(.034,.036,.032),.85,0,230,.3)
cord=mat("cordura",(.026,.029,.028),.88,0,330,.35); poly=mat("polymer",(.016,.017,.019),.48,0,0,.25,900,.55); rub=mat("rubber",(.013,.013,.014),.62,0,0,.4,500,.35)
lea=mat("leather",(.018,.017,.017),.42,0,0,.5,330,.3); met=mat("metal",(.17,.175,.18),.36,1,0,.1,900,.5); hood=mat("hood",(.017,.019,.022),.85,0,300,.4)
# ---------------------------------------------------------------- mesh helpers
bodyf=F; bv=BVHTree.FromPolygons([tuple(p) for p in P],[tuple(f) for f in bodyf])
fc=P[bodyf].mean(1); fw=WT[bodyf].mean(1)
def weights(p):
    o=np.zeros((len(p),len(names)))
    for i,q in enumerate(p):
        co,n,fi,d=bv.find_nearest(Vector(q)); f=bodyf[fi]; dd=1/(np.linalg.norm(P[f]-np.array(co),axis=1)+1e-3); o[i]=(WT[f]*dd[:,None]).sum(0)/dd.sum()
    return o
ALL={}; HOLD=[0]; SKIP=[0]
class group:
    def __enter__(s): GID[0]+=1 if not HOLD[0] else 0; HOLD[0]+=1
    def __exit__(s,*a): HOLD[0]-=1
class skip:
    def __enter__(s): SKIP[0]+=1
    def __exit__(s,*a): SKIP[0]-=1
def add(name,v,f,m,rigid=None,tag="gear",smooth=True,sub=0,bev=0,auto=None):
    v=np.asarray(v,float); w=np.zeros((len(v),len(names)))
    if rigid: w[:,names.index(rigid)]=1
    else: w=weights(v)
    q=pose(v,w); me=bpy.data.meshes.new(name); me.from_pydata(q.tolist(),[],[list(map(int,x)) for x in f]); me.materials.append(m)
    o=bpy.data.objects.new(name,me); S.collection.objects.link(o); me.polygons.foreach_set("use_smooth",[smooth]*len(me.polygons)); me.update()
    if not locals().get("grouped") and not HOLD[0]: GID[0]+=1
    o["part"]=GID[0]; o["tag"]=tag
    if PARTS:
        for g_,n_ in enumerate(names):
            ids=np.flatnonzero(w[:,g_]>.01)
            if len(ids):
                vg=o.vertex_groups.new(name=n_)
                for i_ in ids: vg.add([int(i_)],float(w[i_,g_]),'REPLACE')
    if LOW and SKIP[0]: o["skip"]=1
    if bev and not(LOW and bev<.0025): x=o.modifiers.new("b","BEVEL"); x.width=bev; x.segments=1 if LOW else 3; x.limit_method='ANGLE'; x.angle_limit=.6
    if sub: x=o.modifiers.new("s","SUBSURF"); x.levels=x.render_levels=sub
    if bev or auto: x=o.modifiers.new("w","WEIGHTED_NORMAL"); x.keep_sharp=True
    ALL.setdefault(tag,[]).append(o); return o
def ray(o,d,far=.6):
    h=bv.ray_cast(Vector(o),Vector(d).normalized(),far); return None if h[0] is None else np.array(h[0])
def grid_faces(nu,nv,cu=False,cv=False,base=0):
    f=[]
    for i in range(nu if cu else nu-1):
        for j in range(nv if cv else nv-1): f.append((base+i*nv+j,base+((i+1)%nu)*nv+j,base+((i+1)%nu)*nv+(j+1)%nv,base+i*nv+(j+1)%nv))
    return f
def hullr(r):
    k=len(r); a=np.linspace(0,2*np.pi,k,endpoint=False); p=np.column_stack([r*np.cos(a),r*np.sin(a)])
    from scipy.spatial import ConvexHull
    h=p[ConvexHull(p).vertices]; o=np.zeros(k)
    for i,t in enumerate(a):
        d=V(math.cos(t),math.sin(t)); best=0
        for m in range(len(h)):
            q,e=h[m],h[(m+1)%len(h)]-h[m]; den=d[0]*e[1]-d[1]*e[0]
            if abs(den)<1e-12: continue
            s=(q[0]*e[1]-q[1]*e[0])/den; u=(q[0]*d[1]-q[1]*d[0])/den
            if s>0 and -1e-9<=u<=1+1e-9: best=max(best,s)
        o[i]=best
    return o
def band(name,c,n,front,width,off,th,m,rigid=None,k=112,taut=True,tag="gear",edge=.0022):
    """Closed strap hugging the body around axis n through c."""
    if LOW: k=36 if width>.04 and rigid=="torso" else 32 if name.startswith('cuff') else 20
    c=np.asarray(c,float); n=np.asarray(n,float); n/=np.linalg.norm(n); e=np.asarray(front,float); e=e-n*(e@n); e/=np.linalg.norm(e); g=np.cross(n,e)
    ws=np.linspace(-width/2,width/2,5); rs=np.zeros((k,5))
    for i in range(k):
        d=e*math.cos(2*np.pi*i/k)+g*math.sin(2*np.pi*i/k)
        for j,w in enumerate(ws):
            h=ray(c+n*w,d,.45); rs[i,j]=np.linalg.norm(h-c-n*w) if h is not None else np.nan
    for j in range(5):
        r=rs[:,j]; bad=np.isnan(r); r[bad]=np.interp(np.flatnonzero(bad),np.flatnonzero(~bad),r[~bad]); med=np.median(r); r=np.minimum(r,med*1.7); rs[:,j]=hullr(r) if taut else r
    rs=g1(rs,1.5*k/112,axis=0,mode='wrap'); prof=[(-1,-.009),(-.97,th),(.97,th),(1,-.009)] if LOW else [(-1,-.009),(-1,th*.75),(-1+2*edge/width,th),(0,th*1.02),(1-2*edge/width,th),(1,th*.75),(1,-.009)]
    v=[]
    for i in range(k):
        d=e*math.cos(2*np.pi*i/k)+g*math.sin(2*np.pi*i/k)
        for q,t in prof: v.append(c+n*q*width/2+d*(np.interp(q*width/2,ws,rs[i])+off+t))
    add(name,v,grid_faces(k,len(prof),cu=True),m,rigid,tag)
    def at(deg,w=0,o=0):
        i=deg/360*k; d=e*math.cos(math.radians(deg))+g*math.sin(math.radians(deg)); r=np.interp(i%k,np.arange(k+1),np.append(rs[:,2],rs[0,2])); return c+n*w+d*(r+off+th+o),d
    return at
def shell(name,a0,a1,front,amax,z0,z1,fn,m,rigid=None,res=(56,72),off=.002,p=4,tag="gear"):
    """Moulded plate over a limb: superellipse patch in (angle, height) around the axis a0->a1; fn(u,v) = thickness."""
    a0=np.asarray(a0,float);a1=np.asarray(a1,float); n=a1-a0; n/=np.linalg.norm(n); e=np.asarray(front,float); e=e-n*(e@n); e/=np.linalg.norm(e); g=np.cross(n,e)
    nu,nv=(11,15) if LOW else res; U=np.linspace(-1,1,nu); W=np.linspace(-1,1,nv); base_=np.zeros((nu,nv,3)); dirs=np.zeros((nu,nv,3)); rad=np.zeros((nu,nv)); TT=np.zeros((nu,nv))
    for i,u in enumerate(U):
        for j,w in enumerate(W):
            # square -> superellipse so the outline is round without jagged edges
            su=u*(1-abs(w)**p*.5)**(1/2 if p<3 else 1/p*1.6); sw=w*(1-abs(u)**p*.5)**(1/2 if p<3 else 1/p*1.6)
            a=math.radians(su*amax); t=(z0+z1)/2+sw*(z1-z0)/2; d=e*math.cos(a)+g*math.sin(a); c=a0+n*t
            h=ray(c,d,.35); rad[i,j]=np.linalg.norm(h-c) if h is not None else .05; dirs[i,j]=d; base_[i,j]=c; TT[i,j]=fn(u,w)
    rad=gf(rad,2.2*nu/56); front_=base_+dirs*(rad+off+TT)[...,None]; back=base_+dirs*(rad+off*.2)[...,None]
    v=list(front_.reshape(-1,3)); f=grid_faces(nu,nv); rim=[(i,0) for i in range(nu)]+[(nu-1,j) for j in range(1,nv)]+[(i,nv-1) for i in range(nu-2,-1,-1)]+[(0,j) for j in range(nv-2,0,-1)]
    q=len(v); v+= [back[i,j] for i,j in rim]; r=len(rim)
    for i in range(r): f.append((rim[i][0]*nv+rim[i][1],q+i,q+(i+1)%r,rim[(i+1)%r][0]*nv+rim[(i+1)%r][1]))
    f=[tuple(reversed(x)) for x in f]; return add(name,v,f,m,rigid,tag)
def frame(d,up=(0,0,1)):
    y=np.asarray(d,float); y/=np.linalg.norm(y); z=np.asarray(up,float); z=z-y*(z@y); z/=np.linalg.norm(z); return np.column_stack([np.cross(y,z),y,z])
CUBE=np.array([(x,y,z) for x in(-.5,.5) for y in(-.5,.5) for z in(-.5,.5)]); CF=[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)]
def box(p,fr,size,m,rigid,bev=.003,tag="gear",taper=0,lp=(0,0,0)):
    v=CUBE*np.asarray(size,float); v[:,0]*=1-taper*(v[:,1]>0); v[:,2]*=1-taper*(v[:,1]>0); return add("box",np.asarray(p)+(v+np.asarray(lp))@fr.T,CF,m,rigid,tag,bev=bev)
def tube(pts,r,m,rigid=None,k=10,tag="gear",closed=False,flat=1,nrm=None):
    if LOW: k=8 if r>.004 else 4
    pts=np.asarray(pts,float); n=len(pts); v=[]
    for i in range(n):
        t=pts[(i+1)%n]-pts[i-1] if closed else pts[min(i+1,n-1)]-pts[max(i-1,0)]; t/=np.linalg.norm(t); ref=nrm[i] if nrm is not None else V(0,0,1) if abs(t[2])<.9 else V(1,0,0); a=np.cross(t,ref); a/=np.linalg.norm(a); c=np.cross(a,t)
        for j in range(k): v.append(pts[i]+r*(a*math.cos(2*np.pi*j/k)+c*math.sin(2*np.pi*j/k)*flat))
    f=grid_faces(n,k,cu=closed,cv=True)
    if not closed: f+=[tuple(range(k))[::-1],tuple((n-1)*k+j for j in range(k))]
    return add("tube",v,f,m,rigid,tag)
def pouch(p,d,w,h,t,m,rigid,tag="gear",up=(0,0,1),strap=True):
    with group():
        fr=frame(d,up); c=np.asarray(p)+fr[:,1]*t/2
        box(c,fr,(w,t,h),m,rigid,.007,tag); box(c,fr,(w*1.03,t*1.10,h*.40),m,rigid,.006,tag,lp=(0,.0015,h*.315))
        if strap:
            box(c,fr,(w*.26,.003,h*.62),web,rigid,.001,tag,lp=(0,t*.56,h*.12)); box(c,fr,(w*.36,.007,h*.13),poly,rigid,.002,tag,lp=(0,t*.58,-h*.10)); box(c,fr,(w*.20,.004,h*.045),poly,rigid,.001,tag,lp=(0,t*.58+.004,-h*.10))
        for s in(() if LOW else (-1,1)): tube([c+fr@V(s*w*.47,t*.50,z) for z in np.linspace(-h*.42,h*.10,6)],.0011,web2,rigid,6,tag)
# ---------------------------------------------------------------- suit body and hood
keepw=WT[bodyf].mean(1); hand=np.zeros(len(P))
for k,v in b["W"].items():
    if k.startswith(("wrist","finger","metacarpal")):
        a=np.array(v); hand[a[:,0].astype(int)]+=a[:,1]
def submesh(name,sel,m,tag,uv=True,sub=2,offset=0):
    fs=bodyf[sel]; ft=b["FT"][sel]; u,inv=np.unique(fs,return_inverse=True); inv=inv.reshape(fs.shape); v=P[u].copy(); q=pose(v,WT[u])
    me=bpy.data.meshes.new(name); me.from_pydata(q.tolist(),[],inv.tolist()); me.materials.append(m); l=me.uv_layers.new(name="UVMap"); l.data.foreach_set("uv",b["T"][ft].reshape(-1)); me.polygons.foreach_set("use_smooth",[True]*len(me.polygons))
    o=bpy.data.objects.new(name,me); S.collection.objects.link(o); o["part"]=0; o["tag"]=tag
    if PARTS:
        for g_,n_ in enumerate(names):
            vg=o.vertex_groups.new(name=n_)
            for i_ in np.flatnonzero(WT[u][:,g_]>.01): vg.add([int(i_)],float(WT[u][i_,g_]),'REPLACE')
    if not LOW: x=o.modifiers.new("s","SUBSURF"); x.levels=x.render_levels=sub
    ALL.setdefault(tag,[]).append(o); return o
headz=1.545; fh=hand[bodyf].mean(1); isarm=(keepw[:,3:7].sum(1)>.5)
short=np.zeros(len(fc),bool)      # the sleeve ends before the wrist: the flexible cuff covers the joint
for s_ in "RL":
    e_,w_=J[f"lowerarm01.{s_}____head"],J[f"wrist.{s_}____head"]; short|=((fc-w_)@((w_-e_)/np.linalg.norm(w_-e_))>-.034)&(keepw[:,names.index("fore"+s_)]>.5)
submesh("Suit",(fh<.35)&~short&~((fc[:,2]>headz)&~isarm)&~(fc[:,2]<.245),suit,"body")
hv=submesh("Head",(fc[:,2]>headz-.03)&(np.abs(fc[:,0])<.12),hood,"head"); x=hv.modifiers.new("sm","SMOOTH"); x.factor=.5; x.iterations=14
# neck ring where the hood tucks into the collar
band("collar",(0,.012,1.525),(0,.10,1),(0,1,0),.036,.0045,.004,rub,"torso",taut=False)
# ---------------------------------------------------------------- belt, harness
Bc=V(0,.0,.985); inner=band("beltinner",Bc,(0,0,1),(0,1,0),.062,.002,.003,cord,"torso"); at=band("belt",Bc,(0,0,1),(0,1,0),.046,.005,.0035,web,"torso")
p,d=at(0,0,0); fr=frame(d); box(p,fr,(.064,.010,.044),poly,"torso",.003,lp=(0,.003,0)); box(p,fr,(.040,.006,.030),met,"torso",.002,lp=(0,.009,0))
for s in(-1,1): box(p,fr,(.012,.013,.028),met,"torso",.002,lp=(s*.029,.006,0))
for a,w,h,t in((-38,.062,.085,.030),(38,.062,.085,.030),(118,.072,.095,.036),(-150,.085,.10,.038),(150,.085,.10,.038)):
    p,d=at(a,-.012); pouch(p,V(d[0],d[1],0),w,h,t,cord,"torso")
for a in(-62,62,-20,20,-92,92): p,d=at(a); box(p,frame(V(d[0],d[1],0)),(.018,.004,.054),web2,"torso",.0015,lp=(0,.001,0))
NH,NA=(9,11) if LOW else (34,40)
def harness(s):
    pts=[]
    for z in np.linspace(1.02,1.40,NH): x=.058+.045*((z-1.02)/.38)**1.2; pts.append((V(s*x,.5,z),V(0,-1,0)))
    for a in np.linspace(6,174,NA): t=math.radians(a); x=.103-.004*math.sin(t); pts.append((V(s*x,.0,1.40)+V(0,math.cos(t),math.sin(t))*.3,-V(0,math.cos(t),math.sin(t))))
    for z in np.linspace(1.39,1.02,NH): x=.045+.058*((z-1.02)/.38); pts.append((V(s*x,-.5,z),V(0,1,0)))
    c=np.array([ray(o,d,.9) for o,d in pts]); c=g1(c,2.5*NH/34,axis=0,mode='nearest'); n=np.array([-d for o,d in pts]); n=g1(n,3*NH/34,axis=0,mode='nearest'); t=np.gradient(c,axis=0); t/=np.linalg.norm(t,axis=1)[:,None]; n-=t*(n*t).sum(1)[:,None]; n/=np.linalg.norm(n,axis=1)[:,None]; side=np.cross(t,n)
    def rib(w,o,th,m,i0=0,i1=None):
        v=[]; ids=range(len(c))[i0:i1]
        for i in ids:
            for q,h in(((-1,-.004),(-.97,th),(.97,th),(1,-.004)) if LOW else ((-1,-.004),(-1,th*.7),(-.88,th),(0,th*1.05),(.88,th),(1,th*.7),(1,-.004))): 
                co=c[i]+side[i]*q*w/2; hh=bv.find_nearest(Vector(co))[0]; lift=max(0,(np.array(hh)-co)@n[i]); v.append(co+n[i]*(o+h+lift*.8))
        add("strap",v,[x[::-1] for x in grid_faces(len(ids),4 if LOW else 7)],m,None,"harness")
    rib(.044,.003,.0035,web); rib(.058,.001,.0075,cord,NH-4*NH//34,NH+NA+6*NH//34)
    if not LOW: rib(.024,.0065,.002,web2,0,30); rib(.024,.0065,.002,web2,80,None)
    for i in((20*NH//34,NH+NA+12*NH//34)): box(c[i]+n[i]*.007,np.column_stack([side[i],n[i],np.cross(side[i],n[i])]),(.052,.007,.030),poly,"torso",.002,"harness"); box(c[i]+n[i]*.0105,np.column_stack([side[i],n[i],np.cross(side[i],n[i])]),(.034,.004,.012),met,"torso",.001,"harness")
    return c,n
hc={}
for s in(1,-1):
    with group(): hc[s]=harness(s)
z=1.345; xs=np.linspace(-.095,.095,30); cs=np.array([ray(V(x,.5,z),V(0,-1,0),.9) for x in xs]); cs[:,1]=hullr(np.r_[np.full(1,1)]) if False else np.maximum(g1(cs[:,1],2,mode='nearest'),cs[:,1].min()); cs[:,1]=np.maximum(cs[:,1],np.interp(xs,[-.095,-.05,.05,.095],[cs[0,1],cs[:,1].max(),cs[:,1].max(),cs[-1,1]]))
v=[]
for c in cs:
    for q,h in((-1,0),(-1,.002),(-.85,.003),(.85,.003),(1,.002),(1,0)): v.append(c+V(0,.007+h,q*.0125))
if LOW: v=[x for i,x in enumerate(v) if (i//6)%4==0 or i//6==29]; cs=cs[[i for i in range(30) if i%4==0 or i==29]]
add("cheststrap",v,grid_faces(len(cs),6),web2,"torso","harness"); box(cs[len(cs)//2]+V(0,.012,0),frame((0,1,0)),(.040,.009,.030),poly,"torso",.003,"harness")
# ---------------------------------------------------------------- limbs
kn={}; HAND={}
for s,sg in(("R",1),("L",-1)):
    hp,k_,ft=[J[f"{n}.{s}____head"] for n in("upperleg01","lowerleg01","foot")]; sh,el,wr=[J[f"{n}.{s}____head"] for n in("upperarm01","lowerarm01","wrist")]
    ax=(ft-hp)/np.linalg.norm(ft-hp)
    # knee pad: three moulded segments with ridges, on a padded base with two straps
    sm=lambda x:x*x*(3-2*x); cl=lambda x:min(max(x,0),1)
    kc=k_+V(0,0,.0); dn=(ft-k_)/np.linalg.norm(ft-k_)
    shell("kneebase",kc-dn*.14,kc+dn*.14,(sg*.10,1,0),80,.045,.235,lambda u,w:.008*sm(cl((1-max(abs(u),abs(w)))*9)),cord,None,off=.001)
    def cap(u,w):
        e=sm(cl((1-max(abs(u),abs(w)))*6)); dome=1-.45*u*u-.25*w*w; g=min(abs(w-.40),abs(w+.38)); groove=.0045*math.exp(-(g/.045)**2); ridge=.0022*(math.cos(w*26)>.2)*(abs(u)<.45)*(abs(w)<.30); return .008+e*(.013*dome+ridge)-groove*e
    shell("kneecap",kc-dn*.14,kc+dn*.14,(sg*.10,1,0),64,.066,.214,cap,poly,"shin"+s,res=(72,110),off=.001)
    for dz in(-.062,.060): band("kstrap",kc+dn*dz,dn,(0,1,0),.024,.0024,.0028,web,None,taut=False)
    # shin guard
    def shin(u,w):
        e=sm(cl((1-max(abs(u),abs(w)))*6)); return .004+e*(.006+.003*math.exp(-(u/.16)**2)-.003*math.exp(-((abs(u)-.55)/.05)**2))
    shell("shin",k_,ft,(0,1,0),70,.105,.250,shin,poly,"shin"+s,off=.0015)
    for t in(.128,.205): band("sstrap",k_+dn*t,dn,(0,1,0),.020,.0024,.0028,web,None,taut=False)
    # elbow pad
    da=(wr-el)/np.linalg.norm(wr-el); back=el-(sh+wr)/2; back/=np.linalg.norm(back)
    shell("elbow",el-da*.10,el+da*.10,back,72,.045,.165,lambda u,w:.004+sm(cl((1-max(abs(u),abs(w)))*6))*(.009*(1-.4*u*u-.3*w*w)-.003*math.exp(-((abs(w)-.42)/.05)**2)),poly,"fore"+s,off=.001)
    for t in(.045,): band("estrap",el+da*t,da,back,.020,.002,.0022,web,None)
    # forearm bracer straps and cuff
    # flexible cuff: starts over the sleeve, ends clamped on the glove's own wrist opening and turns with the glove
    z_=-da; y_=V(-.24*sg,.31,.28); y_-=z_*(y_@z_); y_/=np.linalg.norm(y_); x_=np.cross(y_,z_); HAND[s]=np.column_stack([x_,y_,z_]); k=32 if LOW else 128; v=[]
    prof=[(-.058,-.007,0),(-.0575,.0035,0),(-.040,.0042,0),(-.032,.0040,0),(-.024,.0040,0),(-.016,.0040,0),(-.008,.0038,0),(0,.0036,0),(.0045,.0050,0),(.0125,.0050,0),(.0145,.0026,0),(.0146,-.004,0)] if LOW else [(-.058,-.007,0),(-.058,.0028,0),(-.0565,.0044,0)]+[(t,.0042,.0009*math.sin((t+.034)/.034*math.pi*7)) for t in np.linspace(-.054,.002,57)]+[(.003,.0040,0),(.0042,.0054,0),(.0115,.0054,0),(.0135,.0046,0),(.0146,.0026,0),(.0146,-.004,0)]
    sec=np.zeros((k,len(prof)))
    for j_,(t,o_,f_) in enumerate(prof):
        m=min(max((t+.044)/.040,0),1); m=m*m*(3-2*m); w_=wr+da*min(t,-.02); cg=(x_*-.0038*sg+y_*-.0024)*m
        for i_ in range(k):
            a=2*np.pi*i_/k; d=x_*math.cos(a)+y_*math.sin(a); h=ray(w_,d,.12); sec[i_,j_]=np.linalg.norm(h-w_) if h is not None else np.nan
        r=sec[:,j_]; r[np.isnan(r)]=np.nanmedian(r); r=g1(hullr(np.minimum(r,np.median(r)*1.5)),k/40,mode='wrap')
        ga=np.interp((np.arange(k)/k if sg>0 else (.5-np.arange(k)/k)%1)*128,np.arange(129),np.append(GR,GR[0])); sec[:,j_]=r*(1-m)+ga*m+o_+(f_ if -.036<t<-.001 else 0)
        for i_ in range(k): pass
        sec[:,j_]=sec[:,j_]; prof[j_]=(t,cg)
    for i_ in range(k):
        a=2*np.pi*i_/k; d=x_*math.cos(a)+y_*math.sin(a)
        for j_,(t,cg) in enumerate(prof): v.append(wr+da*t+cg+d*sec[i_,j_])
    add("gaiter",v,[x[::-1] for x in grid_faces(k,len(prof),cu=True)],cord,"fore"+s); band("cuffs",wr-da*.047,da,(0,1,0),.014,.0046,.0018,web,"fore"+s,taut=True)
    # thigh rig
    dt=(k_-hp)/np.linalg.norm(k_-hp)
    for t in(.150,.215): a_=band("tstrap",hp+dt*t,dt,(sg,0,0),.030,.0025,.003,web,None); p,d=a_(90*sg,0,0); box(p,frame(d,-dt),(.034,.007,.036),poly,"thigh"+s,.002)
    c=hp+dt*.18; h=ray(c+V(sg*.4,0,0),V(-sg,0,0)); fr=frame(V(sg,-.02,-.10*0),-dt)
    box(h+V(sg*.007,0,0),fr,(.112,.007,.150),poly,"thigh"+s,.012)
    box(h+V(sg*.004,0,.13),fr,(.040,.004,.10),web,"thigh"+s,.001,lp=(0,0,-.04))
    if sg==-1:
        for dx in(-.028,.028): pouch(h+V(-.010,dx,0),V(-1,0,0),.050,.125,.030,cord,"thigh"+s,up=-dt)
    else:
        HR=(h+V(.034,-.004,.018),-dt)
# holster: moulded shell round the SOCOM, muzzle down
hz,hu=HR; H=frame(V(1,0,0),hu)     # columns: x' = ?, y' = outward, z' = up the thigh
Hx=np.cross(H[:,1],H[:,2]); Fw=V(0,1,0)-H[:,2]*H[1,2]; Fw/=np.linalg.norm(Fw)
def hol(pts2,x0,x1,m,bev,tag="gear"):
    v=[hz+Fw*a+H[:,2]*c+H[:,1]*x for x in(x0,x1) for a,c in pts2]; n=len(pts2); f=[tuple(range(n)),tuple(range(n,2*n))[::-1]]+[(i,i+n,(i+1)%n+n,(i+1)%n) for i in range(n)]
    o=add("holster",v,f,m,"thighR",tag,smooth=True,bev=bev); 
    import bmesh; bm=bmesh.new(); bm.from_mesh(o.data); bmesh.ops.recalc_face_normals(bm,faces=bm.faces); bm.to_mesh(o.data); bm.free(); return o
HOLD[0]+=1; GID[0]+=1
hol([(-.066,-.118),(.030,-.128),(.066,-.118),(.070,.020),(.048,.045),(.010,.030),(-.020,.012),(-.062,-.010)],-.022,.022,poly,.007)
hol([(-.052,-.095),(.040,-.105),(.052,-.020),(-.045,-.028)],.020,.0245,poly,.002)
for a,c in((-.056,-.105),(-.056,-.03),(.058,-.108),(.060,.004)): tube([hz+Fw*a+H[:,2]*c+H[:,1]*x for x in(.020,.0255)],.0045,met,"thighR",14)
hol([(-.030,.020),(-.012,.020),(-.004,.070),(-.022,.072)],-.0225,.0225,web,.002); HOLD[0]-=1
# ---------------------------------------------------------------- boots (SDF upper, extruded lug sole, laces)
def boot(s,sg):
    ft=J[f"foot.{s}____head"]; k_=J[f"lowerleg01.{s}____head"]; up=(k_-ft)/np.linalg.norm(k_-ft); toe=V(sg*.07,1,0); toe/=np.linalg.norm(toe); sd=np.cross(toe,V(0,0,1)); o=V(ft[0],ft[1],0)-toe*.0
    L=lambda x,y,z:o+sd*x*sg+toe*y+V(0,0,z)      # x>0 = outer side
    h=.0032; lo=V(-.13,-.13,0); hi=V(.13,.25,.30); n=((hi-lo)/h).astype(int); g=np.stack(np.meshgrid(*[lo[i]+h*np.arange(n[i]) for i in range(3)],indexing='ij'),-1)
    def cone(a,c,ra,rb,sc=V(1,1,1)):
        a=np.asarray(a,float)*1.;c=np.asarray(c,float); ab=(c-a); t=np.clip(((g-a)*ab).sum(-1)/(ab@ab),0,1); q=(g-a-t[...,None]*ab)/sc; return (np.sqrt((q**2).sum(-1))-(ra+(rb-ra)*t))*min(sc)
    def smin(a,c,k): m=np.clip(.5+.5*(c-a)/k,0,1); return c*(1-m)+a*m-k*m*(1-m)
    ul=V((up@sd)*sg,up@toe,up[2])
    d=cone((0,-.040,.052),(.002,.020,.058),.037,.036); d=smin(d,cone((.0,.02,.052),(-.004,.150,.036),.038,.032,V(1.10,1,.92)),.022); d=smin(d,cone((-.006,.13,.036),(-.012,.180,.034),.036,.028,V(1.12,1,.85)),.022)
    # shaft: the leg's own surface plus a thin layer of leather
    from scipy.ndimage import map_coordinates
    zs=np.linspace(.085,.300,24); na=48; an=np.linspace(0,2*np.pi,na,endpoint=False); Rr=np.zeros((24,na)); Cc=np.zeros((24,2))
    for iz,zz in enumerate(zs):
        w0=ft+(k_-ft)*(zz-ft[2])/(k_[2]-ft[2]); c0=V((w0-o)@sd*sg,(w0-o)@toe)
        for it in range(3):
            pp=[]
            for a_ in an:
                dl=V(np.cos(a_),np.sin(a_)); hh=ray(L(c0[0],c0[1],zz),sd*sg*dl[0]+toe*dl[1],.16); pp.append(np.linalg.norm(hh-L(c0[0],c0[1],zz)) if hh is not None else np.nan)
            pp=np.array(pp); bad=np.isnan(pp); pp[bad]=np.interp(np.flatnonzero(bad),np.flatnonzero(~bad),pp[~bad]) if bad.any() else pp[bad]
            c0=c0+np.array([(pp*np.cos(an)).mean(),(pp*np.sin(an)).mean()])*.8 if it<2 else c0
        Cc[iz]=c0; Rr[iz]=hullr(pp)
    Rr=g1(g1(Rr,1.2,axis=1,mode='wrap'),1.0,axis=0,mode='nearest')
    Xg,Yg,Zg=g[...,0],g[...,1],g[...,2]; fz=np.clip((Zg-zs[0])/(zs[-1]-zs[0])*23,0,23); cx=np.interp(Zg,zs,Cc[:,0]); cy=np.interp(Zg,zs,Cc[:,1]); ro=np.hypot(Xg-cx,Yg-cy); te=np.mod(np.arctan2(Yg-cy,Xg-cx),2*np.pi)/(2*np.pi)*na
    Rq=map_coordinates(np.concatenate([Rr,Rr[:,:1]],1),[fz.ravel(),te.ravel()],order=1).reshape(fz.shape)
    # real leather does not follow the ankle: ease grows from the snug collar down to the heel, most at the back
    ez=np.clip((.245-Zg)/.115,0,1); ez=ez*ez*(3-2*ez); bk=np.clip(-np.sin(te/na*2*np.pi),0,1); sdw=np.abs(np.cos(te/na*2*np.pi))
    ease=.0018+ez*(.0050+.0085*bk+.0045*sdw)
    fold=sum(A*np.exp(-((Zg-z_-.16*(Yg+.01)*q_-.004*np.sin(Xg*70+z_*90))/.0042)**2) for z_,A,q_ in((.118,.0016,1),(.136,.0021,.8),(.156,.0015,.5)))
    sha=np.maximum(ro-(Rq+ease+fold-.0007*(ez>0)*ez),.060-Zg); d=smin(d,sha,.026)
    # the upper drops straight onto the welt instead of tucking under
    i0=int(np.searchsorted(g[0,0,:,2],.042)); d[...,:i0]=d[...,:i0]*.25+d[...,i0:i0+1]*.75; d=g1(d,2.0,axis=2,mode="nearest")
    # panels carved into the leather: toe cap, heel counter, lace throat, ankle padding
    Xg,Yg,Zg=g[...,0],g[...,1],g[...,2]
    cut=lambda f,w,a:a*np.exp(-(f/w)**2)
    d=d-.0022*(1/(1+np.exp(-(Yg-.128-.25*np.abs(Xg)*0+.3*(Zg-.05))/.0012)))      # toe cap overlay
    d=d-.0020*(1/(1+np.exp((Yg+.038-.35*(Zg-.05))/.0012)))/(1+np.exp((Zg-.112)/.003))              # heel counter
    d=d+cut(Yg-.122+.3*(Zg-.05),.0012,.0015)
    ank=(np.sqrt((Yg+.004)**2+((Zg-.108)*1.1)**2)-.034); sx=1/(1+np.exp(-(np.abs(Xg)-.024)/.002)); d=d+sx*cut(ank,.0020,.0012)-sx*.0012/(1+np.exp(ank/.0012))
    for z0 in(.190,.215): d=d+cut(Zg-z0,.0022,.0016)/(1+np.exp((Yg-.012)/.004))
    d=np.maximum(d,Zg-.262); d=np.maximum(d,.020-Zg)
    v,f,_,_=marching_cubes(d,0,spacing=(h,)*3); v=v+lo; w=np.array([L(*q) for q in v]); fc_=f if sg==1 else f[:,::-1]
    wt=np.zeros((len(w),len(names))); t=np.clip((v[:,2]-.075)/.07,0,1); t=t*t*(3-2*t); wt[:,names.index("shin"+s)]=t; wt[:,names.index("foot"+s)]=1-t
    ob=add("boot",w,fc_[:,::-1],lea,"foot"+s,"gear"); q=pose(w,wt); ob.data.vertices.foreach_set("co",q.reshape(-1)); ob.data.update(); x=ob.modifiers.new("sm","SMOOTH"); x.factor=.5; x.iterations=2
    if PARTS:
        ob.vertex_groups.clear()
        for n_ in("shin"+s,"foot"+s):
            vg=ob.vertex_groups.new(name=n_); [vg.add([i],float(wt[i,names.index(n_)]),"REPLACE") for i in range(len(w))]
    if LOW: x=ob.modifiers.new("d","DECIMATE"); x.ratio=2600/(len(f))
    # sole: baked on its own, so its rubber never lands on the leather
    gid_=GID[0]; GID[0]=gid_+70
    ys=np.linspace(-.092,.216,16 if LOW else 48); out=[]
    def halfw(y,side):
        t=(y+.092)/.308; w=np.interp(t,[0,.04,.12,.28,.45,.62,.76,.88,.96,1],[.0,.024,.036,.038,.036,.044,.049,.042,.026,0]); return w*(1.0 if side>0 else np.interp(t,[0,.35,.5,.65,1],[1,.86,.78,.98,1]))
    ctr=lambda y:np.interp(y,[-.09,.05,.12,.216],[0,0,-.003,-.012])
    from scipy.spatial import ConvexHull
    q0=v[v[:,2]<.060][:,:2]; hu=q0[ConvexHull(q0).vertices]; hu=np.vstack([hu,hu[:1]]); sl=np.r_[0,np.cumsum(np.linalg.norm(np.diff(hu,axis=0),axis=1))]
    nr=2*len(ys)-2; tt_=np.linspace(0,sl[-1],nr,endpoint=False); rr_=np.column_stack([np.interp(tt_,sl,hu[:,k]) for k in(0,1)]); rr_=g1(rr_,1.2*nr/94,axis=0,mode='wrap')
    arch=np.exp(-((rr_[:,1]-.045)/.035)**2)*(rr_[:,0]<0); rr_[:,0]+=.010*arch; ring_=[tuple(x) for x in rr_]
    m_=len(ring_); rg=np.array(ring_); cen=rg.mean(0)
    prof=[(.0,.985),(.010,1.025),(.022,1.015),(.026,.95)] if LOW else [(.0,.97),(.008,1.012),(.011,1.02),(.0125,1.005),(.017,1.015),(.022,1.01),(.026,.95)]
    lift=lambda y:np.interp(y,[-.092,.10,.216],[0,0,.012]); heel=lambda y:0
    vv=[L(*(cen+(q-cen)*k),z_+lift(q[1])*(1 if z_<.05 else 1)) for z_,k in prof for q in rg]
    ff=[]
    for a in range(len(prof)-1):
        for i in range(m_): ff.append((a*m_+i,a*m_+(i+1)%m_,(a+1)*m_+(i+1)%m_,(a+1)*m_+i)[::sg])
    ff.append(tuple(range(m_))[::-sg]); ff.append(tuple((len(prof)-1)*m_+i for i in range(m_))[::sg]); add("sole",vv,ff,rub,"foot"+s,"gear")
    for i in(() if LOW else range(0,m_,3)):       # lugs along the edge
        q=rg[i]; nx=rg[(i+1)%m_]-rg[i-1]; nx/=np.linalg.norm(nx)+1e-9; o2=V(nx[1],-nx[0]); 
        
        c=cen+(q-cen)*1.018; T3=sd*sg*nx[0]+toe*nx[1]; O3=sd*sg*o2[0]+toe*o2[1]; box(L(c[0],c[1],.006+lift(q[1])),np.column_stack([T3,O3,V(0,0,1)]),(.0095,.004,.011),rub,"foot"+s,.001)
    GID[0]=gid_
    # tongue, eyelets and laces on the instep curve
    tree=BVHTree.FromPolygons([tuple(q) for q in w],[tuple(map(int,q)) for q in f]); Tn=[];
    for t in np.linspace(0,1,9):
        y=np.interp(t,[0,.35,.55,1],[.108,.052,.034,.030]); z=np.interp(t,[0,.35,.55,1],[.085,.118,.150,.245]); c=L(0,y-.05*(1 if t<.4 else 1),z-(.05 if t<.4 else .0)); dr=toe*(1 if t>.4 else .55)+V(0,0,0 if t>.4 else 1.); dr/=np.linalg.norm(dr)
        row=[]
        for x in np.linspace(-1,1,9):
            p0=c+sd*x*.017; hh=tree.ray_cast(Vector(p0+dr*.2),Vector(-dr),.3); row.append((np.array(hh[0]) if hh[0] is not None else p0+dr*.03,dr))
        Tn.append(row)
    RG=lambda t:"foot"+s if t<4 else "shin"+s
    for i,row in enumerate(Tn):
        ps=np.array([r[0]+r[1]*.0045 for r in row]); ps=g1(ps,1,axis=0,mode='nearest'); ps=ps[::2] if LOW else ps; tube(ps,.0021,web2,RG(i),8)
        for e_ in(() if 'mode' in args and LOW else (0,-1)): tube([row[e_][0]-row[e_][1]*.002,row[e_][0]+row[e_][1]*.0045],.0052,met,RG(i),14)
        if i<8:
            nx=Tn[i+1]
            for a,c in((0,8),(8,0)):
                q=np.array([row[a][0]*(1-t)+nx[c][0]*t+(row[a][1]*(1-t)+nx[c][1]*t)*(.0050+.006*math.sin(math.pi*t)+(.002 if a else 0)) for t in np.linspace(0,1,5 if LOW else 10)]); tube(q,.0020,web2,RG(i),8)
    # padded collar
    c=o+up*.262/up[2]; band("bootcollar",c-V(0,0,.004),up,(0,1,0),.016,.0040,.0030,rub,"shin"+s,taut=True)
for s,sg in(("R",1),("L",-1)):
    with group(): boot(s,sg)
if PARTS:
    arm=bpy.data.armatures.new("BodyRig"); ao=bpy.data.objects.new("BodyRig",arm); S.collection.objects.link(ao); bpy.context.view_layer.objects.active=ao; bpy.ops.object.mode_set(mode='EDIT')
    def bone(n,a,c,p=None):
        e=arm.edit_bones.new(n); e.head=a; e.tail=c; e.parent=arm.edit_bones[p] if p else None; e.roll=0
    bone("torso",J["root____head"],J["neck01____head"])
    for s in("R","L"):
        q=lambda n:J[f"{n}.{s}____head"]
        bone("clav"+s,q("clavicle"),q("upperarm01"),"torso"); bone("arm"+s,q("upperarm01"),q("lowerarm01"),"clav"+s); bone("fore"+s,q("lowerarm01"),q("wrist"),"arm"+s)
        bone("thigh"+s,q("upperleg01"),q("lowerleg01"),"torso"); bone("shin"+s,q("lowerleg01"),q("foot"),"thigh"+s); bone("foot"+s,q("foot"),q("foot")+V(0,.13,-.03),"shin"+s)
        # half-angle joints: the game turns them by half of the bend, so the hard pads ride over the joint
        bone("knee"+s,q("lowerleg01"),q("lowerleg01")+V(0,.06,0),"thigh"+s); bone("elbow"+s,q("lowerarm01"),q("lowerarm01")+V(0,-.06,0),"arm"+s)
        # the hand joint carries the glove's own axes (Blender: x, -z, y), the wrist joint turns by half
        bone("hand"+s,q("wrist"),q("wrist")+.05*V(*HAND[s][:,2])*-1,"fore"+s); bone("wrist"+s,q("wrist"),q("wrist")+V(0,.05,0),"fore"+s)
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in list(bpy.data.objects):
        if o.get("tag")=="head": bpy.data.objects.remove(o)
    for o in bpy.data.objects:
        kind=o.name.split(".")[0]
        if kind=="gaiter":
            s="R" if o.data.vertices[0].co.x>0 else "L"; w_=np.array(J[f"wrist.{s}____head"]); e_=np.array(J[f"lowerarm01.{s}____head"]); n=(w_-e_)/np.linalg.norm(w_-e_); o.vertex_groups.clear(); G=[o.vertex_groups.new(name=x+s) for x in("fore","wrist","hand")]
            for v in o.data.vertices:
                x=min(max((float((np.array(v.co)-w_)@n)+.038)/.036,0),1); a,b_=(1-2*x,2*x) if x<.5 else (2-2*x,2*x-1)
                sm_=lambda y:y*y*(3-2*y); G[0 if x<.5 else 1].add([v.index],1-sm_(b_),"REPLACE"); G[1 if x<.5 else 2].add([v.index],sm_(b_),"REPLACE")
            continue
        if kind not in("kneebase","kneecap","elbow"): continue
        s="R" if o.data.vertices[0].co.x>0 else "L"; q=lambda n:np.array(J[f"{n}.{s}____head"])
        c,e,up_,mid_,lo_=(q("lowerleg01"),q("foot"),"thigh","knee","shin") if kind!="elbow" else (q("lowerarm01"),q("wrist"),"arm","elbow","fore")
        n=(e-c)/np.linalg.norm(e-c); o.vertex_groups.clear(); G=[o.vertex_groups.new(name=x+s) for x in(up_,mid_,lo_)]
        for v in o.data.vertices:
            x=float((np.array(v.co)-c)@n)/(.095 if kind!="elbow" else .08); m=min(abs(x),1); m=.85*m*m*(3-2*m)
            G[0 if x<0 else 2].add([v.index],m,"REPLACE"); G[1].add([v.index],1-m,"REPLACE")
    dg=bpy.context.evaluated_depsgraph_get(); tot={}
    for o in bpy.data.objects:
        if o.type=='MESH':
            m=o.evaluated_get(dg).data; m.calc_loop_triangles(); tot[o.name.split(".")[0]]=tot.get(o.name.split(".")[0],0)+len(m.loop_triangles)
    print("TOT",sum(tot.values()),tot,"parts",GID[0]); bpy.ops.wm.save_as_mainfile(filepath=O+args["mode"]+".blend"); sys.exit()
# ---------------------------------------------------------------- the game's own models: gloves, watch, vest, gun, mask
def imp(fn,tag,M):
    old=set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=R+fn); new=[o for o in bpy.data.objects if o not in old]
    for o in list(new):
        if o.name.startswith("Icosphere"): new.remove(o); bpy.data.objects.remove(o)
    e=bpy.data.objects.new("root",None); S.collection.objects.link(e)
    for o in new:
        if o.parent is None:o.parent=e
    e.matrix_world=M; ALL.setdefault(tag,[]).extend(o for o in new if o.type=='MESH'); return new
def curl(new,s,amt):
    arm=[o for o in new if o.type=='ARMATURE'][0]
    for pb in arm.pose.bones:
        for f_,k in(("Index",.8),("Middle",1),("Ring",1.1),("Little",1.2)):
            if pb.name.startswith(f_) and any(x in pb.name for x in("Proximal","Intermediate","Distal")):
                ax=pb.bone.matrix_local.to_3x3().inverted()@Vector((0,0,1)); pb.rotation_mode='QUATERNION'; from mathutils import Quaternion; pb.rotation_quaternion=Quaternion(ax,math.radians(amt*k*(1 if s=="R" else -1)))
for s,fn,sg in(("R","right",1),("L","left",-1)):
    E,Wp=fore[s]; y=hdir[s]/np.linalg.norm(hdir[s]); th=V(-sg*.45,.1,1) if fp else V(-sg*.35,1,.2); x=np.cross(y,th); x/=np.linalg.norm(x); z=np.cross(x,y); M=np.eye(4); M[:3,:3]=np.column_stack([x,y,z]); M[:3,3]=Wp+y*.012
    new=imp(f"renderers/godot/project/vr_hand_{fn}.gltf","body",Matrix(M)); curl(new,s,14 if fp else 24)
IT="assets/vr_models/build/vr_item_"
imp(IT+"body_armor.glb","vest",Matrix.Translation((0,.006,.96))@Matrix.Diagonal((1.0,1.17,1.0,1)))
Mg=np.eye(4); Mg[:3,:3]=np.column_stack([np.cross(-H[:,2],Fw),-H[:,2],Fw]); Mg[:3,3]=hz-H[:,2]*.0; Mg=B["thighR"]@Mg
gn=imp("renderers/godot/project/vr_models/weapons/vr_gun_socom.glb","gear",Matrix(Mg))
for o in gn:
    if o.name.startswith("Suppressor"): ALL["gear"].remove(o); o.hide_render=True
imp(IT+"gas_mask.glb","mask",Matrix.Translation((0,J["eye.L____head"][1]-.035,1.70)))
# ---------------------------------------------------------------- studio
f,_t,_p=nodes("floor"); _p.inputs["Base Color"].default_value=(.030,.033,.036,1); _p.inputs["Roughness"].default_value=.6
nn=24; fv=[(-9,9*0+7,0),(9,7,0)]
v=[(x,y,z) for y,z in [(8,0),(-2.2,0)]+[(-2.2-1.6*math.sin(t),1.6-1.6*math.cos(t)) for t in np.linspace(.1,math.pi/2,14)]+[(-3.8,7)] for x in(-9,9)]
if "back" in shots: v=[(-x,-y,z) for x,y,z in v]
if 1: me=bpy.data.meshes.new("cyc"); me.from_pydata(v,[],[(2*i,2*i+1,2*i+3,2*i+2) for i in range(len(v)//2-1)]); me.materials.append(f); me.polygons.foreach_set("use_smooth",[True]*len(me.polygons)); S.collection.objects.link(bpy.data.objects.new("cyc",me))
else: bpy.ops.mesh.primitive_plane_add(size=30); bpy.context.object.data.materials.append(f)
W=bpy.data.worlds.new("w"); S.world=W; W.use_nodes=True; W.node_tree.nodes["Background"].inputs[0].default_value=(.30,.36,.42,1); W.node_tree.nodes["Background"].inputs[1].default_value=.22
mir=-1 if ("back" in shots) else 1
def area(loc,to,p,sz,c=(1,1,1)):
    l=bpy.data.lights.new("a",'AREA'); l.energy=p; l.size=sz; l.color=c; o=bpy.data.objects.new("a",l); S.collection.objects.link(o); loc=(loc[0]*mir,loc[1]*mir,loc[2]); o.location=loc; o.rotation_euler=(Vector(to)-Vector(loc)).to_track_quat('-Z','Y').to_euler()
area((1.9,2.3,2.7),(0,0,1.1),150,1.0,(1,.95,.88)); area((-2.6,1.4,1.5),(0,0,1.0),55,1.6,(.72,.86,1)); area((-1.5,-2.0,2.5),(0,0,1.2),170,.8,(.75,.88,1)); area((1.7,-1.9,1.8),(0,0,1.0),110,.8,(1,.92,.82))
S.render.engine='CYCLES'; S.cycles.samples=samples; S.cycles.use_denoising=True; S.cycles.max_bounces=4; S.cycles.caustics_reflective=False; S.view_settings.view_transform='AgX'; S.view_settings.look='AgX - Medium High Contrast'; S.view_settings.exposure=.05; S.render.use_persistent_data=True
cam=bpy.data.cameras.new("c"); co=bpy.data.objects.new("c",cam); S.collection.objects.link(co); S.camera=co; cam.clip_start=.02
def show(**k):
    for t,on in k.items():
        for o in ALL.get(t,[]): o.hide_render=not on
def shot(name,loc,to,fov,w,h):
    co.location=loc; co.rotation_euler=(Vector(to)-Vector(loc)).to_track_quat('-Z','Y').to_euler(); cam.angle=math.radians(fov); S.render.resolution_x=int(w*scale); S.render.resolution_y=int(h*scale); S.render.filepath=O+name; bpy.ops.render.render(write_still=True)
eye=(0,.205,1.655); lk=(0,.40,1.06)
for q in shots:
    if q=="front": show(head=1,mask=1,vest=0,harness=1); shot("r_front.png",(1.15,3.3,1.35),(0,0,.90),33,900,1300)
    if q=="vest": show(head=1,mask=1,vest=1,harness=0); shot("r_vest.png",(-1.15,3.3,1.35),(0,0,.90),33,900,1300)
    if q=="back": show(head=1,mask=1,vest=0,harness=1); shot("r_back.png",(-1.2,-3.3,1.35),(0,0,.90),33,900,1300)
    if q=="close": show(head=1,mask=1,vest=0,harness=1); shot("r_close.png",(.75,1.75,1.45),(.02,0,1.20),33,1200,1000)
    if q=="legs": show(head=1,mask=1,vest=0,harness=1); shot("r_legs.png",(.95,1.7,.75),(.03,0,.45),36,1000,1100)
    if q=="fp0": show(head=0,mask=0,vest=0,harness=1); shot("r_fp0.png",eye,lk,96,1200,900)
    if q=="fp1": show(head=0,mask=0,vest=1,harness=0); shot("r_fp1.png",eye,lk,96,1200,900)
if "save" in args: bpy.ops.wm.save_as_mainfile(filepath=O+args["save"])
if "save" in args:
    dg=bpy.context.evaluated_depsgraph_get(); n=0
    for t in("body","gear","harness"):
        k=sum(len(o.evaluated_get(dg).data.loop_triangles) if (o.evaluated_get(dg).data.calc_loop_triangles() or 1) else 0 for o in ALL[t]); print("TRIS",t,k)
