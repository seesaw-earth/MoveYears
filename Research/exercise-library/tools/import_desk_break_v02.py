#!/usr/bin/env python3
"""Desk Break -> existing MoveYears offline preview. Python standard library only.
Run from open-motion-library. No source files or Git history are modified.
"""
import argparse, copy, json, math, re, subprocess
from pathlib import Path

URL='https://github.com/shlomorsh/desk-break'
R=math.pi/180
# Reviewed names and priority, not clinical clearance. First ten keep the v0.1 mapping.
NAMES={
'neck-rotation':'颈部转动','neck-nod':'颈部屈伸','front-raise':'前平举','lateral-raise':'侧平举','biceps-curl':'屈肘',
'chair-neck-turn':'坐姿颈部转动','chair-neck-nod':'坐姿颈部屈伸','chair-front-raise':'坐姿前平举','chair-lateral-raise':'坐姿侧平举','chair-biceps-curl':'坐姿屈肘',
'chair-neck-tilt':'坐姿颈部侧倾','chair-chin-tuck':'坐姿收下巴','chair-shoulder-shrugs':'坐姿耸肩','chair-shoulder-rolls':'坐姿绕肩','chair-scapular-squeeze':'坐姿肩胛后缩','chair-w-squeeze':'坐姿 W 形肩胛练习','chair-arm-circles':'坐姿手臂绕圈','chair-hands-to-shoulders':'坐姿手触肩','chair-breathing-arms':'坐姿呼吸配合手臂','chair-overhead-reach':'坐姿交替上举','chair-shoulder-press':'坐姿肩上推举','chair-rowing':'坐姿划船','chair-cat-cow':'坐姿猫牛式','chair-hip-hinge':'坐姿髋部折叠','chair-back-extension':'坐姿背部伸展','chair-torso-circles':'坐姿躯干绕圈','chair-side-bend':'坐姿侧弯','chair-twist':'坐姿躯干旋转','chair-reach-across':'坐姿交叉伸手','chair-punches':'坐姿向前伸拳','chair-overhead-punches':'坐姿向上伸拳','chair-reach-up-stretch':'坐姿向上伸展','chair-upper-back-stretch':'坐姿上背伸展',
'neck-side-tilt':'颈部侧倾','chin-tuck':'收下巴','neck-half-circle':'颈部半圆运动','levator-stretch':'肩胛提肌伸展','shoulder-shrugs':'耸肩','shoulder-rolls-back':'向后绕肩','shoulder-rolls-forward':'向前绕肩','scapular-squeeze':'肩胛后缩','arm-circles-small':'小幅手臂绕圈','y-raise':'Y 形上举','t-raise':'T 形平举','w-squeeze':'W 形肩胛练习','goalpost-rotation':'球门式肩旋转','standing-snow-angel':'站姿雪天使','external-rotation':'肩外旋','overhead-reach':'交替向上伸手','arms-back-chest-stretch':'展胸伸展','pull-aparts':'双臂展开','protraction-retraction':'肩胛前伸后缩','alternating-reach-forward':'交替向前伸手','punches':'向前伸拳','overhead-punches':'向上伸拳','open-close-swings':'手臂开合','sword-draw':'斜向伸手','hands-to-shoulders':'手触肩再伸展','elbow-circles':'肘部绕圈',
'standing-side-bend-reach':'站姿侧弯伸手','torso-circles':'站姿躯干绕圈','seated-cat-cow':'坐姿猫牛式（背部类）','seated-spinal-twist':'坐姿脊柱旋转','seated-side-bend':'坐姿侧弯（背部类）','seated-back-extension':'坐姿胸椎伸展','seated-side-reach-down':'坐姿向侧下方伸手'}
LEGACY=set(list(NAMES)[:10])
CATS=('neck-shoulders-arms','chair','back-spine')
FIELDS={'spine','neck','neck.pos','arm','armL','armR','elbow','elbowL','elbowR','arm.pos','armL.pos','armR.pos','hold','leg','legL','legR','knee','kneeL','kneeR'}

