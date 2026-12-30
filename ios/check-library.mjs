// Run with node ios/check-library.mjs. No real library is opened.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
const root = fileURLToPath(new URL('../',import.meta.url));
const base = '791256d493a0b40a3f3dea04e787083a612f6a06';
function read(file,old) {
  if (!old) return readFileSync(join(root,file),'utf8');
  if (process.env.FOLIO_BASE) return readFileSync(join(process.env.FOLIO_BASE,file),'utf8');
  return execFileSync('git',['show',base+':'+file],{cwd:root,encoding:'utf8'});
}

async function startup(old,failed,opened) {
  const code = read('js/main.js',old);
  const books = Array.from({length:500},(_,i)=>({
    id:i===17?'old|id':String(i), pages:23, from:2, openedAt:i%31, look:{type:2}
  }));
  const ink = new Map([[1,[{pts:[1,2]}]]]);
  let reads = 0;
  const store={
    listBooks:async()=>books, putBooks:async()=>{},
    countMarks:async()=>{if(failed)throw Error('no index');return new Map([['12',1],['old',2],['48',1]]);},
    getMarks:async id=>{reads++;return id==='12'||id==='old|id'?ink:new Map();}
  };
  const fromFor=m=>m.cut||2,fromOf=m=>m.from,realPage=()=>1,pagesFor=m=>m.pages;
  const relay=(m,n)=>{m.from=n;},reconcileShelves=()=>false,setTimeout=()=>{};
  const methods=code.slice(code.indexOf('  async loadLibrary('),code.indexOf('  /**\n   * The colour of a book'));
  const Reader=eval('(class {'+methods+'})');
  const app=Object.assign(new Reader(),{
    reader:{isOpen:opened,meta:books[1],phase:'reading',ink:{marks:ink},relaid(){}},
    shelf:{relaid(){}}, ui:{setCount(){}},invalidate(){},backfillPaperTone(){},
    arrange(id){this.selected=id;}
  });
  await app.loadLibrary();
  return {reads,state:[app.metas,app.selected,[...app.marks]]};
}
for (const fail of [false,true]) for(const active of [false,true]) {
  const a=await startup(true,fail,active), b=await startup(false,fail,active);
  assert.deepEqual(b.state,a.state);
  if(!fail&&!active) console.log('500 books, 3 ink lookups needed, mark reads:',a.reads,'->',b.reads);
  assert.equal(b.reads,fail?a.reads:3);
}

// Run the panel's filtering handler against the same small DOM fixture in both builds.
function search(old){
  const panel=read('js/ui-panel.js',old);
  const metas=[['A','外语','French'],['B','Greek','Greek'],['C','中文','Novel'],['D','Greek French','中文']];
  const its=new Map(metas.map(([id,own,place])=>[id,{own,place,said:place}]));
  const buttons=metas.map(([id])=>{
    const el={dataset:{id},parentElement:{hidden:false},by:{hidden:false},
      querySelector(selector){
        if(selector==='.place')return this.place;
        if(selector==='.w')return {append:p=>{this.place=p;p.remove=()=>{this.place=null;};}};
        throw Error(selector);
      },
      querySelectorAll(){return [this.by];}
    };
    return el;
  });
  const list={querySelectorAll:()=>buttons},document={createElement:()=>({})};
  const fold=f=>({f}), find={value:'',addEventListener(_,fn){this.input=fn;}};
  const start=panel.indexOf(old?"      find.addEventListener('input'":'      const rows = buttons.map');
  const stop=panel.indexOf('// … and the folders',start);
  assert.ok(stop>start&&start>0);
  eval(panel.slice(start,stop)+'find.count=n; });');
  return ['Greek','French','中文','中文 Novel','Novel','French','','中文','missing',''].map(s=>{
    find.value=s;find.input();
    return [find.count,buttons.map(b=>[b.parentElement.hidden,b.by.hidden,b.place?.textContent])];
  });
}
assert.deepEqual(search(false),search(true));
console.log('Library state, pending ink, key lookup failure and search transitions match upstream.');
