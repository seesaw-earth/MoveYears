#!/usr/bin/env python3
"""Apply a friendly cartoon teaching mannequin to v0.4. Python standard library only; motion data unchanged."""
import argparse, shutil, hashlib
from pathlib import Path

def once(h,a,b):
    if h.count(a)!=1: raise ValueError(f'Expected one v0.4 marker, got {h.count(a)}: {a[:100]}')
    return h.replace(a,b,1)

ELLIPSOID=r'''
  // v0.5: oriented ellipsoids with inverse-scale surface normals.
  function ellipsoid(p,col,hair=false){
    const up=unit(p.up),forward=unit(sub(p.forward,sc(up,dot(p.forward,up)))),right=unit(cross(forward,up));
    const [rx,ry,rz]=p.radii,rows=[];
    for(let i=0;i<=M;i++){
      const row=[];
      for(let j=0;j<=N;j++){
        const bound=hair?1.45-.55*cos[j]+.035*Math.cos(3*TAU*j/N):Math.PI;
        const t=bound*i/M,x=Math.sin(t)*sin[j],y=Math.cos(t),z=Math.sin(t)*cos[j];
        const point=add(p.a,add(sc(right,x*rx),add(sc(up,y*ry),sc(forward,z*rz))));
        const n=unit(add(sc(right,x/rx),add(sc(up,y/ry),sc(forward,z/rz))));
        row.push({p:point,n});
      }
      rows.push(row);
    }
    grid(rows,col);
  }
'''
BODY=r'''function bodyPrims(J, extra) {
  const P=[];
  const cap=(a,b,ra,rb,c)=>P.push({k:'cap',a,b,ra,rb,c});
  const ball=(a,r,c,tag)=>P.push({k:'ball',a,r,c,tag});
  const ell=(a,radii,up,forward,c,tag)=>P.push({k:'ellipsoid',a,radii,up,forward,c,tag});
  const basis=(axis,hint)=>{
    let v=sub(hint,sc(axis,dot(hint,axis)));
    if(len(v)<1e-4)v=cross(axis,Math.abs(axis[1])<.9?UP:[1,0,0]);
    return unit(v);
  };
  // Keep original skeletal joint centres and trajectories unchanged.
  for(const S of ['L','R']){
    const hip=J['hip'+S],knee=J['knee'+S],ank=J['ankle'+S];
    cap(hip,knee,.068,.052,'pants');
    cap(knee,ank,.052,.039,'pants');
    const heel=J['heel'+S],toe=J['toe'+S],axis=unit(sub(toe,heel));
    ell(mix(heel,toe,.48),[.044,.040,len(sub(toe,heel))*.5+.034],basis(axis,UP),axis,'shoe');
  }
  cap(J.hipL,J.hipR,.102,.102,'pants');
  const chest=mix(add(J.pelvis,sc(J.up,.05)),J.neck,.55);
  ell(chest,[.174,.258,.109],J.up,J.tf,'shirt');
  const collar=add(J.neck,sc(J.up,-.072));
  for(const S of ['L','R']){
    const sh=J['sh'+S],el=J['el'+S],wr=J['wr'+S];
    const upper=unit(sub(el,sh));
    // Sloped shoulder-neck bridge follows the shoulder point, not a separate ball.
    cap(collar,sh,.058,.057,'shirt');
    const sleeve=mix(sh,el,.43);
    cap(sh,sleeve,.059,.045,'shirt');
    cap(sleeve,el,.042,.039,'skin');
    cap(el,wr,.039,.030,'skin');
    const dir=unit(sub(wr,el));
    // Hand silhouette only; wrist axial rotation is not inferred.
    ell(J['hand'+S],[.032,.052,.022],dir,basis(dir,J.tf),'skin');
  }
  cap(add(J.neck,sc(J.up,-.038)),add(J.head,sc(J.hu,-.084)),.051,.041,'skin');
  ell(J.head,[.108,.109,.106],J.hu,J.hf,'skin','head');
  P.push({k:'haircap5',a:J.head,radii:[.112,.114,.111],up:J.hu,forward:J.hf,c:'hair',tag:'hair'});
  facePrims(J,P,cap,ball);
  if(extra)extra(J,P,cap,ball);
  return P;
}'''
FACE=r'''function facePrims(J,P,cap,ball){
  const hr=unit(cross(J.hf,J.hu)),center=J.head;
  const at=(x,y,z)=>add(add(add(center,sc(hr,x)),sc(J.hu,y)),sc(J.hf,z));
  const surface=(x,y)=>.106*Math.sqrt(Math.max(0,1-(x/.108)**2-(y/.109)**2));
  const mark=(x,y,radii,c,tag)=>P.push({k:'ellipsoid',a:at(x,y,surface(x,y)+.001),radii,up:J.hu,forward:J.hf,c,tag});
  const stroke=(points,r,c)=>{for(let i=1;i<points.length;i++)cap(points[i-1],points[i],r,r,c);};
  for(const sign of [-1,1]){
    P.push({k:'ellipsoid',a:at(sign*.103,-.009,0),radii:[.018,.026,.018],up:J.hu,forward:J.hf,c:'skin',tag:'ear'});
    mark(sign*.038,.012,[.008,.012,.004],'faceInk','eye');
    const brow=[.028,.038,.049].map((x,i)=>at(sign*x,.039+(i===1?.004:0),surface(x,.039+(i===1?.004:0))+.003));
    stroke(brow,.0028,'hair');
    mark(sign*.058,-.027,[.012,.007,.0025],'cheek','cheek');
  }
  cap(at(0,.004,.104),at(0,-.018,.121),.010,.011,'faceNose');
  const smile=[[-.023,-.042],[-.014,-.049],[0,-.052],[.014,-.049],[.023,-.042]].map(([x,y])=>at(x,y,surface(x,y)+.003));
  stroke(smile,.0025,'faceInk');
}'''

