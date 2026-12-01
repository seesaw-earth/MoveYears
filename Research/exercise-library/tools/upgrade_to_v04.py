#!/usr/bin/env python3
"""Upgrade a v0.2 or v0.3 Desk Break viewer directly to v0.4."""
import argparse, shutil
from pathlib import Path

TEACH_JS = r'''
/* Teaching viewer v0.3: illustration-only visual landmarks; no clinical scoring. */
const teach = {mode:'auto', guides:true, cached:new Map()};
function teachingKind(){
  const e=EXERCISE_LIBRARY.exercises[state.task], id=e.provenance?.source_id||e.id;
  if(e.category==='neck') return 'neck';
  if(/shrug|shoulder-roll|scapular|protraction|w-squeeze/.test(id)) return 'shoulder';
  if(e.category==='upper-body') return 'upper';
  return 'full';
}
function teachingPreset(){
  const e=EXERCISE_LIBRARY.exercises[state.task], tk=task(), kind=teach.mode==='full'?'full':teachingKind();
  const J=makeBody(tk.pose(0)), sh=mix(J.shL,J.shR,.5), id=e.provenance?.source_id||e.id;
  if(kind==='neck') return [/nod|chin-tuck/.test(id)?1.15:/tilt/.test(id)?0:.65,.10,1.16,mix(sh,J.head,.70)];
  if(kind==='shoulder') return [/roll|scapular|protraction/.test(id)?.85:.18,.12,1.62,add(sh,[0,.015,0])];
  if(kind==='upper') return [.48,.10,3.25,add(sh,[0,.05,0])];
  return tk.view.move;
}
function teachingLabels(){
  const zh=lang==='zh';
  $('#teach-auto').textContent=zh?'自动特写':'Auto close-up';
  $('#teach-full').textContent=zh?'全身':'Full body';
  $('#teach-guides').textContent=zh?'动作辅助线':'Motion guides';
  $('#teach-scrub').setAttribute('aria-label',zh?'动作进度':'Motion progress');
  $('#teach-auto').setAttribute('aria-pressed',String(teach.mode==='auto'));
  $('#teach-full').setAttribute('aria-pressed',String(teach.mode==='full'));
  $('#teach-guides').setAttribute('aria-pressed',String(teach.guides));
  $('#teach-controls').hidden=state.tab!=='move';
  $('#teach-notes-label').textContent=zh?'动作说明':'Movement notes';
}
function teachingPath(){
  if(teach.cached.has(state.task)) return teach.cached.get(state.task);
  const tk=task(), samples=[];
  for(let i=0;i<=48;i++) samples.push(makeBody(tk.pose(tk.dur*i/48)));
  const result={ref:samples[0],samples}; teach.cached.set(state.task,result); return result;
}
function facePrims(J,P,cap,ball){
  const hr=unit(cross(J.hf,J.hu)), center=J.head;
  const at=(x,y,z)=>add(add(add(center,sc(hr,x)),sc(J.hu,y)),sc(J.hf,z));
  // Ears and nose give the round mannequin head a visible 3-D orientation.
  ball(at(-.102,-.005,0),.023,'skin','ear'); ball(at(.102,-.005,0),.023,'skin','ear');
  cap(at(0,.005,.091),at(0,-.018,.129),.019,.013,'faceNose');
  for(const sign of [-1,1]) ball(at(sign*.038,.023,.096),.008,'faceInk','eye');
  cap(at(-.024,-.049,.088),at(.024,-.049,.088),.0025,.0025,'faceInk');
}
function teachingOverlay(ctx,W,H,camera,J){
  const metric=$('#teach-metric'), kind=teachingKind(), active=state.tab==='move'&&teach.guides;
  metric.hidden=!active||!['neck','shoulder','upper'].includes(kind);
  if(metric.hidden) return;
  const zh=lang==='zh', {ref,samples}=teachingPath(), proj=projector(camera), u=W/(view.clientWidth||W);
  const ink='#126C78', neutral='#806F60', hi='#B96928';
  const p2=p=>{const a=proj(p);return a.z>.10&&Number.isFinite(a.x)&&Number.isFinite(a.y)?a:null;};
  const line=(points,color,width,dash=[])=>{ctx.beginPath();let started=false;for(const p of points){const a=p2(p);if(!a){started=false;continue;}if(started)ctx.lineTo(a.x,a.y);else{ctx.moveTo(a.x,a.y);started=true;}}ctx.strokeStyle=color;ctx.lineWidth=width*u;ctx.setLineDash(dash.map(x=>x*u));ctx.stroke();ctx.setLineDash([]);};
  const dotAt=(p,color,r=5,hollow=false)=>{const a=p2(p);if(!a)return;ctx.beginPath();ctx.arc(a.x,a.y,r*u,0,TAU);ctx.fillStyle=hollow?colors.paper:color;ctx.fill();ctx.strokeStyle=hollow?color:colors.paper;ctx.lineWidth=1.5*u;ctx.stroke();};
  const arrow=(a,b,color)=>{line([a,b],color,2.4);const A=p2(a),B2=p2(b);if(!A||!B2)return;const dx=B2.x-A.x,dy=B2.y-A.y,n=Math.hypot(dx,dy);if(n<4*u)return;const x=dx/n,y=dy/n;ctx.beginPath();ctx.moveTo(B2.x,B2.y);ctx.lineTo(B2.x-9*u*x+4*u*y,B2.y-9*u*y-4*u*x);ctx.lineTo(B2.x-9*u*x-4*u*y,B2.y-9*u*y+4*u*x);ctx.closePath();ctx.fillStyle=color;ctx.fill();};
  const angle=(a,b)=>Math.acos(clamp(dot(unit(a),unit(b)),-1,1))*180/Math.PI;
  ctx.save();ctx.lineCap='round';ctx.lineJoin='round';
  if(kind==='neck'){
    const id=EXERCISE_LIBRARY.exercises[state.task].id, tilt=/tilt|levator/.test(id);
    const dir=k=>tilt?k.hu:k.hf;
    const yawOnly=/rotation|neck-turn/.test(id);
    const anchor=k=>yawOnly?add(k.head,[0,.16,0]):k.head;
    const start=k=>add(anchor(k),sc(dir(k),yawOnly?.035:tilt?.13:.135));
    const end=k=>add(anchor(k),sc(dir(k),yawOnly?.20:tilt?.24:.25));
    line(samples.map(end),neutral,1.6,[4,4]);
    line([start(ref),end(ref)],neutral,1.8,[5,4]);dotAt(end(ref),neutral,4,true);
    arrow(start(J),end(J),ink);
    const deg=angle(dir(ref),dir(J));
    const cm=len(sub(J.head,ref.head))*100;
    metric.textContent=zh?`相对起始位 ${deg.toFixed(0)}° · 头部位移 ${cm.toFixed(1)} cm`:`From start ${deg.toFixed(0)}° · head shift ${cm.toFixed(1)} cm`;
  } else {
    for(const S of ['L','R']){
      const sh='sh'+S,el='el'+S,wr='wr'+S,color=S==='L'?ink:hi;
      if(kind==='shoulder'){
        line(samples.map(k=>k[sh]),color,2,[3,3]);dotAt(ref[sh],neutral,5,true);
        arrow(ref[sh],J[sh],color);
      } else {
        // Keep the elbow visible for external rotation; show the wrist path, not a fictitious joint angle.
        line(samples.map(k=>k[wr]),color,1.4,[3,5]);
        if(/rotation/.test(EXERCISE_LIBRARY.exercises[state.task].id)) {dotAt(ref[el],neutral,5,true);dotAt(J[el],color,4);}
      }
      dotAt(J[sh],color,6);
    }
    if(kind==='shoulder'){
      const l=(J.shL[1]-ref.shL[1])*100,r=(J.shR[1]-ref.shR[1])*100;
      const signed=x=>(x>0?'+':'')+x.toFixed(1);
      metric.textContent=zh?`肩点高度变化 左 ${signed(l)} / 右 ${signed(r)} cm`:`Shoulder height change L ${signed(l)} / R ${signed(r)} cm`;
    }else metric.textContent=zh?'青色：左侧 · 橙色：右侧 · 虚线：手腕轨迹':'Teal: left · Orange: right · Dotted: wrist path';
  }
  ctx.restore();
}
$('#teach-auto').addEventListener('click',()=>{teach.mode='auto';teachingLabels();aim();});
$('#teach-full').addEventListener('click',()=>{teach.mode='full';teachingLabels();aim();});
$('#teach-guides').addEventListener('click',()=>{teach.guides=!teach.guides;teachingLabels();});
$('#teach-scrub').addEventListener('input',e=>{state.playing=false;$('#play').textContent=t('play');state.t=task().dur*Number(e.target.value)/1000;lastStep=-1;});
'''

