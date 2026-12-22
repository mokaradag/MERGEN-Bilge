// Gerçek oda işleyicilerini, düğmeleri ve Shiny onay sırasını denetler.
'use strict';
const assert = require('node:assert/strict');
const path = require('node:path');
const dinleyiciler = {};
const istekler = [];
const olay = (ad, hedef, ek = {}) => {
  const ev = { target: hedef, preventDefault() { this.defaultPrevented = true; }, ...ek };
  dinleyiciler[ad].forEach(fn => fn(ev));
  return ev;
};
global.document = {
  body: { classList: { contains: () => false } },
  addEventListener(ad, fn) { (dinleyiciler[ad] ||= []).push(fn); },
  querySelector() { return null; }, querySelectorAll() { return []; }
};
global.window = {
  addEventListener() {}, setTimeout() {},
  getComputedStyle: () => ({ visibility: 'visible' }),
  jQuery: () => ({
    on(ad, ...args) {
      dinleyiciler[ad] = [args[args.length - 1]];
      return this;
    }
  })
};
global.Shiny = { setInputValue(id, veri) { istekler.push({ id, ...veri }); } };
const oda = { dataset: { ooOda: '23' }, querySelector: s => s === '.oo-composer-girdi' ? girdi : null };
const dugme = id => ({
  id, getClientRects: () => [{}], click() { olay('click', this); },
  closest(s) {
    if (s === '.oo-oda-yerlesim') return oda;
    return s.includes('.oo-btn-yz-sor') ? this : null;
  }
});
const yz = dugme('oda-yapay_zekaya_sor');
const yaz = dugme('oda-odaya_yaz');
let mod = 'yz';
const alan = {
  getAttribute: () => mod,
  querySelector: s => s === '.oo-btn-yz-sor' ? yz : yaz
};
const girdi = {
  value: ' ', classList: { contains: s => s === 'oo-composer-girdi' },
  closest: s => s === '.oo-composer' ? alan : null
};
require(path.join(__dirname, '../../www/js/ortak_oturumlar.js'));

const enter = ek => olay('keydown', girdi, { key: 'Enter', ...ek });
function onay(istek, kabul) {
  const ev = olay('shiny:updateinput.ortakOturum', girdi, {
    message: { ooGonderim: istek.nonce, kabul }
  });
  if (!ev.defaultPrevented) girdi.value = ev.message.value;
}
enter();
girdi.value = 'İlk soru';
assert.ok(!enter({ shiftKey: true }).defaultPrevented);
assert.ok(!enter({ isComposing: true }).defaultPrevented);
yz.disabled = true;
enter();
assert.equal(istekler.length, 0);
yz.disabled = false;
enter();
girdi.value = 'Düzenlenmiş taslak';
mod = 'oda';
enter({ repeat: true });
yaz.click();
assert.equal(istekler.length, 1);
assert.equal(istekler[0].id, yz.id);
assert.equal(istekler[0].oda, '23');
assert.equal(istekler[0].metin, 'İlk soru');
onay({ nonce: -1 }, true);
enter();
assert.equal(istekler.length, 1);
onay(istekler[0], true);
assert.equal(girdi.value, 'Düzenlenmiş taslak');
enter({ repeat: true });
assert.equal(istekler.length, 1);
enter();
assert.equal(istekler[1].id, yaz.id);
onay(istekler[1], false);
assert.equal(girdi.value, 'Düzenlenmiş taslak');
yaz.click();
onay(istekler[2], true);
assert.equal(girdi.value, '');
assert.equal(istekler.length, 3);
girdi.value = 'Aynı soru';
yaz.click();
girdi.value = '';
olay('input', girdi);
girdi.value = 'Aynı soru';
olay('input', girdi);
onay(istekler[3], true);
assert.equal(girdi.value, 'Aynı soru', 'Yeni taslak önceki onayla silinmemeli');
console.log('Oda gönderimi doğrulandı');