def number(v): return isinstance(v,(int,float)) and not isinstance(v,bool) and math.isfinite(v)
def vec(v):
    if not isinstance(v,list) or len(v)!=3 or not all(number(x) for x in v): raise ValueError('invalid vector')
    return list(v)
def sided(k,b,s,default,offset=False):
    tail='.pos' if offset else ''
    v=vec(k.get(b+s+tail,k.get(b+tail,default)))
    if s=='R': v=([-v[0],v[1],v[2]] if offset else [v[0],-v[1],-v[2]])
    return v

def check_key(k,seated):
    if not isinstance(k,dict) or set(k)-FIELDS: raise ValueError('unsupported key fields: '+', '.join(sorted(set(k)-FIELDS)))
    for name,v in k.items():
        if name=='hold':
            if not number(v) or not 0<=v<=60: raise ValueError('invalid hold')
        else:
            v=vec(v)
            if name.endswith('.pos') and max(map(abs,v))>.2: raise ValueError('large local translation')
            if not name.endswith('.pos') and max(map(abs,v))>180: raise ValueError('rotation outside supported range')
    for s in 'LR':
        l=k.get('leg'+s,k.get('leg')); n=k.get('knee'+s,k.get('knee'))
        if seated:
            if not (l and n and abs(l[0]+90)<=5 and l[1]==0 and abs(l[2]-4)<=3 and abs(n[0]-90)<=5 and n[1]==n[2]==0): raise ValueError('non-neutral seated lower body')
        elif l is not None or n is not None: raise ValueError('moving lower body')

def pose_for(k,base,legacy):
    p=copy.deepcopy(base); p['lean']=0.; p['head']={'pitch':0.,'yaw':0.}
    for s in 'LR':
        p['arms'][s]={'flex':0.,'abd':.1,'elbow':.1}
    if legacy:
        for s in 'LR':
            x,y,z=k.get('arm'+s,k.get('arm',[0,0,6])); e,ey,ez=k.get('elbow'+s,k.get('elbow',[-6,0,0]))
            if not (y==ey==ez==0 and -90<=x<=0 and 0<=z<90 and -145<=e<=0): raise ValueError('legacy mapping changed upstream')
            p['arms'][s]={'flex':-x*R,'abd':z*R,'elbow':-e*R}
        x,y,z=k.get('neck',[0,0,0]);
        if z!=0: raise ValueError('legacy neck roll unsupported')
        p['head']={'pitch':x*R,'yaw':y*R}
    else:
        d={'spine':vec(k.get('spine',[0,0,0])),'neck':vec(k.get('neck',[0,0,0])),'neckPos':vec(k.get('neck.pos',[0,0,0]))}
        for s in 'LR':
            d['arm'+s]=sided(k,'arm',s,[0,0,6]); d['elbow'+s]=sided(k,'elbow',s,[-6,0,0]); d['shoulder'+s]=sided(k,'arm',s,[0,0,0],True)
        p['db']=d
    return p

