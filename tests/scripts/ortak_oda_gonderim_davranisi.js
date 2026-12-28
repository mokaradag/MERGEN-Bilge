// Gerçek oda işleyicilerini, düğmeleri ve Shiny onay sırasını denetler.
'use strict';
const assert = require('node:assert/strict');
const uyarilar = [];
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
  addEventListener() {}, setTimeout(fn) { window.sureDoldu = fn; }, clearTimeout() {}, showToast(metin) { uyarilar.push(metin); },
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
  closest: s => s === '.oo-composer' ? alan : s === '.oo-oda-yerlesim' ? oda : null
};
require('../../www/js/ortak_oturumlar.js');

const enter = ek => olay('keydown', girdi, { key: 'Enter', ...ek });
function onay(istek, kabul, tekrarOnayi = false) {
  const ev = olay('shiny:updateinput.ortakOturum', girdi, {
    message: { ooGonderim: istek.nonce, kabul, tekrarOnayi }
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
assert.match(uyarilar[0], /ileti yazın/);
assert.ok(uyarilar.some(m => m.includes('onayı bekleniyor')));
function ekle(metin, bas = girdi.value.length) {
  girdi.selectionStart = bas;
  olay('beforeinput', girdi, { inputType: 'insertText' });
  girdi.value = girdi.value.slice(0, bas) + metin;
  olay('input', girdi);
}
girdi.value = 'Raporu yaz ';
yaz.click();
girdi.selectionStart = girdi.selectionEnd = girdi.value.length;
olay('beforeinput', girdi, {inputType: 'deleteContentBackward'});
girdi.value = girdi.value.trimEnd();
olay('input', girdi);
ekle(' Yeni soru');
onay(istekler.at(-1), true);
assert.equal(girdi.value, ' Yeni soru');
girdi.value = 'Soru';
yaz.click();
ekle('Yeni');
ekle(' metin');
onay(istekler.at(-1), true);
assert.equal(girdi.value, 'Yeni metin');
yaz.click();
ekle('Yeni metin değişti', 0);
onay(istekler.at(-1), true);
assert.equal(girdi.value, 'Yeni metin değişti');
yaz.click();
ekle('!');
onay(istekler.at(-1), false);
assert.equal(girdi.value, 'Yeni metin değişti!');
yaz.click();
oda.dataset.ooOda = '24';
onay(istekler.at(-1), true);
assert.equal(girdi.value, 'Yeni metin değişti!');
mod = 'oda';
girdi.isConnected = true;
girdi.focus = () => {};
oda.querySelector = s => s.includes('data-oo-mod-sec') ? { click() { mod = 'yz'; } } : girdi;
const senaryo = { dataset: {ooSablon: 'Şablon'}, closest: s => s === '.oo-by-senaryo-btn' ? senaryo : s === '.oo-oda-yerlesim' ? oda : null };
olay('click', senaryo);
assert.equal(mod, 'oda');
const sablon = olay('shiny:updateinput.ortakOturum', girdi, {message: {value: 'Şablon'}});
assert.ok(!sablon.defaultPrevented);
girdi.value = sablon.message.value;
oda.querySelector = s => s === '.oo-composer-girdi' ? girdi : null;
girdi.value = 'A';
yaz.click();
ekle('BC');
girdi.selectionStart = girdi.selectionEnd = 1;
olay('beforeinput', girdi, { inputType: 'deleteContentForward' });
girdi.value = 'AC';
olay('input', girdi);
onay(istekler.at(-1), true);
assert.equal(girdi.value, 'C');
girdi.isConnected = true;
yz.click();
const son = istekler.at(-1);
window.sureDoldu();
window.confirm = () => false;
yaz.click();
assert.equal(istekler.at(-1), son, 'belirsiz gönderim kendiliğinden yinelenemez');
ekle('D');
onay(son, true);
assert.equal(girdi.value, 'D');
yaz.click();
const eski = istekler.at(-1);
document.querySelector = () => girdi;
olay('shiny:disconnected.ortakOturum', girdi);
Shiny.shinyapp = { isConnected: () => false };
yz.click();
assert.equal(istekler.at(-1), eski);
Shiny.shinyapp.isConnected = () => true;
window.confirm = () => true;
yz.click();
assert.notEqual(istekler.at(-1).nonce, eski.nonce);
onay(eski, true);
assert.equal(girdi.value, 'D');
onay(istekler.at(-1), true);
assert.equal(girdi.value, '');
// Kayıp onaydan sonra sunucunun temizlediği boşluklar tekrar uyarısını atlatamaz.
girdi.value = '  İkinci ileti  ';
yaz.click();
window.sureDoldu();
const adet = istekler.length;
let soruldu = 0;
window.confirm = () => { soruldu++; return false; };
for (const metin of ['İkinci ileti', ' İkinci ileti', 'İkinci ileti\t', '\nİkinci ileti ek']) {
  girdi.value = metin;
  olay('input', girdi);
  yz.click();
  assert.equal(istekler.length, adet);
  assert.equal(girdi.value, metin);
}
assert.equal(soruldu, 4);
girdi.value = 'Başka bir soru';
yz.click();
assert.equal(istekler.length, adet + 1);
assert.equal(soruldu, 4);
onay(istekler.at(-1), true);
// Gönderilen öneke dokunmayan kesme ve geri alma yalnızca yeni taslağı değiştirir.
girdi.value = 'A';
yaz.click();
ekle('B');
girdi.selectionStart = 1;
girdi.selectionEnd = 2;
olay('beforeinput', girdi, { inputType: 'deleteByCut' });
girdi.value = 'A';
olay('input', girdi);
girdi.selectionEnd = 1;
olay('beforeinput', girdi, { inputType: 'historyUndo' });
girdi.value = 'AB';
olay('input', girdi);
onay(istekler.at(-1), true);
assert.equal(girdi.value, 'B');
// Kayıttan sonra üretim başlatılamazsa taslak korunur, tekrar açık onay ister.
girdi.value = 'Kaydedilen soru';
yz.click();
const kayitSayisi = istekler.length;
onay(istekler.at(-1), false, true);
assert.equal(girdi.value, 'Kaydedilen soru');
yz.click();
assert.equal(istekler.length, kayitSayisi);
assert.equal(soruldu, 5);
window.confirm = () => true;
yz.click();
assert.equal(istekler.length, kayitSayisi + 1);
onay(istekler.at(-1), false);
window.confirm = () => false;
yz.click();
assert.equal(istekler.length, kayitSayisi + 1, 'başarısız tekrar önceki kaydı unutmamalı');
window.confirm = () => true;
yz.click();
onay(istekler.at(-1), true);
assert.equal(girdi.value, '');
girdi.value = 'İlk soru';
yaz.click();
ekle('Yeni soru');
girdi.selectionStart = girdi.selectionEnd = 0;
olay('beforeinput', girdi, { inputType: 'historyUndo' });
girdi.value = 'İlk soru';
olay('input', girdi);
onay(istekler.at(-1), true);
assert.equal(girdi.value, '', 'imleç başa taşınsa da geri alınan ek silinmeli');
girdi.value = 'A';
yaz.click();
const ilkBelirsiz = istekler.at(-1);
onay(ilkBelirsiz, false, true);
ekle(' ek');
window.confirm = () => true;
yaz.click();
assert.equal(istekler.at(-1).onceki, undefined);
onay(istekler.at(-1), false);
assert.equal(girdi._ooBekleyen.nonce, ilkBelirsiz.nonce);
girdi.value = 'A';
const sonAdet = istekler.length;
window.confirm = () => false;
yaz.click();
assert.equal(istekler.length, sonAdet, 'reddedilen ek ilk belirsiz teslimi unutturmamalı');
girdi.value = 'Başka bir ileti';
yaz.click();
window.sureDoldu();
yaz.click();
assert.equal(istekler.length, sonAdet + 1, 'ikinci belirsiz teslim de onay istemeli');
onay(istekler.at(-1), false);
girdi.value = 'Seçim';
yaz.click();
ekle('abc');
document.activeElement = girdi;
girdi.selectionStart = 6;
girdi.selectionEnd = 8;
girdi.selectionDirection = 'backward';
let secim;
girdi.setSelectionRange = (...args) => { secim = args; };
onay(istekler.at(-1), true);
queueMicrotask(() => {
  assert.deepEqual(secim, [1, 3, 'backward']);
  girdi.value = 'A';
  const once = istekler.length;
  yaz.click();
  assert.equal(istekler.length, once, 'Başka bir kabul ilk teslimin belirsizliğini gidermez');
  window.confirm = () => true;
  yaz.click();
  girdi.selectionStart = 1;
  let bitir;
  girdi.addEventListener = (ad, fn) => { if (ad === 'compositionend') bitir = fn; };
  girdi.setRangeText = (deger, bas, son, kip) => {
    assert.equal(kip, 'preserve');
    girdi.value = girdi.value.slice(0, bas) + deger + girdi.value.slice(son);
  };
  girdi.dispatchEvent = () => {};
  olay('beforeinput', girdi, { inputType: 'insertCompositionText' });
  girdi.value += '仮';
  olay('input', girdi, { isComposing: true });
  onay(istekler.at(-1), true);
  assert.equal(girdi.value, 'A仮', 'bileşim ortasında metne dokunulmamalı');
  girdi.value = 'A仮名';
  bitir();
  assert.equal(girdi.value, '仮名');
  belirsizTeslimler();
  gecTeslim();
  baglantiHatasi();
});
function belirsizTeslimler() {
  const gonder = metin => {
    girdi.value = metin;
    yz.click();
    return istekler.at(-1);
  };
  const beklet = metin => {
    const adet = istekler.length;
    gonder(metin);
    assert.equal(istekler.length, adet, metin + ' için tekrar onayı atlandı');
  };
  window.confirm = () => false;
  const ilk = gonder('Birinci rapor');
  onay(ilk, false, true);
  const ikinci = gonder('İkinci rapor');
  onay(ikinci, false, true);
  const ucuncu = gonder('Üçüncü rapor');
  assert.equal(ucuncu.onceki, undefined);
  onay(ucuncu, false);
  assert.equal(girdi._ooBekleyen.nonce, ikinci.nonce);
  beklet('Birinci rapor');
  beklet(' İkinci rapor ek');
  const dorduncu = gonder('Dördüncü rapor');
  olay('shiny:disconnected.ortakOturum', girdi);
  const besinci = gonder('Beşinci rapor');
  onay(dorduncu, false);
  assert.equal(girdi._ooBekleyen.nonce, besinci.nonce, 'Geç ret son gönderimi bozdu');
  onay(besinci, true);
  assert.equal(girdi.value, '');
  beklet('İkinci rapor');
  const yeni = gonder('Dördüncü rapor');
  assert.notEqual(yeni.nonce, besinci.nonce, 'Kesin ret tekrar onayı istememeli');
  onay(yeni, false);
  oda.dataset.ooOda = '25';
  const farkliOda = gonder('Birinci rapor');
  assert.equal(farkliOda.oda, '25');
  onay(ikinci, true);
  assert.equal(girdi.value, 'Birinci rapor', 'Diğer odanın geç onayı taslağı değiştirdi');
  onay(farkliOda, true);
}
function gecTeslim() {
  for (const ek of ['', ' ek']) {
    for (const kabul of [true, false]) {
      oda.dataset.ooOda += '1';
      girdi.value = 'Gönderildi';
      yaz.click();
      const ilk = istekler.at(-1);
      window.sureDoldu();
      ekle(ek);
      window.confirm = () => true;
      yaz.click();
      const ikinci = istekler.at(-1);
      assert.notEqual(ilk.nonce, ikinci.nonce);
      onay(ilk, true);
      assert.equal(girdi.value, 'Gönderildi' + ek);
      onay(ikinci, kabul);
      assert.equal(girdi.value, kabul ? '' : 'Gönderildi' + ek);
      window.confirm = () => false;
      girdi.value = 'Gönderildi' + ek;
      const adet = istekler.length;
      yaz.click();
      assert.equal(istekler.length, adet + Number(kabul), 'Geç teslim yalnız korunmuş taslak için onay gerektirir');
      if (kabul) onay(istekler.at(-1), true);
    }
  }
}
function baglantiHatasi() {
  girdi.value = 'Son';
  Shiny.setInputValue = () => { throw Error('bağlantı'); };
  yaz.click();
  assert.ok(girdi._ooBekleyen.belirsiz);
  assert.equal(girdi.value, 'Son');
  delete girdi._ooBekleyen;
  mod = 'oda';
  oda.querySelector = s => s.includes('data-oo-mod-sec') ? { click() { mod = 'yz'; } } : girdi;
  senaryo.dataset.ooSablon = 'Yeni şablon';
  olay('click', senaryo);
  girdi.value += ' değişti';
  const getir = () => olay('shiny:updateinput.ortakOturum', girdi, {message: {value: 'Yeni şablon'}});
  assert.ok(getir().defaultPrevented);
  olay('click', senaryo);
  assert.ok(olay('shiny:updateinput.ortakOturum', girdi, {message: {value: 'Eski şablon'}}).defaultPrevented);
  const yanit = getir();
  assert.ok(!yanit.defaultPrevented);
  assert.equal(mod, 'oda');
  girdi.value = yanit.message.value;
  queueMicrotask(() => {
    assert.equal(mod, 'yz');
    console.log('Oda gönderimi doğrulandı');
  });
}
