import zlib,struct,json,sys
def png(p):
    b=open(p,'rb').read();i=8;d=b'';c=[]
    while i<len(b):
        n,=struct.unpack('>I',b[i:i+4]);t=b[i+4:i+8];x=b[i+8:i+8+n];i+=12+n;c.append((t.decode(),n))
        if t==b'IHDR':w,h,bd,ct=struct.unpack('>IIBB',x[:10])
        if t==b'IDAT':d+=x
    r=zlib.decompress(d);bpp={2:3,6:4,0:1}[ct]*bd//8;s=w*bpp;o=[];pr=bytearray(s)
    for y in range(h):
        f=r[y*(s+1)];l=bytearray(r[y*(s+1)+1:(y+1)*(s+1)])
        for k in range(s):
            a=l[k-bpp] if k>=bpp else 0;u=pr[k];q=pr[k-bpp] if k>=bpp else 0
            if f==1:v=a
            elif f==2:v=u
            elif f==3:v=(a+u)//2
            elif f==4:
                e=a+u-q;v=min((abs(e-a),0,a),(abs(e-u),1,u),(abs(e-q),2,q))[2]
            else:v=0
            l[k]=(l[k]+v)&255
        o.append(bytes(l));pr=l
    return (w,h,bd,ct),o,c
def glb(p):
    b=open(p,'rb').read();n,=struct.unpack('<I',b[12:16]);j=json.loads(b[20:20+n]);A=j['accessors']
    return {x['name']:[(A[q['indices']]['count']//3,A[q['attributes']['POSITION']]['count']) for q in x['primitives']] for x in j['meshes']},[(x['name'],x.get('translation')) for x in j['nodes']]
W='renderers/godot/project/vr_models/weapons/vr_gun_stinger'
for k in('albedo','metallic','roughness'):
    a=png(f'{sys.argv[1]}/vr_gun_stinger_{k}.png');b=png(f'{W}_{k}.png');print(k,a[0],b[0],'pixels equal',a[1]==b[1],a[2],b[2])
a=glb(sys.argv[1]+'/vr_gun_stinger.glb');b=glb(W+'.glb');print(a[0]);print(b[0]);print('nodes equal',a[1]==b[1])