def patch(h):
    if 'v0.5: oriented ellipsoids' in h: raise ValueError('Already v0.5; use v0.4')
    if 'const depthRenderer = (()=>' not in h or 'Teaching viewer v0.3' not in h: raise ValueError('Expected depth-tested v0.4')
    h=once(h,'  function capsule(p,col){',ELLIPSOID+'\n  function capsule(p,col){')
    h=once(h,"else if(p.k==='haircap')sphere(p.a,p.r,col,p.up,p.forward,true);", "else if(p.k==='haircap')sphere(p.a,p.r,col,p.up,p.forward,true);\n        else if(p.k==='ellipsoid'||p.k==='haircap5')ellipsoid(p,col,p.k==='haircap5');")
    a=h.index('function bodyPrims(J, extra) {'); b=h.index('\n}\n',a)+2; h=h[:a]+BODY+h[b:]
    a=h.index('function facePrims(J,P,cap,ball){'); b=h.index('\n}\n',a)+2; h=h[:a]+FACE+h[b:]
    h=once(h,"hair: ['#81766C', '#A79B90', '#514942']", "hair: ['#685045', '#927263', '#48372F']")
    h=once(h,"skin: ['#F0C3A6', '#FBE2D2', '#C79074']", "skin: ['#F9C5A2', '#FFE3CC', '#D79B7C']")
    h=once(h,"shirt: ['#7E9B78', '#A9C2A3', '#5C7857']", "shirt: ['#86A678', '#B3CDA5', '#4F754B']")
    h=once(h,"const MAT = {", "const MAT = { cheek:['#F0A78D','#F6B6A0','#E3A18A'],")
    h=once(h,"(0.78+0.24*diffuse)*mix(0.64,1.0,rim)","(0.87+0.16*diffuse)*mix(0.76,1.0,rim)")
    h=once(h,"(.78+.24*d)*(.64+.36*q*q*(3-2*q))","(.87+.16*d)*(.76+.24*q*q*(3-2*q))")
    h=once(h,".12,1.62,add(sh,[0,.015,0])",".10,1.27,add(sh,[0,.09,0])")
    h=once(h,".10,1.16,mix(sh,J.head,.70)",".10,1.02,mix(sh,J.head,.82)")
    return h

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('preview',type=Path);p.add_argument('--out',type=Path,default=Path('deskbreak-preview-v05'));a=p.parse_args();src=a.preview.resolve();out=a.out.resolve()
    if src==out or out.is_relative_to(src) or src.is_relative_to(out):p.error('Use a separate output directory')
    files=['index.html','motions.json','import-report.json','SOURCE_COMMIT.txt','LICENSE-DESK-BREAK.txt']
    for f in files:
        if not (src/f).is_file():p.error('Missing '+str(src/f))
    try:h=patch((src/'index.html').read_text(encoding='utf-8'))
    except ValueError as e:p.error(str(e))
    out.mkdir(parents=True,exist_ok=True)
    for f in files[1:]:shutil.copy2(src/f,out/f)
    (out/'index.html').write_text(h,encoding='utf-8')
    assert (src/'motions.json').read_bytes()==(out/'motions.json').read_bytes()
    print('Cartoon teaching mannequin v0.5:',out/'index.html')
    print('HTML:',len(h.encode()),'bytes; motion data unchanged (SHA256 '+hashlib.sha256((out/'motions.json').read_bytes()).hexdigest()[:12]+').')
if __name__=='__main__':main()
