/* ต่อ board.js เข้ากับไฟล์ในเครื่องผ่าน diagram.swift */
Object.defineProperty(window,"EXCALIDRAW_ASSET_PATH",{value:"/lib/",writable:false}); // board.js ตั้งเป็นเว็บ แต่ที่นี่ใช้ไฟล์ในแอป
(()=>{
const ask=m=>webkit.messageHandlers.store.postMessage(m).then(r=>{if(r&&r.error)throw {code:r.error};return r});
const docs=new Map(),heard=[];
const tell=()=>heard.forEach(f=>f({docs:[...docs].map(([id,d])=>({id,data:()=>d})),metadata:{fromCache:false}}));
const db={collection:()=>({
  doc:id=>({
    set:async d=>{await ask({op:"set",id,json:JSON.stringify(d)});docs.set(id,JSON.parse(JSON.stringify(d)));tell()},
    delete:async()=>{await ask({op:"delete",id});docs.delete(id);tell()}}),
  onSnapshot:(f,bad)=>{ask({op:"list"}).then(r=>{
    for(const [id,json] of Object.entries(r.docs))try{docs.set(id,JSON.parse(json))}catch(e){console.error(id,e)}
    if(!docs.size)docs.set("first",{name:"ไดอะแกรม 1",bg:"#fdfbf6",els:[],rev:"first"}); // เปิดครั้งแรกวาดได้เลย
    heard.push(f);tell()}).catch(bad)}})};
const downloads={save:async({filename,data})=>{
  const url=await new Promise((ok,no)=>{const r=new FileReader();r.onload=()=>ok(r.result);r.onerror=no;r.readAsDataURL(data)});
  return ask({op:"image",name:filename,data:url.slice(url.indexOf(",")+1)})}};
window.claude={use:async n=>({db,downloads})[n]||null};
})();
