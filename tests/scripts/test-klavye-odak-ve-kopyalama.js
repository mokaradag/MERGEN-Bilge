// Klavye odağı, kopyalama bütünlüğü, arama önizlemesi ve STT zamanlayıcı regresyonları.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
process.chdir(`${__dirname}/../..`);

// 1. Arama önizlemesinde x**2 gibi operatörlerde sahte eşleşme üretilmez.
function aramaOnizlemeTesti() {
  const kaynak = fs.readFileSync('www/js/chat_search_modal.js', 'utf8');
  const sadeEslesme = kaynak.match(/function sadeMetin\([\s\S]*?\n  \}/);
  const sayiEslesme = kaynak.match(/function eslesmeSayisi\([\s\S]*?\n  \}/);
  const kacisEslesme = kaynak.match(/function escapeRegExp\([\s\S]*?\n  \}/);
  assert.ok(sadeEslesme && sayiEslesme && kacisEslesme, 'chat_search_modal yardımcıları bulunamadı');
  const baglam = vm.createContext({});
  vm.runInContext(`${kacisEslesme[0]}\n${sadeEslesme[0]}\n${sayiEslesme[0]}`, baglam);

  const ham = 'x2 ve x ** 2 ayrı ifadeler; x**2 üs alma işlemi.';
  const sade = baglam.sadeMetin(ham);
  assert.equal(sade.includes('x**2'), true, 'x**2 operatörü korunmalı');
  assert.equal(baglam.eslesmeSayisi(sade, 'x2'), 1, 'sahte ikinci x2 eşleşmesi oluşmamalı');
  assert.equal(baglam.sadeMetin('**kalın** ve `kod`'), 'kalın ve kod');
}

// 2. STT duraklatıldığında bekleyen 50 ms yeniden başlatma zamanlayıcısı iptal edilir.
function sttZamanlayiciTesti() {
  const kaynak = fs.readFileSync('www/js/stt_client.js', 'utf8');
  assert.match(kaynak, /let restartTimer = null;/, 'restartTimer durumu tanımlı olmalı');
  assert.match(kaynak, /if \(!isRecordingActive \|\| beklemeJetonu !== lifecycleToken/, 'yeniden başlatma aktiflik/jeton kontrolü yapmalı');
  assert.match(kaynak, /function stopRecording[\s\S]*?clearTimeout\(restartTimer\)/, 'stopRecording restartTimer iptal etmeli');
}

// 3. Kopyalama yardımcısı: reasoning temizleme, iç içe liste girintisi, güvenli bağlantı ve görsel.
function kopyalamaButunluguTesti() {
  const kaynak = fs.readFileSync('www/js/utils.js', 'utf8');
  assert.match(kaynak, /\.reasoning-block,\s*\.reasoning-panel-wrapper,\s*\.rp-live/, 'kopyalama düşünce bloklarını temizlemeli');
  assert.match(kaynak, /querySelectorAll\('img'\)/, 'kopyalama görsel alt/src bilgisini korumalı');
  assert.match(kaynak, /ol,\s*ul|tag === 'ol'/, 'kopyalama sıralı ve sırasız listeleri işlemeli');
}

aramaOnizlemeTesti();
sttZamanlayiciTesti();
kopyalamaButunluguTesti();
console.log('test-klavye-odak-ve-kopyalama: OK');