def once(s,a,b):
    if s.count(a)!=1: raise ValueError(f'Template marker count {s.count(a)}: {a[:100]}')
    return s.replace(a,b,1)

def patch_teaching(h):
    if 'function makeDeskBody(s)' not in h or 'id="db-search"' not in h: raise ValueError('Expected v0.2 viewer')
    h=once(h,'</style>','''  .teach-controls{display:flex;gap:5px;align-items:center;flex-wrap:wrap;padding:0 14px 7px}.teach-controls button{border:1px solid var(--line);background:var(--card);border-radius:999px;padding:6px 10px;font-size:12px;font-weight:600;min-height:32px}.teach-controls button[aria-pressed=true]{background:var(--sage);color:var(--paper)}.teach-controls input{flex:1;min-width:60px;width:70px}.teach-metric{position:absolute;bottom:9px;left:8px;right:8px;text-align:center;pointer-events:none;font-size:12px;font-weight:600;color:var(--ink);background:var(--paper);border:1px solid var(--line);border-radius:10px;padding:6px 5px;line-height:1.4}.teach-metric small{font-weight:400}.stage:has(.teach-metric:not([hidden])) .hint{visibility:hidden}.stage{min-height:250px}.teach-notes{margin:4px 0 8px}.teach-notes summary{cursor:pointer;color:var(--ink-2);font-size:13px;font-weight:600}.panel{max-height:40%}.teach-metric{font-variant-numeric:tabular-nums}
</style>''')
    h=once(h,'  <section class="stage" id="stage">','''  <div class="teach-controls" id="teach-controls"><button type="button" id="teach-auto" aria-pressed="true">Auto close-up</button><button type="button" id="teach-full" aria-pressed="false">Full body</button><button type="button" id="teach-guides" aria-pressed="true">Motion guides</button><input type="range" id="teach-scrub" min="0" max="1000" value="0" aria-label="Motion progress"></div>
  <section class="stage" id="stage">''')
    h=once(h,'    <ol class="steps" id="steps"></ol>', '<details class="teach-notes"><summary id="teach-notes-label">Movement notes</summary><ol class="steps" id="steps"></ol></details>')
    h=once(h,'    <div class="hint" id="hint" data-i18n="hint"></div>','''    <div class="hint" id="hint" data-i18n="hint"></div>
    <div id="teach-metric" class="teach-metric" hidden></div>''')
    h=once(h,"const MAT = {", "const MAT = {\n  faceNose:['#E6B293','#F5CCB4','#93694F'], faceInk:['#624C40','#624C40','#624C40'],")
    h=once(h,"  if (extra) extra(J, P, cap, ball);", "  facePrims(J,P,cap,ball);\n  if (extra) extra(J, P, cap, ball);")
    h=once(h,"  const v = task().view[state.tab];", "  const v = state.tab==='move' ? teachingPreset() : task().view[state.tab];")
    h=once(h,"  renderPicker(); renderTask();\n}","  renderPicker(); renderTask(); teachingLabels();\n}")
    h=once(h,"  state.task = i; state.t = 0;", "  teach.mode='auto'; state.task = i; state.t = 0;")
    h=once(h,"  renderPicker(); renderTask(); aim();", "  renderPicker(); renderTask(); teachingLabels(); aim();")
    h=once(h,"  renderTask(); aim();", "  renderTask(); teachingLabels(); aim();")
    h=once(h,"const tk = task(), base = tk.view.move;", "const tk = task(), base = state.tab==='move'?teachingPreset():tk.view[state.tab];")
    h=once(h,"    render(vctx, W, H, orbitCam(cam, W, H), scene);", "    const oc=orbitCam(cam,W,H); render(vctx,W,H,oc,scene);\n    if(scene.bodies.some(b=>b.main)) teachingOverlay(vctx,W,H,oc,scene.bodies.find(b=>b.main).J);")
    h=once(h,"  // chips, cue, framing", "  if(scene.phoneView) $('#teach-metric').hidden=true;\n  if(state.tab==='move') $('#teach-scrub').value=String(Math.round(state.t/tk.dur*1000));\n  // chips, cue, framing")
    h=once(h,"readColors();\napplyLang();",TEACH_JS+"\nreadColors();\napplyLang();")
    h=h.replace('1.5, 14)', '0.9, 14)')
    # At start use the actual preset angle rather than adding arbitrary offset.
    h=once(h,"az: goal.az + .35", "az: goal.az")
    return h

