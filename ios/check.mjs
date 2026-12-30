// Differential performance and regression tests. No JS package dependencies.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
const root = fileURLToPath(new URL('../', import.meta.url));
const base = '791256d493a0b40a3f3dea04e787083a612f6a06';
function read(file, original) {
  if (!original) return fs.readFileSync(path.join(root, file),'utf8');
  if (process.env.FOLIO_BASE) return fs.readFileSync(path.join(process.env.FOLIO_BASE, file),'utf8');
  return execFileSync('git',['show',base+':'+file],{cwd:root,encoding:'utf8'});
}
const harness = (original) => {
  const source = name => read('js/'+ name +'.js',original).replace(/^import .*;$/gm,'').replace(/^export /gm,'');
  const textbook = source('textbook');
  const ui = source('ui-panel');
  const code = [
    source('anim'), source('arrange'),
    textbook.slice(textbook.indexOf('class Places'),textbook.indexOf('async function carry')),
    source('shelf'), ui.slice(ui.includes('const titleOrder') ? ui.indexOf('const titleOrder') : ui.indexOf('const byTitle'),ui.indexOf('const read =')),
  ].join('\n');
  return '(()=>{\n'+code+'\nreturn { Places, layout, Shelf, byTitle };})()';
};
function compare(A, B) {
  const eq = (a,b,msg) => { if (JSON.stringify(a)!==JSON.stringify(b)) throw Error('Mismatch: '+msg); };
  const results = [];
  let consume = 0;
  function measure(name, fn, loops) {
    for(const api of [A,B]) for(let i=0;i<3;i++) consume += fn(api);
    const samples = [[],[]];
    for (let k=0;k<9;k++) for (let h=0;h<2;h++) {
      const slot = (h+k)%2, api=[A,B][slot];
      const t = performance.now();
      for (let j=0;j<loops;j++) consume += fn(api);
      samples[slot].push((performance.now()-t)/loops);
    }
    const [before,after] = samples.map(ns=>ns.sort((a,b)=>a-b)[4]);
    results.push({name, beforeMs:+before.toFixed(5), afterMs:+after.toFixed(5), speedup:+(before/after).toFixed(2)});
  }
  let seed = 123456;
  const rnd = n => (seed = (Math.imul(seed,1664525)+1013904223)>>>0) % n;
  for (const rtl of [false,true]) for(const count of [0,1,5,55,200]) {
    const map = {lines:Array(count),places:Int32Array.from({length:count*2},()=>rnd(12))};
    const a=new A.Places(map,rtl),b=new B.Places(map,rtl);
    for(let i=-1;i<=14;i++) for(let j=-1;j<=14;j++) eq(a.page([i,j]),b.page([i,j]),'RTL/tie/unsorted');
  }
  const map = {lines:Array(1800),places:Int32Array.from({length:3600},(_,i)=>i%2?0:i/2)};
  const positions = Array.from({length:240},()=>[rnd(1800),rnd(500)]);
  const before=new A.Places(map,false),after=new B.Places(map,false);
  for(const pos of positions) eq(before.page(pos),after.page(pos),'bookmark position');
  measure('reflow: map 240 bookmarks / 1800 pages',api=>{
    const book = new api.Places(map,false);
    let sum=0;for(const pos of positions) sum+=book.page(pos);return sum;
  },8);
  const makeShelf=n=>Array.from({length:n},(_,i)=>({id:'s'+i,name:'Shelf '+i}));
  const makeBooks=(n,rows)=>Array.from({length:n},(_,id)=>({
    id:String(id),title:['The tree ','银河 ','Étude ','كتاب ','A Boat '][rnd(5)]+rnd(1000),
    author:['Jill Smith','Li, Ming','李白','John van Doe',''][rnd(5)]+rnd(300),
    shelf:id%17?'s'+rnd(rows+2):null,addedAt:rnd(4000),section:id%4?'Shelf / '+rnd(4):'',
    look:{cloth:['#446688','#119966','#aabbcc'][rnd(3)]},pages:100,spread:rnd(50),
  }));
  const shelves=makeShelf(120), books=makeBooks(2400,shelves.length);
  for(const order of ['added','manual','title','author','colour','recent','size','marked','progress'])
    for(const group of ['shelves','none','author','letter','status']) for(const reverse of [true,false]){
      const opts={group,order,reverse,shelves};
      eq(A.layout(books,opts),B.layout(books,opts),order+group);
    }
  eq(books.slice().sort(A.byTitle),books.slice().sort(B.byTitle),'shelf editor titles');
  measure('shelf grouping: 2400 books / 120 shelves',api=>api.layout(books,{group:'shelves',shelves}).rows.length,5);
  measure('author sort: 2400 books',api=>api.layout(books,{order:'author'}).rows[0].metas.length,1);
  measure('shelf editor title sort: 240 books',api=>books.slice(0,240).sort(api.byTitle).length,2);
  // Real update methods with inert renderer objects. Never count this as a GPU/frame-rate test.
  function scene(api,count) {
    const s = Object.create(api.Shelf.prototype);
    const entries=Array.from({length:count},(_,i)=>({
      d:{closedW:12,T:1+i%4,Hc:20},meta:{id:i,rtl:i%4===1},look:{cloth:'#223344'},model:{},
      slot:{position:{set(x,y,z){Object.assign(this,{x,y,z});}},rotation:{}},
      yaw:i?Math.PI/2:0,yawV:{v:0},coverState:'ready'
    }));
    const h=entries[0];
    const row={entries,selected:0,p:0,pTarget:0,pv:{v:0}};
    const stage={lay(list){this.last=list;},stand(){}};
    const app={width:1024,height:768,camera:{fov:40},cameraBase:{z:50},stage,reader:{isOpen:true,entry:h},lamps:{boxes:()=>[{x:0,z:0,y1:app.candle||1}]}};
    Object.assign(s,{app,r:0,rowPos:0,pWas:0,rowWas:0,rowV:{v:0},rows:[row],all:new Map(entries.map(e=>[e.meta.id,e])),openGap:1,openGapWidth:8,hiddenEntry:h,
      buildModel(e){e.model={};},dropModel(e){e.model=null;},ensureCover(e){e.coverState='ready';},releaseCover(e){e.coverState='none';}
    });
    return s;
  }
  const a=scene(A,500),b=scene(B,500);
  const state=s=>[s.boxSum,s.app.stage.last,s.entries.map(e=>[e.x,e.z,e.yaw,e.slot.visible,!!e.model,e.coverState])];
  for(let i=0;i<100;i++) {
    for(const s of [a,b]){
      s.app.candle = 1 + i*.012;
      if(i===5)s.openGapWidth=13;
      if(i===10)s.app.width=812;
      if(i===15)s.openGap=.8;
      if(i===19)s.openGap=1;
      if(i===25){s.app.reader.isOpen=false;s.hiddenEntry=null;s.openGap=0;s.pTarget=20;}
      s.update(1/60);
    }
    eq(state(a),state(b),'lighting, gap, resize, close and fling '+i);
  }
  for(const count of [30,500]) {
    const scenes=[scene(A,count),scene(B,count)];
    for(const s of scenes)for(let i=0;i<4;i++)s.update(1/60);
    if(!scenes[1].readingLayout)throw Error('Shelf did not settle');
    measure('100 stationary background shelf updates: '+count+' books',api=>{
      const s=scenes[api===A?0:1];
      for(let i=0;i<100;i++) s.update(1/60);
      return s.entries.length;
    },3);
  }
  return JSON.stringify({results,consume});
}
const program = `
const THREE={Color:class {set(){return this} multiplyScalar(){return this}}};
const SHELF_SCALE=.8;
const readTo=m=>m.spread*2;
const hexToRgb=s=>s.slice(1).match(/../g).map(x=>parseInt(x,16));
(${compare})(${harness(true)},${harness(false)});
`;
if(process.argv[2]) fs.writeFileSync(process.argv[2],program);
else console.log(eval(program));
