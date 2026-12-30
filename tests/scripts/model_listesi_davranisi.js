// Ayarlar model listesi: gerçek www/js/settings_model_listesi.js küçük bir sahte
// DOM üzerinde çalıştırılır. Doğrulananlar: düğme select'in değerini gösterir,
// seçim select'e yazılıp "change" ile duyurulur, klavye çalışır, araç kilidi
// düğmeye yansır ve listede olmayan model yanlış adla görünmez.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const kaynak = fs.readFileSync(path.resolve(__dirname, '../../www/js/settings_model_listesi.js'), 'utf8');

let belge, gozlemci;

class Dugum {
  constructor(anahtar, altlar) {
    Object.assign(this, { anahtar, altlar: altlar || [], nitelik: {}, dataset: {}, dinleyici: {},
      hidden: false, disabled: false, value: '', textContent: '', icerik: null });
    this.altlar.forEach(a => { a.ust = this; });
  }
  bul(s) { return this.altlar.flatMap(a => (a.anahtar === s ? [a] : []).concat(a.bul(s))); }
  querySelector(s) { return this.bul(s)[0] || null; }
  querySelectorAll(s) { return this.bul(s); }
  contains(d) { while (d) { if (d === this) return true; d = d.ust; } return false; }
  setAttribute(k, v) { this.nitelik[k] = v; }
  addEventListener(ad, f) { (this.dinleyici[ad] = this.dinleyici[ad] || []).push(f); }
  dispatchEvent(olay) { this.yay(olay.type, olay); }
  yay(ad, olay) {
    const o = Object.assign({ key: '', preventDefault() { this.engellendi = true; }, stopPropagation() {} }, olay);
    (this.dinleyici[ad] || []).forEach(f => f(o));
    return o;
  }
  focus() { belge.odak = this; }
  replaceChildren(d) { this.icerik = d; }
  cloneNode() { return 'simge:' + this.ad; }
}

function kur() {
  const oge = (deger, ad) => {
    const simge = Object.assign(new Dugum('.model-item-icon i'), { ad: deger });
    const o = new Dugum('[role="option"]', [simge, Object.assign(new Dugum('.model-name'), { textContent: ad })]);
    o.dataset.deger = deger;
    return o;
  };
  const p = { select: new Dugum('select'), simge: new Dugum('.mb-model-secim-simge'), ad: new Dugum('.mb-model-secim-ad'),
    ogeler: [oge('m1', 'Birinci'), oge('m2', 'İkinci'), oge('m3', 'Üçüncü')] };
  p.select.value = 'm1';
  p.dugme = new Dugum('.mb-model-secim-dugme', [p.simge, p.ad]);
  p.liste = new Dugum('.mb-model-secim-liste', p.ogeler);
  p.liste.hidden = true;
  p.kok = new Dugum('.mb-model-secim', [p.select, p.dugme, p.liste]);
  belge = Object.assign(new Dugum('belge', [p.kok]), { readyState: 'complete', odak: null });
  vm.runInNewContext(kaynak, { window: {}, document: belge,
    Event: function (type) { this.type = type; },
    MutationObserver: function (f) { gozlemci = f; this.observe = () => {}; } });
  return p;
}

// Açılışta düğme select'i yansıtır; select klavye sırasından çıkar.
let p = kur();
assert.equal(p.ad.textContent, 'Birinci');
assert.equal(p.simge.icerik, 'simge:m1');
assert.equal(p.select.tabIndex, -1);
assert.equal(p.liste.hidden, true);

// Fareyle seçim: liste açılır, değer select'e yazılır ve bir kez duyurulur.
let duyuru = 0;
p.select.addEventListener('change', () => { duyuru += 1; });
p.dugme.yay('click');
assert.equal(p.liste.hidden, false);
assert.equal(p.dugme.nitelik['aria-expanded'], 'true');
assert.equal(belge.odak, p.ogeler[0]);
p.ogeler[1].yay('click');
assert.equal(p.select.value, 'm2');
assert.equal(duyuru, 1);
assert.equal(p.ad.textContent, 'İkinci');
assert.equal(p.ogeler[1].nitelik['aria-selected'], 'true');
assert.equal(p.ogeler[0].nitelik['aria-selected'], 'false');
assert.equal(p.liste.hidden, true);
assert.equal(belge.odak, p.dugme);

// Klavye: ok tuşu açar ve gezer, Escape vazgeçer, Enter seçer.
p.dugme.yay('keydown', { key: 'ArrowDown' });
assert.equal(belge.odak, p.ogeler[1]);
p.ogeler[1].yay('keydown', { key: 'ArrowDown' });
assert.equal(belge.odak, p.ogeler[2]);
p.ogeler[2].yay('keydown', { key: 'ArrowDown' });
assert.equal(belge.odak, p.ogeler[2]);
p.ogeler[2].yay('keydown', { key: 'Escape' });
assert.equal(p.liste.hidden, true);
assert.equal(p.select.value, 'm2');
p.dugme.yay('click');
p.ogeler[1].yay('keydown', { key: 'Home' });
p.ogeler[0].yay('keydown', { key: 'Enter' });
assert.equal(p.select.value, 'm1');
assert.equal(duyuru, 2);
// Aynı modeli yeniden seçmek değişiklik duyurmaz.
p.dugme.yay('click');
p.ogeler[0].yay('click');
assert.equal(duyuru, 2);

