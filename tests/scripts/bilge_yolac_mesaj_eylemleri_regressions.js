// Bilge Yolaç mesaj eylemleri davranış regresyonları: gerçek www/js/claude_code.js
// küçük bir sahte DOM üzerinde çalıştırılır. Doğrulananlar: eylem çubuğu
// işaretlemesi (kullanıcı: Düzenle + Kopyala; yanıt: Kopyala + Yeniden
// çalıştır; hata: yok), Düzenle'nin komutu kutuya alması, Kopyala'nın ortak
// pano yardımcısını kullanması, Yeniden çalıştır'ın önceki komutu mevcut
// Çalıştır düğmesiyle göndermesi ve çalışma sürerken hiçbir şey yapmaması.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
process.chdir(`${__dirname}/../..`);
const kaynak = fs.readFileSync('www/js/claude_code.js', 'utf8');

// --- Sahte belge ve Shiny ---------------------------------------------------
const tiklamaDinleyicileri = [];
let tus;
const belge = {
  addEventListener(tur, fn) { if (tur === 'click') tiklamaDinleyicileri.push(fn);
    if (tur === 'keydown') tus = fn; },
  querySelector() { return null; },
  querySelectorAll() { return []; },
  getElementById() { return null; }
};
const kopyalananlar = [];
const uyarilar = [];
const pencere = {
  confirm() { return false; },
  showToast(metin) { uyarilar.push(metin); },
  extractMessageTextFromNode(govde) { return govde.textContent; },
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
  const govde = { textContent: metin };
  return {
    dataset: { ccWorkdir: 'C:/A' },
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
const dizin = { value: "C:/A" };
const kap = { querySelector: (s) => (s === '.cc-prompt-input' ? kutu : s === '.cc-run-btn' ? calistir : s.includes('.cc-folder-popover') ? dizin : null) };
const kullanici = sahteMesaj('user', '  Satış dosyasını özetle (çğıİöşü)  ', kap);
const arada = sahteMesaj('error', 'Uyarı', kap, kullanici);
const yanit = sahteMesaj('assistant', 'Özet hazır.', kap, arada);

// Düzenle: komut kırpılarak kutuya alınır, girdi olayı ve odak verilir.
tikla(sahteDugme('duzenle', kullanici));
assert.equal(kutu.value, 'Satış dosyasını özetle (çğıİöşü)');
assert.deepEqual(kutu.olaylar, ['input']);
assert.equal(kutu.odak, 1);
assert.equal(calistir.tiklama, 0, 'Düzenle komutu çalıştırmamalı');
const odakTekrari = { key: 'Enter', repeat: true, target: kutu, preventDefault() { this.engellendi = true; } };
kutu.matches = s => s === '.cc-prompt-input';
tus(odakTekrari);
assert.ok(odakTekrari.engellendi);
tus({...odakTekrari, repeat: false});
assert.equal(kutu._ccOdakDevri, undefined);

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
assert.equal(kutu.odak, 2, 'Yeniden çalıştır odağı eski çıktıdan almalı');
const tekrar = { key: 'Enter', repeat: true, target: { matches: s => s.includes('.cc-prompt-input') },
  preventDefault() { this.engellendi = true; } };
tus(tekrar);
assert.ok(!tekrar.engellendi, 'Düz Enter satır eklemeye devam etmeli');
tekrar.target._ccGonderilen = kutu.value;
tus(tekrar);
assert.ok(tekrar.engellendi, 'Yeniden çalıştırma odağı kutuya taşıyınca basılı Enter taslağı değiştirmemeli');

// Çalışma sürerken (Çalıştır devre dışı) hiçbir şey değişmez.
kutu.value = 'taslak';
calistir.disabled = true;
tikla(sahteDugme('yeniden', yanit));
assert.equal(kutu.value, 'taslak', 'çalışma sürerken taslak korunmalı');
assert.equal(calistir.tiklama, 1);

// Düzenleme ve yeniden çalıştırma iptal edilince farklı taslak değişmez.
calistir.disabled = false;
tikla(sahteDugme('duzenle', kullanici));
tikla(sahteDugme('yeniden', yanit));
assert.equal(kutu.value, 'taslak');
assert.equal(calistir.tiklama, 1);
kutu.value = '';
dizin.value = 'C:/B';
tikla(sahteDugme('yeniden', yanit));
dizin.value = 'C:/A';
kullanici.dataset.ccProjeEksik = 'true';
tikla(sahteDugme('yeniden', yanit));
delete kullanici.dataset.ccProjeEksik;
kullanici.querySelector('.cc-message-body').textContent = '[[MERGEN-REDACTED]]';
tikla(sahteDugme('yeniden', yanit));
assert.equal(uyarilar.length, 3);
assert.equal(kutu.value, '');
assert.equal(calistir.tiklama, 1, 'yanlış proje veya maskeli komut gönderilmemeli');

// Eylem dışındaki tıklamalar yok sayılır.
tikla({ closest: () => null });
assert.equal(calistir.tiklama, 1);

console.log('bilge_yolac_mesaj_eylemleri_regressions: OK');

kutu.value = '';
tikla(sahteDugme('duzenle', sahteMesaj('user', 'X\u00a0', kap)));
assert.equal(kutu.value, 'X\u00a0');