DEPTH_JS=r'''
/* v0.4: shared WebGL depth buffer for opaque body and furniture. Canvas still draws UI/guides. */
const depthRenderer = (()=>{
  let canvas,gl,program,buffer,locations,failed=false;
  let cpuCanvas,cpuCtx,image,depth;
  const vs=`precision mediump float; attribute vec3 aPos; attribute vec3 aNormal; attribute vec3 aColor;
    uniform vec3 uEye,uRight,uUp,uForward; uniform vec4 uProjection;
    varying vec3 vNormal,vColor,vPosition;
    void main(){vec3 d=aPos-uEye;float z=dot(d,uForward);
      gl_Position=vec4(dot(d,uRight)*uProjection.x+z*uProjection.z,
                       dot(d,uUp)*uProjection.y+z*uProjection.w,
                       1.00501253*z-0.10025063,z);
      vNormal=aNormal;vColor=aColor;vPosition=aPos;}`;
  const fs=`precision mediump float; varying vec3 vNormal,vColor,vPosition; uniform vec3 uEye;
    void main(){vec3 n=normalize(vNormal);vec3 eye=normalize(uEye-vPosition);
      float diffuse=max(0.0,dot(n,normalize(vec3(-0.4,0.85,0.65))));
      float rim=smoothstep(0.03,0.34,max(0.0,dot(n,eye)));
      float light=(0.78+0.24*diffuse)*mix(0.64,1.0,rim);
      gl_FragColor=vec4(clamp(vColor*light,0.0,1.0),1.0);}`;
  function init(){
    canvas=document.createElement('canvas');
    gl=canvas.getContext('webgl',{alpha:true,depth:true,antialias:true,premultipliedAlpha:true,preserveDrawingBuffer:true});
    if(!gl)throw Error('WebGL unavailable');
    const shader=(type,source)=>{const s=gl.createShader(type);gl.shaderSource(s,source);gl.compileShader(s);if(!gl.getShaderParameter(s,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(s));return s;};
    program=gl.createProgram();gl.attachShader(program,shader(gl.VERTEX_SHADER,vs));gl.attachShader(program,shader(gl.FRAGMENT_SHADER,fs));gl.linkProgram(program);
    if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program));
    buffer=gl.createBuffer();locations={};
    for(const n of ['aPos','aNormal','aColor'])locations[n]=gl.getAttribLocation(program,n);
    for(const n of ['uEye','uRight','uUp','uForward','uProjection'])locations[n]=gl.getUniformLocation(program,n);
    canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();failed=true;});
    canvas.addEventListener('webglcontextrestored',()=>{gl=null;failed=false;});
    gl.enable(gl.DEPTH_TEST);gl.depthFunc(gl.LEQUAL);gl.disable(gl.CULL_FACE);gl.clearColor(0,0,0,0);
  }
  const N=24,M=12;
  const sin=Array.from({length:N+1},(_,i)=>Math.sin(TAU*i/N));
  const cos=Array.from({length:N+1},(_,i)=>Math.cos(TAU*i/N));
  const rgb=h=>[parseInt(h.slice(1,3),16)/255,parseInt(h.slice(3,5),16)/255,parseInt(h.slice(5,7),16)/255];
  const palette=new Map();
  let arr=new Float32Array(250000),offset=0;
  function vertex(p,n,c){if(offset+9>arr.length){const a=new Float32Array(arr.length*2);a.set(arr);arr=a;}for(let i=0;i<3;i++)arr[offset++]=p[i];for(let i=0;i<3;i++)arr[offset++]=n[i];for(let i=0;i<3;i++)arr[offset++]=c[i];}
  function tri(a,b,c,col){vertex(a.p,a.n,col);vertex(b.p,b.n,col);vertex(c.p,c.n,col);}
  function grid(rows,col){for(let i=0;i<rows.length-1;i++)for(let j=0;j<N;j++){const a=rows[i][j],b=rows[i+1][j],c=rows[i+1][j+1],d=rows[i][j+1];tri(a,b,c,col);tri(a,c,d,col);}}
  function sphere(center,r,col,up=UP,forward=[0,0,1],hair=false){
    const right=unit(cross(forward,up)),rows=[];
    for(let i=0;i<=M;i++){
      const row=[];
      for(let j=0;j<=N;j++){
        // Actual hairline in the head's own coordinates: higher at forehead, lower at nape.
        const bound=hair?1.36-.47*cos[j]+.035*Math.cos(3*TAU*j/N):Math.PI;
        const t=bound*i/M;
        const n=add(sc(up,Math.cos(t)),sc(add(sc(forward,cos[j]),sc(right,sin[j])),Math.sin(t)));
        const p=add(center,sc(n,r));row.push({p,n});
      }rows.push(row);
    }grid(rows,col);
  }
  function capsule(p,col){
    const delta=sub(p.b,p.a),length=len(delta);if(length<1e-6){sphere(p.a,Math.max(p.ra,p.rb),col);return;}
    const axis=sc(delta,1/length), side=unit(cross(axis,Math.abs(axis[1])<.9?UP:[1,0,0])), ortho=cross(axis,side),rows=[];
    // Tapered cylinder with rounded ends, continuous silhouette and actual surface depth.
    const ring=(center,r,t)=>{const row=[];for(let j=0;j<=N;j++){const radial=add(sc(side,cos[j]),sc(ortho,sin[j]));const n=add(sc(axis,Math.cos(t)),sc(radial,Math.sin(t)));row.push({p:add(center,sc(n,r)),n});}return row;};
    for(let i=0;i<=6;i++)rows.push(ring(p.a,p.ra,Math.PI-i*Math.PI/12));
    for(let i=0;i<=6;i++)rows.push(ring(p.b,p.rb,Math.PI/2-i*Math.PI/12));
    grid(rows,col);
  }
  function build(items,pal){
      offset=0;
      for(const p of items){
        const hex=(pal?pal.all:MAT[p.c||p.m])[0];if(!palette.has(hex))palette.set(hex,rgb(hex));const col=palette.get(hex);
        if(p.k==='ball')sphere(p.a,p.r,col);
        else if(p.k==='haircap')sphere(p.a,p.r,col,p.up,p.forward,true);
        else if(p.k==='cap')capsule(p,col);
        else if(p.k==='poly'){const n=p.n||unit(cross(sub(p.pts[1],p.pts[0]),sub(p.pts[2],p.pts[0])));const a=p.pts.map(v=>({p:v,n}));for(let i=1;i<a.length-1;i++)tri(a[0],a[i],a[i+1],col);}
      }
  }
  function software(ctx,cam){
    const W0=ctx.canvas.width,H0=ctx.canvas.height,scale=Math.min(1,480/Math.max(W0,H0)),W=Math.max(2,Math.round(W0*scale)),H=Math.max(2,Math.round(H0*scale));
    if(!cpuCanvas){cpuCanvas=document.createElement('canvas');cpuCtx=cpuCanvas.getContext('2d');}
    if(!image||cpuCanvas.width!==W||cpuCanvas.height!==H){cpuCanvas.width=W;cpuCanvas.height=H;image=cpuCtx.createImageData(W,H);depth=new Float32Array(W*H);}
    const pixels=image.data;pixels.fill(0);depth.fill(0);
    const f=cam.f,r=cam.r,u=cam.u,eye=cam.pos,sx=W/W0,sy=H/H0;
    const project=(i)=>{const dx=arr[i]-eye[0],dy=arr[i+1]-eye[1],dz=arr[i+2]-eye[2];const z=dx*f[0]+dy*f[1]+dz*f[2];if(z<=.05)return null;const inv=1/z;
      const nx=arr[i+3],ny=arr[i+4],nz=arr[i+5],d=Math.max(0,(-.4*nx+.85*ny+.65*nz)/1.142),v=Math.max(0,-(nx*dx+ny*dy+nz*dz)/Math.hypot(dx,dy,dz));const q=clamp((v-.03)/.31,0,1),light=(.78+.24*d)*(.64+.36*q*q*(3-2*q));
      return [sx*(cam.cx+cam.focal*(dx*r[0]+dy*r[1]+dz*r[2])*inv),sy*(cam.cy-cam.focal*(dx*u[0]+dy*u[1]+dz*u[2])*inv),inv,arr[i+6]*light*255,arr[i+7]*light*255,arr[i+8]*light*255];};
    for(let i=0;i<offset;i+=27){const a=project(i),b=project(i+9),c=project(i+18);if(!a||!b||!c)continue;
      const area=(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);if(Math.abs(area)<1e-6)continue;
      const x0=Math.max(0,Math.floor(Math.min(a[0],b[0],c[0]))),x1=Math.min(W-1,Math.ceil(Math.max(a[0],b[0],c[0]))),y0=Math.max(0,Math.floor(Math.min(a[1],b[1],c[1]))),y1=Math.min(H-1,Math.ceil(Math.max(a[1],b[1],c[1])));
      for(let y=y0;y<=y1;y++)for(let x=x0;x<=x1;x++){const px=x+.5-a[0],py=y+.5-a[1],wb=(px*(c[1]-a[1])-py*(c[0]-a[0]))/area,wc=((b[0]-a[0])*py-(b[1]-a[1])*px)/area,wa=1-wb-wc;if(wa<0||wb<0||wc<0)continue;
        const z=wa*a[2]+wb*b[2]+wc*c[2],k=y*W+x;if(z<=depth[k])continue;depth[k]=z;const j=k*4;for(let ch=0;ch<3;ch++)pixels[j+ch]=Math.min(255,(wa*a[2]*a[3+ch]+wb*b[2]*b[3+ch]+wc*c[2]*c[3+ch])/z);pixels[j+3]=255;
      }
    }
    cpuCtx.putImageData(image,0,0);ctx.drawImage(cpuCanvas,0,0,W0,H0);return 'software-depth';
  }
  function paint(ctx,items,cam,pal){
    build(items,pal);
    if(failed)return software(ctx,cam);
    try{
      if(!gl)init();if(gl.isContextLost())return software(ctx,cam);
      const W=ctx.canvas.width,H=ctx.canvas.height;
      if(canvas.width!==W)canvas.width=W;if(canvas.height!==H)canvas.height=H;
      gl.viewport(0,0,W,H);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);gl.useProgram(program);
      gl.bindBuffer(gl.ARRAY_BUFFER,buffer);gl.bufferData(gl.ARRAY_BUFFER,arr.subarray(0,offset),gl.DYNAMIC_DRAW);
      for(const [n,i] of [['aPos',0],['aNormal',1],['aColor',2]]){gl.enableVertexAttribArray(locations[n]);gl.vertexAttribPointer(locations[n],3,gl.FLOAT,false,36,i*12);}
      gl.uniform3fv(locations.uEye,cam.pos);gl.uniform3fv(locations.uRight,cam.r);gl.uniform3fv(locations.uUp,cam.u);gl.uniform3fv(locations.uForward,cam.f);
      gl.uniform4f(locations.uProjection,2*cam.focal/W,2*cam.focal/H,2*cam.cx/W-1,1-2*cam.cy/H);
      gl.drawArrays(gl.TRIANGLES,0,offset/9);ctx.drawImage(canvas,0,0,W,H);return 'webgl-depth';
    }catch(e){failed=true;console.warn('WebGL unavailable; using software depth renderer:',e);return software(ctx,cam);}
  }
  return {paint};
})();
function drawItems(ctx,items,proj,cam,lw,pal){
  document.documentElement.dataset.renderer=depthRenderer.paint(ctx,items,cam,pal);
}
'''

