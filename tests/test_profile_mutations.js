/* Deterministic generated JSON cases against the actual profile importer.
 * This is structured property testing, not browser or USB fuzzing. */
const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync('gui/ui/app.js','utf8');
const begin=source.indexOf('  const defaultProfiles =');
const end=source.indexOf('  // Active Runtime State',begin);
assert.ok(begin>=0&&end>begin);
const ctx=vm.createContext({localStorage:{getItem:()=>null},console});
const normalize=vm.runInContext(source.slice(begin,end)+'\nnormalizeProfiles',ctx);
let seed=0x5eeda123;
function next(n){seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed%n;}
const rgb=()=>({r:next(256),g:next(256),b:next(256)});
function valid(){
  const p={mode:next(20),dir:next(4),brightness:next(5),speed:next(5),fgColor:rgb(),bgColor:rgb(),matrixColor:rgb(),remaps:{},matrixColors:{}};
  const key=next(87);
  p.remaps[key]={type:'single',label:'literal <&> '+next(1000),code:next(65536)};
  p.matrixColors[key]=rgb();
  return p;
}
const invalid=[
  p=>{p.mode=20;},p=>{p.dir=-1;},p=>{p.brightness='4';},p=>{p.speed=0.5;},
  p=>{p.fgColor.r=256;},p=>{p.bgColor=null;},p=>{p.matrixColor=[];},
  p=>{p.remaps[87]={type:'single',label:'bad',code:1};},
  p=>{p.remaps[0]={type:'single',label:'x'.repeat(257),code:1};},
  p=>{p.remaps[0]={type:'single',label:'x',code:65536};},
  p=>{p.remaps[0]={type:null,label:'x',code:1};},
  p=>{p.matrixColors['01']=rgb();},p=>{p.matrixColors[0]={r:0,g:0,b:-1};},
  p=>{p.remaps=[];},p=>{delete p.speed;}
];
let accepted=0,rejected=0;
for(let i=0;i<5000;i++){
  const p=valid(), slot=next(4), raw=JSON.parse(JSON.stringify({[slot]:p}));
  const result=normalize(raw);
  assert.ok(result);
  assert.deepEqual(JSON.parse(JSON.stringify(result[slot])),p);
  assert.notEqual(result[slot],raw[slot]);
  assert.notEqual(result[slot].fgColor,raw[slot].fgColor);
  assert.equal(Object.keys(result).length,4);
  accepted++;
  invalid[i%invalid.length](raw[slot]);
  assert.equal(normalize(raw),null,'mutation '+(i%invalid.length));
  rejected++;
}
for(const raw of [null,[],0,true,'{}',{4:valid()},JSON.parse('{"__proto__":{}}')]){
  assert.equal(normalize(raw),null);rejected++;
}
console.log('PASS: generated profile JSON cases accepted='+accepted+' rejected='+rejected+' seed=0x5eeda123');
