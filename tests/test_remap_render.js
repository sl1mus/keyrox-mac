// Run with: node --test tests/test_remap_render.js
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../gui/ui/app.js'), 'utf8');
const start = source.indexOf('  function updateRemapList() {');
const end = source.indexOf('  // 8. Custom Matrix Palette', start);
assert.ok(start >= 0 && end > start, 'renderer must be found in application source');

test('profile labels are rendered as text rather than markup', () => {
  function node() {
    return {
      children: [], style: {}, textContent: '',
      appendChild(child) { this.children.push(child); },
      set innerHTML(value) {
        assert.equal(value, '', 'dynamic HTML is not allowed');
        this.children = [];
      }
    };
  }
  const list = node();
  const label = '<b>literal label</b>';
  const context = {
    remapActiveList: list,
    state: { remaps: new Map([[0, { label }], [99, null]]) },
    KEYROX_KEYS: [{ idx: 0, name: 'Esc' }],
    document: { createElement: node }
  };
  vm.runInNewContext(source.slice(start, end) + '\nupdateRemapList();', context);
  assert.equal(list.children.length, 2);
  assert.deepEqual(list.children[0].children.map(n => n.textContent), ['Esc', '→', label]);
  assert.deepEqual(list.children[1].children.map(n => n.textContent), ['Key 99', '→', '']);
});