def convert(ex,cat,bases,revision):
    id=ex['id']; seated=bool(ex.get('seated')); legacy=id in LEGACY
    if ex.get('once'): raise ValueError('one-shot animation')
    beat=ex['beat']; keys=ex['keys']
    if not number(beat) or not 0<beat<=60 or not isinstance(keys,list) or len(keys)<2: raise ValueError('invalid timing or keys')
    frames=[]; t=0
    for k in keys:
        check_key(k,seated); p=pose_for(k,bases[seated],legacy); frames.append((t,p))
        hold=k.get('hold',0)
        if hold: t+=hold; frames.append((t,copy.deepcopy(p)))
        t+=beat
    frames.append((t,copy.deepcopy(frames[0][1])))
    if all(p==frames[0][1] for _,p in frames): raise ValueError('no visible motion')
    en=ex['en']; zh=NAMES[id]; category='neck' if ('neck' in id or 'chin' in id or id=='levator-stretch') else 'trunk' if any(w in id for w in ('twist','bend','cat-cow','hinge','extension','torso','back-stretch','spinal')) else 'upper-body'
    return {'id':'deskbreak_'+id.replace('-','_'),'name':{'en':en,'zh':zh},'category':category,'mode':'seated' if seated else 'standing','equipment':['chair'] if seated else [],'duration_s':t,'interpolation':'linear' if ex.get('linear') else 'smooth',
        'description':{'en':en+' — retargeted illustration for review.','zh':zh+'：转换动画，仅供审核。'},'cue':{'en':'Not a workout prescription. Range, contact and suitability are unvalidated.','zh':'不是训练处方；幅度、接触及适用性尚未验证。'},
        'keyframes':[{'phase':a/t,'pose':p} for a,p in frames],'review_status':'retargeted_prototype_not_clinically_validated','provenance':{'source':URL,'revision':revision,'source_id':id,'source_category':cat,'license':'MIT','author':'Shlomy Reshef','method':'v0.1 restricted mapping' if legacy else 'upper-body YZX FK; fixed lower body; no Blender contact bake'}}

# Source X points left, Y up, Z forward. Y then Z then X extrinsic rotations.
# Anatomical right-side values were mirrored in Python. No new external assets.
FK=r'''
function dbRotate(v,a) {
  v=rot(v,[0,1,0],a[1]*Math.PI/180);
  v=rot(v,[0,0,1],a[2]*Math.PI/180);
  return rot(v,[1,0,0],a[0]*Math.PI/180);
}
function makeDeskBody(s) {
  const J=makeBody({...s,db:null}), d=s.db;
  const T=v=>dbRotate(v,d.spine);
  const H=v=>T(dbRotate(v,d.neck));
  J.up=T([0,1,0]); J.tf=T([0,0,1]); J.tr=T([-1,0,0]);
  J.neck=add(s.p,T([0,B.torso,0]));
  J.hu=H([0,1,0]); J.hf=H([0,0,1]);
  const headBase=add(J.neck,T(d.neckPos));
  J.head=add(headBase,sc(J.hu,B.neck+B.headR*.92));
  for (const S of ['L','R']) {
    const sg=S==='L'?1:-1;
    const A=v=>T(dbRotate(v,d['arm'+S]));
    const E=v=>A(dbRotate(v,d['elbow'+S]));
    J['sh'+S]=add(s.p,T(add([sg*B.shHalf,B.torso-B.shDrop,0],d['shoulder'+S])));
    J['el'+S]=add(J['sh'+S],A([0,-B.upper,0]));
    J['wr'+S]=add(J['el'+S],E([0,-B.fore,0]));
    J['fdir'+S]=E([0,-1,0]); J['hand'+S]=add(J['wr'+S],sc(J['fdir'+S],.055));
  }
  return J;
}
'''
GALLERY=r'''
function renderPicker() {
  const box=$('#picker'), query=$('#db-search'), filter=$('#db-filter'), chooser=$('#db-choose');
  const labels=lang==='zh'?['全部','坐姿','站姿','颈部','上肢','躯干']:['All','Seated','Standing','Neck','Upper body','Trunk'];
  const vals=['all','seated','standing','neck','upper-body','trunk'];
  const current=filter.value||'all'; filter.replaceChildren(...vals.map((v,i)=>new Option(labels[i],v))); filter.value=current;
  query.placeholder=lang==='zh'?'搜索动作 / English':'Search exercises / 中文'; query.setAttribute('aria-label',query.placeholder);
  filter.setAttribute('aria-label',lang==='zh'?'筛选分类':'Filter category'); chooser.setAttribute('aria-label',lang==='zh'?'选择动作':'Choose exercise');
  const q=query.value.trim().toLowerCase();
  const entries=EXERCISE_LIBRARY.exercises.map((e,i)=>({e,i})).filter(({e})=>(current==='all'||e.mode===current||e.category===current)&&[e.id,e.name.en,e.name.zh].join(' ').toLowerCase().includes(q));
  chooser.replaceChildren(new Option(lang==='zh'?'选择动作…':'Choose exercise…',''),...entries.map(({e,i})=>new Option(L(e.name),String(i))));
  chooser.value=entries.some(({i})=>i===state.task)?String(state.task):'';
  $('#db-count').textContent=`${entries.length} / ${TASKS.length}`;
  box.replaceChildren();
  for(const {e,i} of entries) {
    const b=document.createElement('button'); b.type='button'; b.textContent=L(e.name); b.dataset.index=i;
    b.setAttribute('aria-pressed',String(i===state.task)); b.addEventListener('click',()=>selectTask(i)); box.append(b);
  }
}
$('#db-search').addEventListener('input',renderPicker);
$('#db-filter').addEventListener('change',renderPicker);
$('#db-choose').addEventListener('change',()=>{const v=$('#db-choose').value;if(v!=='')selectTask(Number(v));});
'''