def once_depth(h,a,b):
    if h.count(a)!=1:raise ValueError(f'Expected one marker, got {h.count(a)}: {a[:80]}')
    return h.replace(a,b,1)

def patch_depth(h):
    if 'Teaching viewer v0.3' not in h: raise ValueError('Expected v0.3 HTML; use upgrade_teaching_view_v03.py first')
    h=once_depth(h,'function drawItems(ctx, items, proj, cam, lw, pal) {',DEPTH_JS+'\nfunction drawItemsFallback(ctx, items, proj, cam, lw, pal) {')
    h=once_depth(h,"ball(add(add(J.head, sc(J.hu, .02)), sc(J.hf, -.022)), B.headR * .985, 'hair', 'hair');", "P.push({k:'haircap',a:J.head,r:B.headR+.004,up:J.hu,forward:J.hf,c:'hair',tag:'hair'});")
    h=once_depth(h,"hair: ['#D6D1CA', '#EEEBE6', '#A49D94']", "hair: ['#81766C', '#A79B90', '#514942']")
    # Move facial landmarks onto spherical surface; keep ear/nose structure, no floating paint.
    h=once_depth(h,"at(sign*.038,.023,.096),.008", "at(sign*.038,.023,.096),.006")
    h=once_depth(h,"at(-.024,-.049,.088),at(.024,-.049,.088)", "at(-.021,-.049,.094),at(.021,-.049,.094)")
    h=once_depth(h,"at(0,-.018,.129),.019,.013", "at(0,-.018,.120),.016,.012")
    h=once_depth(h,"cam.az += (goal.az - cam.az) * ease;", "cam.az += Math.atan2(Math.sin(goal.az-cam.az),Math.cos(goal.az-cam.az)) * ease;")
    # Limit drawing to ~30 fps; keep motion clock & input handling independent.
    h=once_depth(h,"let last = performance.now();", "let last = performance.now(), lastRender = -Infinity;")
    h=once_depth(h,"  draw();\n}\n\n", "  if(now-lastRender>=30){lastRender=now;draw();}\n}\n\n")
    return h


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('preview', type=Path, nargs='?', default=Path('deskbreak-preview-v02'))
    ap.add_argument('--out', type=Path, default=Path('deskbreak-preview-v04'))
    args=ap.parse_args()
    src=args.preview.resolve(); out=args.out.resolve()
    if src==out or out.is_relative_to(src) or src.is_relative_to(out):
        ap.error('Choose a separate output directory')
    files=['index.html','motions.json','import-report.json','SOURCE_COMMIT.txt','LICENSE-DESK-BREAK.txt']
    for f in files:
        if not (src/f).is_file(): ap.error('Missing '+str(src/f))
    if out.exists() and any(out.iterdir()): ap.error('Output is not empty; choose --out with a new directory')
    h=(src/'index.html').read_text(encoding='utf-8')
    try:
        if 'const depthRenderer = ' in h: raise ValueError('Input already contains v0.4 renderer')
        if 'Teaching viewer v0.3' not in h:
            h=patch_teaching(h)
            print('Applied v0.3 teaching enhancements')
        h=patch_depth(h)
    except ValueError as e: ap.error(str(e))
    out.mkdir(parents=True,exist_ok=True)
    for f in files[1:]: shutil.copy2(src/f,out/f)
    (out/'index.html').write_text(h,encoding='utf-8')
    print('Depth-tested teaching viewer v0.4:',out/'index.html')
    print('HTML:',len(h.encode()),'bytes; motion data unchanged.')
if __name__=='__main__': main()
