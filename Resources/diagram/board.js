/* กระดานวาดไดอะแกรม (#board) ใช้ไลบรารี Excalidraw 0.17.6 (MIT) โหลดเมื่อเปิดหน้านี้เท่านั้น
   เก็บใน db: boards/<id> = {name,bg,els|z,rev,at}  els ตัดค่าเริ่มต้นออก, z = gzip+base64 เมื่อกระดานใหญ่ */
(function(){
const g=id=>document.getElementById(id),CDN="https://cdn.jsdelivr.net/npm/";
const LIBS=[["react@18.2.0/umd/react.production.min.js","sha384-tMH8h3BGESGckSAVGZ82T9n90ztNXxvdwvdM6UoR56cYcf+0iGXBliJ29D+wZ/x8"],
 ["react-dom@18.2.0/umd/react-dom.production.min.js","sha384-bm7MnzvK++ykSwVJ2tynSE5TRdN+xL418osEVF2DE/L/gfWHj91J2Sphe582B1Bh"],
 ["@excalidraw/excalidraw@0.17.6/dist/excalidraw.production.min.js","sha384-2RnaDBiRrWXqT5k4HtP4X4gh/ukRFg9zn1Sjt+JeYQOUWSYYnN1tKE4FL9QA3Wdl"]];
const BG="#fdfbf6",MAX=235000;
const DEF={angle:0,strokeColor:"#1e1e1e",backgroundColor:"transparent",fillStyle:"solid",strokeWidth:2,strokeStyle:"solid",roughness:1,opacity:100,groupIds:[],frameId:null,roundness:null,isDeleted:false,boundElements:null,link:null,locked:false};
const uid=()=>Math.random().toString(36).slice(2,10)+Date.now().toString(36);
const ls={get:k=>{try{return JSON.parse(localStorage.getItem(k))}catch(e){return null}},set:(k,v)=>{try{localStorage.setItem(k,JSON.stringify(v))}catch(e){}},del:k=>{try{localStorage.removeItem(k)}catch(e){}}};
const slim=els=>els.filter(e=>!e.isDeleted&&e.type!=="image"&&!(e.type==="text"&&!e.text)).map(e=>{const o={};
  for(const k in e){if(k==="versionNonce"||k==="updated"||e[k]===undefined||(k in DEF&&JSON.stringify(e[k])===JSON.stringify(DEF[k])))continue;o[k]=e[k]}
  return JSON.parse(JSON.stringify(o,(k,v)=>typeof v==="number"?Math.round(v*100)/100:v))});
const full=els=>JSON.parse(JSON.stringify(els||[])).map(e=>({...JSON.parse(JSON.stringify(DEF)),versionNonce:Math.floor(Math.random()*2**31),updated:1,...e}));
const bytes=o=>new TextEncoder().encode(JSON.stringify(o)).length;
async function zip(els){const b=new Uint8Array(await new Response(new Blob([JSON.stringify(els)]).stream().pipeThrough(new CompressionStream("gzip"))).arrayBuffer());let s="";for(let i=0;i<b.length;i+=8192)s+=String.fromCharCode(...b.subarray(i,i+8192));return btoa(s)}
async function unzip(z){return JSON.parse(await new Response(new Blob([Uint8Array.from(atob(z),c=>c.charCodeAt(0))]).stream().pipeThrough(new DecompressionStream("gzip"))).text())}
const elsOf=async d=>d.z?unzip(d.z):d.els||[];
const merge=(a,b)=>{const m=new Map(a.map(e=>[e.id,e]));b.forEach(e=>{const o=m.get(e.id);if(!o||(e.version||0)>=(o.version||0))m.set(e.id,e)});return [...m.values()]};

/* ไทม์ไลน์ทั้งปี: 1 วัน = 8px ตำแหน่งซ้ายขวาจึงตรงกับวันจริง */
const MON=["ม.ค.","ก.พ.","มี.ค.","เม.ย.","พ.ค.","มิ.ย.","ก.ค.","ส.ค.","ก.ย.","ต.ค.","พ.ย.","ธ.ค."];
function yearBoard(y){
  const D=8,out=[],day=(m,d)=>(Date.UTC(y,m,d)-Date.UTC(y,0,1))/864e5*D,W=day(12,1),H=220,T=100,B=T+H*3;
  const add=o=>{const e={id:uid(),seed:Math.floor(Math.random()*2**31),version:1,...o};out.push(e);return e};
  const text=(x,y0,w,s,size,o)=>add({type:"text",x,y:y0,width:w,height:size*1.25,text:s,originalText:s,fontSize:size,fontFamily:1,textAlign:"left",verticalAlign:"top",containerId:null,lineHeight:1.25,baseline:size,...o});
  const mid=(x,w,y0,s,size,o)=>text(x+w/2-size*s.length*.28,y0,size*s.length*.56,s,size,{textAlign:"center",...o});
  const grid={locked:true,roughness:0,strokeWidth:1,strokeColor:"#b8ad9b"};
  const rect=(x,y0,w,h,o)=>add({type:"rectangle",x,y:y0,width:w,height:h,...o});
  const line=(x,y0,w,h,o)=>add({type:"line",x,y:y0,width:w,height:h,points:[[0,0],[w,h]],lastCommittedPoint:null,startBinding:null,endBinding:null,startArrowhead:null,endArrowhead:null,...grid,...o});
  text(0,-130,640,"ไทม์ไลน์ "+y+" (พ.ศ. "+(y+543)+")",48);
  ["#ffe3dc","#fff0c2","#dcefd9","#d9e6fb"].forEach((c,q)=>{const x=day(q*3,1),w=day(q*3+3,1)-x;rect(x,-44,w,40,{...grid,backgroundColor:c});mid(x,w,-36,"ไตรมาส "+(q+1),20,{locked:true})});
  MON.forEach((m,i)=>{const x=day(i,1),w=day(i+1,1)-x;rect(x,0,w,48,{...grid,backgroundColor:"#ffffff"});mid(x,w,8,m,24,{locked:true});
    [10,20].forEach(d=>text(day(i,d)-8,56,18,String(d),14,{locked:true,strokeColor:"#857b6c"}));line(x,48,0,B-48,{strokeStyle:"dashed"})});
  line(W,48,0,B-48,{strokeStyle:"dashed"});
  for(let i=0;i<4;i++)line(-190,T+H*i,W+190,0);
  ["เรียน","งาน","ส่วนตัว"].forEach((s,i)=>text(-170,T+H*i+H/2-18,130,s,28));
  text(0,B+36,560,"ก๊อปการ์ดไปวางตามเดือน แล้วดับเบิลคลิกเพื่อแก้ข้อความ",20,{strokeColor:"#857b6c"});
  [["เรื่องสำคัญ","#ffc9c0",180],["กำหนดส่ง","#ffe58a",180],["เป้าหมาย","#b9e4b4",180],["งานที่ยาวหลายวัน","#b9d2fb",360]].reduce((x,[s,c,w])=>{
    const r=rect(x,B+80,w,64,{backgroundColor:c,roundness:{type:3}});
    const t=text(x+w/2-s.length*5.6,B+99.5,s.length*11.2,s,20,{textAlign:"center",verticalAlign:"middle",containerId:r.id});r.boundElements=[{type:"text",id:t.id}];return x+w+24},0);
  return out;
}

let L=null,api=null,root=null,store=null,user=null,saver=null,docs=null,cur=null,seen=-1,seenBg="",dirty=false,timer=0,loadNo=0,loading=false,started=false,pumping=false,retry=0,mode="";
const queue=new Map(),mine=new Set(),base={};
const dark=()=>{const t=document.documentElement.dataset.theme;return t?t==="dark":matchMedia("(prefers-color-scheme:dark)").matches};
const say=(t,bad)=>{const s=g("bd-status");s.textContent=t;s.classList.toggle("bad",!!bad)};
const writable=()=>typeof canWrite==="undefined"||canWrite!==false;
function wait(t,again){const w=g("bd-wait");w.hidden=!t;w.textContent=t||"";if(again){const b=document.createElement("button");b.className="btn";b.type="button";b.textContent="ลองใหม่";b.onclick=again;w.append(b)}}
const script=([p,h])=>new Promise((ok,no)=>{const s=document.createElement("script");s.src=CDN+p;s.integrity=h;s.crossOrigin="anonymous";s.onload=ok;s.onerror=()=>{s.remove();no(new Error(p))};document.head.append(s)});
function draw(){
  const R=window.React,X=window.ExcalidrawLib,M=X.MainMenu,E=R.createElement;
  root.render(E(X.Excalidraw,{excalidrawAPI:a=>{api=a},langCode:"th-TH",theme:dark()?"dark":"light",viewModeEnabled:!writable(),onChange:changed,
    initialData:{appState:{viewBackgroundColor:BG,currentItemFontFamily:1}},
    UIOptions:{canvasActions:{export:false,loadScene:false,saveToActiveFile:false,saveAsImage:false,toggleTheme:false},tools:{image:false}}},
    E(M,null,E(M.DefaultItems.ClearCanvas),E(M.DefaultItems.Help),E(M.Separator),E(M.DefaultItems.ChangeCanvasBackground))));
}
function changed(els,st){
  if(loading||!cur||!writable())return;
  const v=L.getSceneVersion(els);if(v===seen&&st.viewBackgroundColor===seenBg)return;
  seen=v;seenBg=st.viewBackgroundColor;dirty=true;say("กำลังบันทึก…");clearTimeout(timer);timer=setTimeout(snap,900);
}
function put(id,p){queue.set(id,p);ls.set("board:"+id,{base:base[id]||null,p});pump()}
function snap(){clearTimeout(timer);if(!dirty||!cur||!api)return;dirty=false;
  put(cur,{name:nameOf(cur),bg:api.getAppState().viewBackgroundColor,els:slim(api.getSceneElements())})}
async function pump(){
  if(pumping)return;pumping=true;clearTimeout(retry);
  while(queue.size){
    const [id,p]=queue.entries().next().value;
    try{
      const rev=uid();let d={name:p.name,bg:p.bg,els:p.els,rev,at:new Date().toISOString()};
      if(bytes(d)>MAX){d.z=await zip(p.els);delete d.els;if(bytes(d)>MAX)throw {code:"big"}}
      if(!queue.has(id))continue;
      mine.add(rev);await store.collection("boards").doc(id).set(d);base[id]=rev;
      if(queue.get(id)===p){queue.delete(id);ls.del("board:"+id)}
    }catch(e){
      const big=e&&e.code==="big",fullDb=e&&e.code==="quota_exceeded";
      say(big?"กระดานนี้ใหญ่เกินไป บันทึกไม่ได้ แยกเป็นกระดานใหม่":fullDb?"พื้นที่เก็บเต็ม บันทึกไม่ได้":"ยังบันทึกไม่ได้ เก็บไว้ในเครื่องนี้ก่อน จะลองใหม่เอง",true);
      if(!big&&!fullDb)retry=setTimeout(pump,15000);
      pumping=false;return;
    }
  }
  pumping=false;if(!dirty)say("บันทึกแล้ว");
}
const nameOf=id=>(queue.get(id)||docs&&docs.get(id)||{}).name||"กระดาน";
function pick(){
  const s=g("bd-pick"),ids=[...new Set([...(docs?docs.keys():[]),...queue.keys()])].sort((a,b)=>nameOf(a).localeCompare(nameOf(b),"th"));
  s.replaceChildren(...ids.map(i=>{const o=new Option(nameOf(i),i);o.selected=i===cur;return o}));
  ["bd-pick","bd-ren","bd-del"].forEach(i=>g(i).hidden=!ids.length);g("bd-img").hidden=!ids.length||!saver;return ids;
}
async function show(id,keep){
  const no=++loadNo,p=queue.get(id),d=docs.get(id);
  try{
    const els=p?p.els:d?await elsOf(d):[];if(no!==loadNo)return;
    loading=true;cur=id;ls.set("boardLast",id);if(d&&!p)base[id]=d.rev;
    const bg=(p||d||{}).bg||BG,scene=L.restoreElements(full(els),null,{refreshDimensions:false,repairBindings:true});
    api.updateScene({elements:scene,appState:{viewBackgroundColor:bg,selectedElementIds:{},editingGroupId:null},commitToHistory:false});
    if(!keep){api.history.clear();setTimeout(()=>{if(no!==loadNo)return;api.refresh();if(scene.length)api.scrollToContent(scene,{fitToViewport:true,viewportZoomFactor:.92});if(!mode)document.querySelector("#bd-canvas .excalidraw")?.focus({preventScroll:true})},120)}
    seen=L.getSceneVersion(api.getSceneElementsIncludingDeleted());seenBg=bg;dirty=false;
    wait("");pick();setTimeout(()=>{if(no===loadNo)loading=false},200);
    if(!queue.has(id))say("บันทึกแล้ว");
  }catch(e){console.error(e);wait("เปิดกระดานนี้ไม่ได้",()=>show(id))}
}
function open(id){if(id===cur)return;snap();form("");show(id)}
async function got(s){
  const first=!docs,old=docs&&docs.get(cur);docs=new Map(s.docs.map(d=>[d.id,d.data()]));
  if(first){
    for(let i=0;i<localStorage.length;i++){const k=localStorage.key(i);if(!k||!k.startsWith("board:"))continue;
      const id=k.slice(6),v=ls.get(k),d=docs.get(id);if(!v||!v.p)continue;
      if(d&&d.rev!==v.base)v.p.els=merge(await elsOf(d),v.p.els);queue.set(id,v.p);if(d)base[id]=d.rev}
    if(queue.size)pump();
  }
  const ids=pick();
  if(!cur||(!docs.has(cur)&&!queue.has(cur)&&!dirty)){
    const l=ls.get("boardLast");
    if(ids.length)return show(ids.includes(l)?l:ids.includes("timeline-2028")?"timeline-2028":ids[0]);
    cur=null;if(s.metadata.fromCache)return;wait("ยังไม่มีกระดาน สร้างอันแรกได้จากแถบด้านบน");say("");if(!mode)form("new");return;
  }
  const d=docs.get(cur);
  if(!d||mine.has(d.rev)||old&&old.rev===d.rev||d.rev===base[cur])return;
  /* แก้มาจากเครื่องอื่น: ถ้าที่นี่มีของค้างให้รวมกัน ไม่ทับกัน */
  if(dirty||queue.has(cur)){const id=cur,here=slim(api.getSceneElements()),there=await elsOf(d);if(id!==cur)return;base[id]=d.rev;dirty=false;clearTimeout(timer);
    put(id,{name:nameOf(id),bg:api.getAppState().viewBackgroundColor,els:merge(there,here)})}
  show(cur,true);
}
function form(m){
  mode=m;const f=g("bd-form");f.hidden=!m;if(!m)return;
  const nw=m==="new",del=m==="del";
  g("bd-kind").hidden=!nw;g("bd-year").hidden=!nw||g("bd-kind").value!=="year";g("bd-name").hidden=del;
  g("bd-ask").textContent=del?"ลบ “"+nameOf(cur)+"” ถาวร กู้คืนไม่ได้":"";
  g("bd-ok").textContent=nw?"สร้าง":del?"ลบเลย":"เปลี่ยนชื่อ";
  g("bd-name").value=nw?"":nameOf(cur);if(!del)g("bd-name").focus();
}
async function submit(e){
  e.preventDefault();const m=mode,name=g("bd-name").value.trim().slice(0,80);
  if(m==="new"){
    const yr=g("bd-kind").value==="year",y=Math.min(2200,Math.max(1900,+g("bd-year").value||2028)),id=uid();snap();
    put(id,{name:name||(yr?"ไทม์ไลน์ "+y:"กระดานใหม่"),bg:BG,els:yr?yearBoard(y):[]});form("");return show(id);
  }
  if(m==="ren"&&name){dirty=true;const id=cur;queue.set(id,{...(queue.get(id)||{}),name});snap();form("");return void pick()}
  if(m==="del"){
    const id=cur;g("bd-ok").disabled=true;clearTimeout(timer);dirty=false;queue.delete(id);
    try{while(pumping)await new Promise(r=>setTimeout(r,50));await store.collection("boards").doc(id).delete();ls.del("board:"+id);docs.delete(id);form("");
      if(cur===id){cur=null;const ids=pick();if(ids.length)show(ids[0]);else{api.updateScene({elements:[]});wait("ยังไม่มีกระดาน สร้างอันแรกได้จากแถบด้านบน");form("new")}}
    }catch(x){say("ลบไม่สำเร็จ ลองใหม่",true)}
    g("bd-ok").disabled=false;
  }
}
async function image(){
  const els=api.getSceneElements();if(!els.length)return say("กระดานว่างอยู่ ยังไม่มีรูปให้บันทึก");
  try{const blob=await L.exportToBlob({elements:els,files:null,mimeType:"image/png",exportPadding:32,appState:{exportBackground:true,viewBackgroundColor:api.getAppState().viewBackgroundColor},
      getDimensions:(w,h)=>{const s=Math.min(2,8000/Math.max(w,h));return{width:w*s,height:h*s,scale:s}}});
    await saver.save({filename:nameOf(cur).replace(/[\\/:*?"<>|]/g,"-")+".png",data:blob});say("บันทึกรูปแล้ว")
  }catch(e){if(!e||e.code!=="declined")say("บันทึกรูปไม่สำเร็จ",true)}
}
async function start(){
  if(started)return;started=true;wait("กำลังเปิดกระดาน…");
  try{
    window.EXCALIDRAW_ASSET_PATH=CDN+"@excalidraw/excalidraw@0.17.6/dist/";
    const c=window.claude;
    if(!window.React)await script(LIBS[0]);if(!window.ReactDOM)await script(LIBS[1]);if(!window.ExcalidrawLib)await script(LIBS[2]);
    L=window.ExcalidrawLib;
    [store,saver]=await Promise.all(["db","downloads"].map(n=>c?c.use(n).catch(()=>null):null));
    await Promise.race([Promise.all([document.fonts.load("20px Virgil","กขab"),document.fonts.load("20px Virgil","a")]),new Promise(r=>setTimeout(r,3000))]).catch(()=>{});
    if(!root)root=ReactDOM.createRoot(g("bd-canvas"));draw();
    for(let i=0;i<200&&!api;i++)await new Promise(r=>setTimeout(r,50));
    if(!api)throw new Error("no api");
  }catch(e){console.error(e);started=false;return wait("เปิดตัววาดไม่ได้ เช็กอินเทอร์เน็ต",start)}
  if(!store)return wait("ต่อฐานข้อมูลไม่ได้ จึงบันทึกกระดานไม่ได้");
  const slow=setTimeout(()=>{if(!docs)wait("ยังโหลดกระดานไม่ได้ กำลังลองต่อ…")},10000);
  store.collection("boards").onSnapshot(s=>{clearTimeout(slow);got(s)},()=>{clearTimeout(slow);say("ต่อฐานข้อมูลหลุด ปิดแล้วเปิดหน้านี้ใหม่",true)});
  const re=()=>draw();matchMedia("(prefers-color-scheme:dark)").addEventListener("change",re);new MutationObserver(re).observe(document.documentElement,{attributes:true,attributeFilter:["data-theme"]});
}
g("bd-pick").onchange=e=>open(e.target.value);
g("bd-new").onclick=()=>form(mode==="new"?"":"new");g("bd-ren").onclick=()=>form(mode==="ren"?"":"ren");g("bd-del").onclick=()=>form(mode==="del"?"":"del");
g("bd-no").onclick=()=>form("");g("bd-kind").onchange=()=>{g("bd-year").hidden=g("bd-kind").value!=="year"};g("bd-form").onsubmit=submit;g("bd-img").onclick=image;
addEventListener("pagehide",snap);document.addEventListener("visibilitychange",()=>{if(document.hidden)snap()});
window.boardView=on=>{document.documentElement.classList.toggle("bd-on",on);if(on){start();if(api)setTimeout(()=>api.refresh(),0)}else snap()};
window.yearBoard=yearBoard;
if(!g("view-board").hidden)boardView(true);
})();