def replace_once(s,old,new):
    if s.count(old)!=1: raise ValueError('Template changed or marker missing: '+old[:80])
    return s.replace(old,new,1)

def build_html(html,library,license_text):
    payload=json.dumps(library,ensure_ascii=False,separators=(',',':')).replace('</','<\\/')
    html,n=re.subn(r'^const EXERCISE_LIBRARY = .*?;\s*$',lambda _:f'const EXERCISE_LIBRARY = {payload};',html,count=1,flags=re.M)
    if n!=1: raise ValueError('Existing embedded data not found')
    html=replace_once(html,'function makeBody(s) {',FK+'\nfunction makeBody(s) {\n  if(s.db) return makeDeskBody(s);')
    html=replace_once(html,'smooth((t-f[i-1].phase)/(f[i].phase-f[i-1].phase))',"(e.interpolation==='linear' ? x=>x : smooth)((t-f[i-1].phase)/(f[i].phase-f[i-1].phase))")
    html=replace_once(html,'  <nav class="picker" id="picker" aria-label="Tests"></nav>','''  <div class="db-gallery"><input id="db-search" type="search" autocomplete="off"><select id="db-filter"></select><span id="db-count" aria-live="polite"></span><select id="db-choose"></select></div>
  <nav class="picker" id="picker" aria-label="Exercises"></nav>''')
    html=replace_once(html,'</style>','''  .db-gallery{display:grid;grid-template-columns:1fr auto auto;gap:6px;padding:4px 20px 8px;align-items:center}.db-gallery input,.db-gallery select{font:inherit;color:var(--ink);background:var(--card);border:1px solid var(--line);border-radius:9px;padding:6px;min-width:0}.db-gallery #db-choose{grid-column:1/-1;width:100%}.db-gallery #db-count{font-size:12px;color:var(--ink-2);white-space:nowrap}
</style>''')
    html,n=re.subn(r'function renderPicker\(\) \{.*?\n\}\n\nfunction fillList',lambda _:GALLERY+'\nfunction fillList',html,count=1,flags=re.S)
    if n!=1: raise ValueError('Picker marker missing')
    html=replace_once(html,"$('#picker').children[i]","$('#picker').querySelector('[data-index=\"'+i+'\"]')")
    html=html.replace("src:'Original procedural prototype / clinical review pending'","src:'Adapted from Desk Break (MIT) / clinical review pending'")
    html=html.replace("T2('固定台面、干燥地面、足够的空间。','Fixed counter, dry floor and clear space.')","T2('仅供动作审核。','For motion review only.')")
    html=html.replace('<div class="brand">MoveYears</div>','<div class="brand">OpenMotionLibrary</div>')
    html=html.replace('<head>','<head>\n<!-- Desk Break data attribution:\n'+license_text.replace('--','- -')+'\n-->')
    return html

