const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
test('UI waits for matching successful native result and handles failures/timeouts', () => {
  const source = fs.readFileSync('gui/ui/app.js', 'utf8');
  const start = source.indexOf('  let hardwareRequestId = 0;');
  const end = source.indexOf('  // Toast Helper', start);
  assert.ok(start >= 0 && end > start);
  let timer = 0, accepted = 0;
  const timers = new Map(), sent = [], toasts = [];
  const ctx = vm.createContext({window: {}, sendToNative: p => sent.push(p), showToast: s => toasts.push(s),
    setTimeout: fn => { timers.set(++timer, fn); return timer; },
    clearTimeout: id => timers.delete(id), accept: () => accepted++});
  vm.runInContext(source.slice(start, end), ctx);
  vm.runInContext("requestHardwareChange({action: 'resetRemap'}, accept)", ctx);
  assert.equal(accepted, 0);
  ctx.window.onHardwareResult({requestId: 999, accepted: true});
  assert.equal(accepted, 0);
  ctx.window.onHardwareResult({requestId: sent[0].requestId, accepted: false});
  assert.equal(accepted, 0); assert.equal(toasts.length, 1);
  vm.runInContext("requestHardwareChange({action: 'resetRemap'}, accept)", ctx);
  ctx.window.onHardwareResult({requestId: sent[1].requestId, accepted: true});
  ctx.window.onHardwareResult({requestId: sent[1].requestId, accepted: true});
  assert.equal(accepted, 1);
  vm.runInContext("requestHardwareChange({action: 'resetRemap'}, accept)", ctx);
  timers.get(timer)();
  ctx.window.onHardwareResult({requestId: sent[2].requestId, accepted: true});
  assert.equal(accepted, 1); assert.equal(toasts.length, 2);
});