assert.ok(p.dugme.yay('keydown', { key: 'Enter', repeat: true }).engellendi);
assert.equal(p.liste.hidden, true);
p.dugme.yay('click');
p.ogeler[0].yay('keydown', { key: 'ü', isComposing: true });
assert.equal(belge.odak, p.ogeler[0]);
p.ogeler[0].yay('keydown', { key: 'i' });
assert.equal(belge.odak, p.ogeler[1]);
for (const key of ['Enter', ' ']) {
  assert.ok(p.ogeler[1].yay('keydown', { key, repeat: true }).engellendi);
  assert.equal(p.liste.hidden, false);
  assert.equal(p.select.value, 'm1');
}
p.ogeler[1].yay('keydown', { key: 'Tab', shiftKey: true });
assert.equal(p.liste.hidden, true);
p.dugme.yay('click');
p.dugme.yay('keydown', { key: 'Escape' });
assert.equal(p.liste.hidden, true);

// Dışarı tıklamak kapatır.
p.dugme.yay('click');
belge.yay('pointerdown', { target: p.ogeler[0] });
assert.equal(p.liste.hidden, false);
belge.yay('pointerdown', { target: belge });
assert.equal(p.liste.hidden, true);

// Araç kilidi: açık liste kapanır, düğme kilitlenir; listede olmayan model adlandırılır.
p.dugme.yay('click');
p.select.disabled = true;
p.select.value = '';
gozlemci();
assert.equal(p.dugme.disabled, true);
assert.equal(p.liste.hidden, true);
assert.equal(p.ad.textContent, 'Araca özel model');
p.dugme.yay('keydown', { key: 'ArrowDown' });
assert.equal(p.liste.hidden, true);

p.select.disabled = false;
gozlemci();
p.dugme.yay('keydown', { key: 'z' });
p.dugme.yay('keydown', { key: 'x' });
assert.equal(p.select.value, '');
// Yeniden açılışta arama sıfırlanır, ayrışık harfler aynı adı bulur.
p = kur();
p.ogeler[1].querySelector('.model-name').textContent = 'I\u0307kinci';
p.dugme.yay('click');
p.ogeler[0].yay('keydown', {key: 'i'});
assert.equal(belge.odak, p.ogeler[1]);
p.ogeler[1].yay('keydown', {key: 'Escape'});
p.dugme.yay('click');
p.ogeler[0].yay('keydown', {key: 'ü'});
assert.equal(belge.odak, p.ogeler[2]);
p.liste.clientHeight = 100;
p.ogeler.forEach(o => { o.offsetHeight = 40; });
p.ogeler[2].yay('keydown', {key: 'PageUp'});
assert.equal(belge.odak, p.ogeler[0]);
p.ogeler[0].yay('keydown', {key: 'PageDown'});
assert.equal(belge.odak, p.ogeler[2]);
// Kapalı listede odak dışarı çıkınca arama yeniden başlar, içeride sürer.
p = kur();
p.dugme.yay('keydown', { key: 'i' });
assert.equal(p.select.value, 'm2');
p.kok.yay('focusout', { relatedTarget: belge });
p.dugme.yay('keydown', { key: 'ü' });
assert.equal(p.select.value, 'm3');
// Çift harfle başlayan ad tam yazılınca bulunur, yinelenen tek harf gezinir.
p = kur();
['Llama', 'LLaVA', 'Lambda'].forEach((ad, i) => { p.ogeler[i].querySelector('.model-name').textContent = ad; });
p.select.value = 'm2';
p.dugme.yay('click');
for (const key of 'llama') belge.odak.yay('keydown', { key });
belge.odak.yay('keydown', { key: 'Enter' });
assert.equal(p.select.value, 'm1');
p.dugme.yay('click');
belge.odak.yay('keydown', { key: 'l' }); belge.odak.yay('keydown', { key: 'l' });
assert.equal(belge.odak, p.ogeler[2]);
['Lale', 'Birinci', 'Lamba'].forEach((ad, i) => { p.ogeler[i].querySelector('.model-name').textContent = ad; });
belge.odak.yay('keydown', { key: 'a' }); belge.odak.yay('keydown', { key: 'm' });
assert.equal(belge.odak, p.ogeler[2]);
// Uzun yazımda en yeni harfler korunur: eski harflerin ardından gelen ad bulunur.
p = kur();
p.dugme.yay('click');
const uzun = 'k'.repeat(79) + 'mn';
p.ogeler[2].querySelector('.model-name').textContent = uzun.slice(1);
for (const key of uzun.slice(0, -1)) belge.odak.yay('keydown', { key });
p.ogeler[0].focus();
belge.odak.yay('keydown', { key: uzun.slice(-1) });
assert.equal(belge.odak, p.ogeler[2]);
console.log('model_listesi_davranisi: OK');
