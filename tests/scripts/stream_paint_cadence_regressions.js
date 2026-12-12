// Yoğun delta akışı, çizimi son pakete dek ertelememeli.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
let zaman = 0;
let sayac = 0;
const timers = new Map();
const icerik = { textContent: '' };
const mesaj = { dataset: {}, querySelector: () => icerik };
const handlers = {};
const dugmeler = ['like-btn', 'dislike-btn', 'copy'].map(ad => ({
  matches: secici => secici.includes('.' + ad), classList: { remove() {} }, style: {}
}));
const kutu = { querySelector: () => null, querySelectorAll: () => dugmeler };
let kaydirmaSayisi = 0;
const pencere = {
  isNearBottom: true,
  smartScrollToBottom: () => { kaydirmaSayisi++; },
  setTimeout: (fn, ms) => { const id = ++sayac; timers.set(id, { fn, at: zaman + ms }); return id; }
};
const baglam = vm.createContext({
  window: pencere,
  document: { getElementById: id => id === 'cevap' ? mesaj : id === 'message_wrapper_cevap' ? kutu : null },
  Shiny: { addCustomMessageHandler: (ad, fn) => { handlers[ad] = fn; } },
  clearTimeout: id => timers.delete(id),
  $: () => ({ ready: fn => fn() })
});
vm.runInContext(fs.readFileSync(path.resolve(__dirname, '../../www/js/streaming_manager.js'), 'utf8'), baglam);
const ilerle = hedef => {
  for (;;) {
    const next = Array.from(timers).sort((a, b) => a[1].at - b[1].at)[0];
    if (!next || next[1].at > hedef) break;
    timers.delete(next[0]);
    zaman = next[1].at;
    next[1].fn();
  }
  zaman = hedef;
};
handlers.initStreamingMessage({ id: 'cevap', requestId: 'istek' });
for (let ms = 0; ms <= 40; ms += 5) {
  ilerle(ms);
  handlers.streamingDelta({ id: 'cevap', requestId: 'istek', delta: 'ç' });
  if (ms === 20) {
    assert.equal(icerik.textContent, 'ç'.repeat(4), 'sürekli delta ilk çizimi ertelememeli');
    assert.equal(kaydirmaSayisi, 1, 'alttaki kullanıcı ilk çizimi izlemeli');
    pencere.isNearBottom = false;
  }
  if (ms === 40) {
    assert.equal(icerik.textContent, 'ç'.repeat(8), 'yukarı kaydırmak çizimi durdurmamalı');
    assert.equal(kaydirmaSayisi, 1, 'geçmişi okurken çizim konumu değiştirmemeli');
  }
  assert.ok(timers.size <= 1, 'en çok bir çizim beklemeli');
}
handlers.finalizeStreamingMessage({ id: 'cevap', requestId: 'istek', html: '<p>tamam</p>' });
assert.deepEqual(dugmeler.map(d => d.disabled), [true, true, false], 'kayıt sürerken yalnız geri bildirim bekler');
ilerle(100);
assert.equal(timers.size, 0, 'sonradan gelen zamanlayıcı nihai yanıtı değiştirmemeli');
assert.equal(mesaj.innerHTML, '<p>tamam</p>');
assert.equal(kaydirmaSayisi, 1, 'nihai çizim de geçmiş okuma konumunu korumalı');
console.log('stream_paint_cadence_regressions: OK');