def main():
    ap=argparse.ArgumentParser(description=__doc__); ap.add_argument('desk_break',type=Path); ap.add_argument('--base',type=Path,default=Path('.')); ap.add_argument('--out',type=Path,default=Path('deskbreak-preview-v02')); ap.add_argument('--limit',type=int,default=50); a=ap.parse_args()
    if a.limit<10: ap.error('--limit must be at least 10 to retain original candidates')
    src=a.desk_break.resolve(); base=a.base.resolve(); out=a.out.resolve()
    if out in (base,base/'docs',base/'data',base/'deskbreak-preview') or out.is_relative_to(src): ap.error('Use a separate v0.2 preview directory')
    original=json.loads((base/'data/motions.json').read_text()); html=(base/'docs/index.html').read_text()
    indexed={e['id']:e for e in original['exercises']}; bases={True:indexed['seated_knee_extension']['keyframes'][0]['pose'],False:indexed['supported_heel_raise']['keyframes'][0]['pose']}
    revision=subprocess.check_output(['git','-C',str(src),'rev-parse','HEAD'],text=True).strip()
    if subprocess.check_output(['git','-C',str(src),'status','--porcelain','--','library/exercises','LICENSE'],text=True).strip(): raise SystemExit('Source data or license modified; use a clean checkout.')
    license_text=(src/'LICENSE').read_text();
    if 'MIT License' not in license_text or 'Shlomy Reshef' not in license_text: raise SystemExit('Review upstream license first.')
    raw={}; report=[]; converted=[]
    for path in sorted((src/'library/exercises').glob('*.json')):
        obj=json.loads(path.read_text()); cat=obj['category']['id']
        for e in obj['exercises']:
            if e['id'] in raw: raise ValueError('Duplicate source ID '+e['id'])
            raw[e['id']]=(cat,e)
    for id in NAMES:
        if id not in raw: report.append({'id':id,'status':'missing','reason':'Not found in checkout'}); continue
        cat,e=raw[id]
        try:
            if cat not in CATS: raise ValueError('outside supported categories')
            motion=convert(e,cat,bases,revision)
            if len(converted)>=a.limit: report.append({'id':id,'status':'deferred','reason':'Preview limit'}); continue
            converted.append(motion); report.append({'id':id,'status':'converted','reason':''})
        except (ValueError,KeyError,TypeError) as err: report.append({'id':id,'status':'skipped','reason':str(err)})
    for id,(cat,e) in raw.items():
        if id not in NAMES: report.append({'id':id,'status':'deferred','reason':'Outside selected upper-body review list'})
    missing=LEGACY-{e['provenance']['source_id'] for e in converted}
    if missing: raise SystemExit('Prior candidates missing or failed: '+', '.join(sorted(missing)))
    library={**original,'purpose':'Desk Break retargeting prototypes; not validated exercise prescriptions. db pose fields require v0.2 viewer.','exercises':converted}
    for e in converted:
        f=e['keyframes']; assert f[0]['phase']==0 and f[-1]['phase']==1 and f[0]['pose']==f[-1]['pose'] and all(x['phase']<y['phase'] for x,y in zip(f,f[1:]))
    html=build_html(html,library,license_text)
    out.mkdir(parents=True,exist_ok=True)
    (out/'motions.json').write_text(json.dumps(library,ensure_ascii=False,indent=2,allow_nan=False)+'\n')
    (out/'index.html').write_text(html); (out/'LICENSE-DESK-BREAK.txt').write_text(license_text)
    (out/'import-report.json').write_text(json.dumps({'source':URL,'revision':revision,'source_count':len(raw),'converted_count':len(converted),'entries':report},ensure_ascii=False,indent=2)+'\n')
    (out/'SOURCE_COMMIT.txt').write_text(revision+'\n')
    print(f'Converted {len(converted)} of {len(raw)} source motions from {revision[:12]} (target {a.limit}).')
    print(f'JSON {(out/"motions.json").stat().st_size:,} bytes; HTML {(out/"index.html").stat().st_size:,} bytes')
    print('Preview:',out/'index.html'); print('Review report:',out/'import-report.json')
if __name__=='__main__': main()
