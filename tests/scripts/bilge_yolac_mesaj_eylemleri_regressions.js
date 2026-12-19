// Bilge Yolaç mesaj eylemleri davranış regresyonları: gerçek www/js/claude_code.js
// küçük bir sahte DOM üzerinde çalıştırılır. Doğrulananlar: eylem çubuğu
// işaretlemesi (kullanıcı: Düzenle + Kopyala; yanıt: Kopyala + Yeniden
// çalıştır; hata: yok), Düzenle'nin komutu kutuya alması, Kopyala'nın ortak
// pano yardımcısını kullanması, Yeniden çalıştır'ın önceki komutu mevcut
// Çalıştır düğmesiyle göndermesi ve çalışma sürerken hiçbir şey yapmaması.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const kaynak = fs.readFileSync(path.resolve(__dirname, '../../www/js/claude_code.js'), 'utf8');

// --- Sahte belge ve Shiny ---------------------------------------------------
const tiklamaDinleyicileri = [];
const belge = {
  addEventListener(tur, fn) { if (tur === 'click') tiklamaDinleyicileri.push(fn); },
  querySelector() { return null; },
  querySelectorAll() { return []; },
  getElementById() { return null; }
};
const kopyalananlar = [];
const pencere = {
  copyMessageContent(btn, metin) { kopyalananlar.push({ btn, metin }); }
};
const baglam = vm.createContext({
  window: pencere, document: belge, console,
  Shiny: { addCustomMessageHandler() {}, setInputValue() {} },
  Event: class { constructor(tur, ops) { this.type = tur; this.bubbles = !!(ops && ops.bubbles); } },
  setInterval, clearInterval, setTimeout, clearTimeout
});
vm.runInContext(kaynak, baglam);
const mcc = pencere.MergenClaudeCode;

// --- Eylem çubuğu işaretlemesi ---------------------------------------------
const eylemler = (html) => Array.from(html.matchAll(/data-cc-eylem="([a-z]+)"/g)).map(m => m[1]);
assert.deepEqual(eylemler(mcc.eylemCubugu('user')), ['duzenle', 'kopyala']);
assert.deepEqual(eylemler(mcc.eylemCubugu('assistant')), ['kopyala', 'yeniden']);
assert.equal(mcc.eylemCubugu('error'), '', 'hata mesajı eylem çubuğu almamalı');
assert.match(mcc.eylemCubugu('assistant'), /aria-label="Yeniden çalıştır"/);
assert.match(mcc.eylemCubugu('user'), /type="button"/);

// --- Küçük sahte DOM --------------------------------------------------------
function sahteKutu() {
  return {
    value: '', olaylar: [], odak: 0,
    dispatchEvent(e) { this.olaylar.push(e.type); },
    focus() { this.odak += 1; }
  };
}
function sahteMesaj(tur, metin, kap, onceki) {
  const govde = { innerText: metin };
  return {
    classList: { contains: (s) => s === 'cc-message-' + tur },
    previousElementSibling: onceki || null,
    querySelector: (s) => (s === '.cc-message-body' ? govde : null),
    closest: (s) => (s === '.claude-code-container' ? kap : null)
  };
}
function sahteDugme(eylem, mesaj) {
  const dugme = {
    getAttribute: (a) => (a === 'data-cc-eylem' ? eylem : null),
    closest: (s) => (s === '.cc-msg-action' ? dugme : s === '.cc-message' ? mesaj : null)
  };
  return dugme;
}
const tikla = (hedef) => tiklamaDinleyicileri.forEach(fn => fn({ target: hedef }));

const kutu = sahteKutu();
const calistir = { disabled: false, tiklama: 0, click() { this.tiklama += 1; } };
const kap = { querySelector: (s) => (s === '.cc-prompt-input' ? kutu : s === '.cc-run-btn' ? calistir : null) };
const kullanici = sahteMesaj('user', '  Satış dosyasını özetle (çğıİöşü)  ', kap);
const arada = sahteMesaj('error', 'Uyarı', kap, kullanici);
const yanit = sahteMesaj('assistant', 'Özet hazır.', kap, arada);

// Düzenle: komut kırpılarak kutuya alınır, girdi olayı ve odak verilir.
tikla(sahteDugme('duzenle', kullanici));
assert.equal(kutu.value, 'Satış dosyasını özetle (çğıİöşü)');
assert.deepEqual(kutu.olaylar, ['input']);
assert.equal(kutu.odak, 1);
assert.equal(calistir.tiklama, 0, 'Düzenle komutu çalıştırmamalı');

// Kopyala: ortak pano yardımcısı yanıt metniyle çağrılır.
const kopyalaDugmesi = sahteDugme('kopyala', yanit);
tikla(kopyalaDugmesi);
assert.equal(kopyalananlar.length, 1);
assert.equal(kopyalananlar[0].btn, kopyalaDugmesi);
assert.equal(kopyalananlar[0].metin, 'Özet hazır.');

// Yeniden çalıştır: aradaki hata mesajı atlanır, önceki komut gönderilir.
kutu.value = '';
tikla(sahteDugme('yeniden', yanit));
assert.equal(kutu.value, 'Satış dosyasını özetle (çğıİöşü)');
assert.equal(calistir.tiklama, 1);

// Çalışma sürerken (Çalıştır devre dışı) hiçbir şey değişmez.
kutu.value = 'taslak';
calistir.disabled = true;
tikla(sahteDugme('yeniden', yanit));
assert.equal(kutu.value, 'taslak', 'çalışma sürerken taslak korunmalı');
assert.equal(calistir.tiklama, 1);

// Eylem dışındaki tıklamalar yok sayılır.
tikla({ closest: () => null });
assert.equal(calistir.tiklama, 1);

console.log('bilge_yolac_mesaj_eylemleri_regressions: OK');
