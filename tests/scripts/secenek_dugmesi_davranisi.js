// Netleştirme seçenekleri: gerçek shiny_message_handlers.js ve interaction_handlers.js
// sahte DOM üzerinde çalıştırılır. Sunucunun gönderdiği ileti düğmeye çizilir ve
// tıklama, teklif kimliği ile sunucudaki sırayı değiştirmeden geri yollar.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const oku = ad => fs.readFileSync(path.resolve(__dirname, '../../www/js', ad), 'utf8');

class Dugum {
  constructor(ad) { Object.assign(this, { ad, children: [], nitelik: {}, className: '', id: '', textContent: '', dataset: {}, style: {} }); }
  set innerHTML(v) { this.children = []; }
  appendChild(c) { this.children.push(c); c.parentNode = this; return c; }
  insertBefore(c) { return this.appendChild(c); }
  setAttribute(k, v) { this.nitelik[k] = String(v); }
  getAttribute(k) { return k in this.nitelik ? this.nitelik[k] : null; }
  addEventListener() {}
  closest() { return null; }
  get classList() { return { add() {}, remove() {}, toggle: (ad, acik) => { this[ad] = acik; } }; }
  tumu(sinif) { return this.children.flatMap(c => (c.className.split(' ').includes(sinif) ? [c] : []).concat(c.tumu(sinif))); }
  querySelector() { return null; }
  querySelectorAll() { return []; }
}

const kutu = new Dugum('div');
const isleyici = {}, tiklama = {}, giden = [];
const belge = Object.assign(new Dugum('belge'), { createElement: ad => new Dugum(ad), body: new Dugum('body'),
  documentElement: new Dugum('html'), getElementById: id => (id === 'followup_container_ileti-1' ? kutu : null) });
const $ = hedef => {
  const j = { ready: f => { f(); return j; }, on: (olay, secici, f) => { if (typeof secici === 'string') tiklama[olay + ' ' + secici] = f; return j; } };
  return new Proxy(j, { get: (o, k) => (k in o ? o[k] : () => j) });
};
const Shiny = { addCustomMessageHandler: (ad, f) => { isleyici[ad] = f; }, setInputValue: (ad, deger) => giden.push({ ad, deger }) };
const window = { Shiny, addEventListener() {}, jQuery: $, $ };
const ortam = vm.createContext({ window, document: belge, Shiny, $, jQuery: $, console, setTimeout: f => 0, clearTimeout() {},
  setInterval: () => 0, clearInterval() {}, localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
  sessionStorage: { getItem: () => null, setItem() {}, removeItem() {} }, navigator: {}, MutationObserver: class { observe() {} } });
for (const dosya of ['shiny_message_handlers.js', 'interaction_handlers.js']) vm.runInContext(oku(dosya), ortam);

const ileti = JSON.parse(process.argv[2] || JSON.stringify({ id: 'ileti-1', kind: 'secenek', offer: 'ileti-1', followups: ['\u00a0', 'Bütçe', 'Takvim'] }));
isleyici.updateFollowupSuggestions(ileti);
const dugmeler = kutu.tumu('followup-option');
const beklenen = ileti.followups.map((ad, i) => [ad.trim(), String(i + 1)]).filter(o => o[0]);
assert.equal(kutu['secenek-listesi'], true);
assert.deepEqual(dugmeler.map(d => [d.getAttribute('data-question'), d.getAttribute('data-sira')]), beklenen);

const ikinci = dugmeler[1];
tiklama['click .followup-option'].call(ikinci, { preventDefault() {} });
assert.equal(giden[0].ad, 'followup_question_clicked');
const { text, teklif, sira } = giden[0].deger;
assert.deepEqual({ text, teklif, sira }, { text: beklenen[1][0], teklif: 'ileti-1', sira: beklenen[1][1] });

// Öneri türündeki ileti teklif taşımaz.
kutu.children = [];
isleyici.updateFollowupSuggestions({ id: 'ileti-1', followups: ['Ayrıntı?'] });
assert.equal(kutu.tumu('followup-option')[0].getAttribute('data-teklif'), null);
console.log('secenek_dugmesi_davranisi: OK');
