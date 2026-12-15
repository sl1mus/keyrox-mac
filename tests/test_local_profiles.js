const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
test('local snapshots never implicitly send hardware writes', () => {
  const source = fs.readFileSync('gui/ui/app.js','utf8');
  const begin = source.indexOf('  const defaultProfiles =');
  const end = source.indexOf('  // Active Runtime State',begin);
  const a = source.indexOf('  function updateProfileSummary()');
  const b = source.indexOf("  document.getElementById('btn-load-current-profile')",a);
  const c = source.indexOf('  window.onProfilesLoaded =');
  const d = source.indexOf('  window.onToastMessage',c);
  assert.ok(begin>=0 && end>begin && a>=0 && b>a && c>=0 && d>c);
  const calls=[], messages=[], window={}, state={currentProfile:0,currentMode:1,currentDir:0,currentBrightness:4,currentSpeed:2,
    fgColor:{r:1,g:2,b:3},bgColor:{r:4,g:5,b:6},matrixColor:{r:0,g:0,b:0},remaps:new Map(),keyCustomColors:new Map()};
  const ctx=vm.createContext({window,state,localStorage:{getItem:()=>null,setItem(){}},
    document:{getElementById:()=>null,querySelectorAll:()=>[]},console,showToast:x=>messages.push(x),
    sendToNative:p=>calls.push(p),requestHardwareChange:p=>calls.push(p),updatePaletteUI(){}});
  vm.runInContext(source.slice(begin,end)+source.slice(a,b)+source.slice(c,d),ctx);
  vm.runInContext('loadProfile(2)',ctx);
  assert.equal(state.currentProfile,2); assert.equal(calls.length,0);
  assert.equal(state.currentMode,1);
  vm.runInContext('applyProfileLighting()',ctx);
  assert.equal(calls[0].action,'applyLightingProfile'); assert.equal(calls[0].mode,8);
  vm.runInContext('saveCurrentProfile()',ctx);
  assert.equal(calls[1].action,'saveProfileToFile'); assert.equal(calls.length,2);
  window.onProfilesLoaded({2:{mode:1}}); assert.ok(messages.at(-1).includes('отклонён'));
  assert.equal(calls.length,2);
  vm.runInContext('loadProfile(9)',ctx); assert.equal(state.currentProfile,2);
  vm.runInContext("profiles[2].mode=4; applyProfileLighting()",ctx); assert.equal(calls.length,2);
  const before = calls.length;
  const legacy = vm.runInContext('JSON.parse(JSON.stringify(defaultProfiles))',ctx);
  legacy[1].remaps[86] = {type:'single', label:'ArrowRight', code:39};
  legacy[1].matrixColors[86] = {r:9,g:8,b:7};
  window.onProfilesLoaded(legacy);
  assert.equal(calls.length,before);
  assert.equal(vm.runInContext('profiles[1].remaps[86].code',ctx),39);
  assert.equal(vm.runInContext('profiles[1].matrixColors[86].r',ctx),9);
  assert.equal(state.remaps.size,0);
  assert.equal(state.keyCustomColors.size,0);
  assert.equal(vm.runInContext('normalizeProfiles({0:null})',ctx),null);
  assert.equal(vm.runInContext("normalizeProfiles({4:defaultProfiles[0]})",ctx),null);
  assert.equal(vm.runInContext("normalizeProfiles({0:{...defaultProfiles[0], remaps:{99:{type:'single',label:'x',code:1}}}})",ctx),null);
});
