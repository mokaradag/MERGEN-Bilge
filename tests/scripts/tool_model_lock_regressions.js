// The entire Shiny update can close old panels, open the selected one, then set the server lock.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const frames = [];
const timers = [];
const events = {};
const handlers = {};
const observers = [];
const node = (id, classes = []) => {
  const set = new Set(classes);
  return {
    id, dataset: {}, style: {}, attrs: {},
    classList: { add: (...names) => names.forEach(n => set.add(n)),
      remove: (...names) => names.forEach(n => set.delete(n)), contains: n => set.has(n) },
    closest: () => null,
    setAttribute(k, v) { this.attrs[k] = v; },
    removeAttribute(k) { delete this.attrs[k]; }
  };
};
const wrapper = node('model-wrapper');
const settings = node('settings_yapilandirma_module-model_selection');
const excel = node('excel_chat_controls', ['hidden']);
const coding = node('coding_chat_controls', ['hidden']);
const actions = node('actions');
const named = { [settings.id]: settings, [excel.id]: excel, [coding.id]: coding };
const shiny = { addCustomMessageHandler: (name, fn) => { handlers[name] = fn; } };
const window = { Shiny: shiny, requestAnimationFrame: fn => frames.push(fn) };
const context = vm.createContext({
  window, Shiny: shiny, setTimeout: fn => timers.push(fn),
  document: {
    querySelector: key => key === '.input-actions' ? actions : wrapper,
    getElementById: id => named[id],
    addEventListener: (name, fn) => { events[name] = fn; }
  },
  MutationObserver: class {
    constructor(fn) { observers.push(fn); }
    observe() {}
  }, console: { log() {} }
});
vm.runInContext(fs.readFileSync(path.resolve(__dirname, '../../www/js/tools_model_lock.js'), 'utf8'), context);
const settle = () => { while (timers.length) timers.shift()(); while (frames.length) frames.shift()(); };
const refresh = window.MergenToolModelLock.refresh;
const locked = () => wrapper.classList.contains('model-selector-locked');
events.DOMContentLoaded();
settle();

// close-all and toggle handlers can execute within the same websocket dispatch.
refresh();
excel.classList.remove('hidden');
refresh();
handlers.setToolModelLock({ active: false });
observers[0]([{ target: excel }]);
assert.ok(frames.length <= 1, 'duplicate tool updates must coalesce before paint');
settle();
assert.equal(locked(), true, 'activating a panel in the same update must lock the model');
assert.equal(settings.disabled, true);
assert.match(wrapper.attrs.title, /Excel Analizi/);

excel.classList.add('hidden');
refresh();
coding.classList.remove('hidden');
refresh();
settle();
assert.match(wrapper.attrs.title, /Kod Uzmanı/);

coding.classList.add('hidden');
refresh();
handlers.setToolModelLock({ active: true, label: 'Süreç Yönetimi' });
settle();
assert.match(wrapper.attrs.title, /Süreç Yönetimi/);

handlers.setToolModelLock({ active: false });
settle();
assert.equal(locked(), false);
assert.equal(settings.disabled, false);

// Unrelated mutations in the composer must not continually schedule lock writes.
observers[0]([{ target: node('unrelated-composer-button') }]);
assert.equal(frames.length, 0);
console.log('tool_model_lock_regressions: OK');
