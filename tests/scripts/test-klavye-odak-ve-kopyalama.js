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
  const baglam = vm.createContext({ window: {} });
  vm.runInContext(fs.readFileSync('www/js/liste_tablo.js', 'utf8'), baglam);
  vm.runInContext(`${kacisEslesme[0]}\n${sadeEslesme[0]}\n${sayiEslesme[0]}`, baglam);

  assert.equal(baglam.sadeMetin('Koşul: `x || y` ve `x | y`'), 'Koşul: x || y ve x | y');
  const ham = 'x2 ve x ** 2 ayrı ifadeler; x**2 üs alma işlemi.';
  const sade = baglam.sadeMetin(ham);
  assert.equal(sade.includes('x**2'), true, 'x**2 operatörü korunmalı');
  assert.equal(baglam.eslesmeSayisi(sade, 'x2'), 1, 'sahte ikinci x2 eşleşmesi oluşmamalı');
  assert.equal(baglam.sadeMetin('**kalın** ve `kod`'), 'kalın ve kod');
}

// 2. STT duraklatıldığında bekleyen 50 ms yeniden başlatma zamanlayıcısı iptal edilir.
function sttZamanlayiciTesti() {
  const kaynak = fs.readFileSync('www/js/stt_client.js', 'utf8');
  const kayitlar = [], kuyruk = new Map(), sesler = [];
  class Kaydedici {
    constructor() { kayitlar.push(this); }
    addEventListener(ad, fn) { this[ad + 'Olayi'] = fn; }
    start() { this.state = 'recording'; }
    stop() { this.state = 'inactive'; }
  }
  const okumalar = [];
  class Okuyucu {
    readAsDataURL() { this.result = 'data:audio/webm;base64,YQ=='; okumalar.push(this); }
  }
  const ctx = vm.createContext({
    window: {}, MediaRecorder: Kaydedici, FileReader: Okuyucu, Blob,
    Shiny: { addCustomMessageHandler() {}, setInputValue: (ad, veri) => sesler.push([ad, veri]) },
    setTimeout(fn, ms) { kuyruk.set(fn, ms); return fn; },
    clearTimeout(fn) { kuyruk.delete(fn); }
  });
  vm.runInContext(kaynak.replace('let stream = null;', 'let stream = { getTracks: () => [] };'), ctx);
  const istemci = ctx.window.STT_Client;
  istemci.startRecording('ses');
  const ilk = kayitlar[0];
  ilk.maxRMS = 1;
  istemci.stopRecording('ses');
  istemci.startRecording('ses');
  ilk.dataavailableOlayi({ data: new Blob(['a']) });
  ilk.stopOlayi();
  assert.equal(kayitlar.length, 1, 'okuma beklerken ikinci kayıt başlamamalı');
  okumalar.shift().onloadend();
  for (const [fn, ms] of kuyruk) if (ms === 50) { kuyruk.delete(fn); fn(); }
  ilk.stopOlayi();
  assert.deepEqual(sesler, [['ses-audio_chunk', 'YQ==']], 'geciken son paket tek kez iletilmeli');
  assert.deepEqual([...kuyruk.values()], [3000], 'eski kayıt yeni bir döngü kurmamalı');
  assert.equal(kayitlar[1].state, 'recording');
  const son = kayitlar[1];
  son.maxRMS = 1;
  istemci.finalize('ses', 9);
  son.dataavailableOlayi({ data: new Blob(['b']) });
  son.stopOlayi();
  son.stopOlayi();
  assert.equal(okumalar.length, 1, 'onay aynı parçayı iki kez okumamalı');
  const okuma = okumalar.shift();
  okuma.result = 'data:audio/webm;base64,Yg==';
  okuma.onloadend();
  okuma.onloadend();
  assert.deepEqual(sesler.map(x => x[1].veri || x[1]), ['YQ==', 'Yg=='], 'son ses sırasıyla ve tek kez gönderilmeli');
  assert.equal(sesler[1][1].token, 9);
  vm.runInContext(kaynak.replace('let stream = null;', 'let stream = { getTracks: () => [] };'), ctx);
  ctx.window.STT_Client.startRecording('ses');
  const olaylar = {};
  ctx.window.addEventListener = (ad, fn) => { olaylar[ad] = fn; };
  ctx.document = {};
  ctx.$ = ctx.window.jQuery = () => ({ on: (ad, fn) => { olaylar[ad] = fn; } });
  vm.runInContext(fs.readFileSync('www/js/audio_lifecycle_guard.js', 'utf8'), ctx);
  olaylar['shiny:disconnected']();
  assert.equal(kayitlar[2].state, 'inactive', 'bağlantı kesilince mikrofon kapanmalı');
  kayitlar[2].stopOlayi();
  assert.equal(sesler.length, 2);
  assert.equal(kuyruk.size, 0, 'pencere kapandıktan sonra yeni kayıt başlamamalı');
  // Yavaş okuma sırasında yeni kayıt sürer. Erken biten son parça sırasını bekler.
  vm.runInContext(kaynak.replace('let stream = null;', 'let stream = { getTracks: () => [] };'), ctx);
  const ses = ctx.window.STT_Client;
  ses.startRecording('ses');
  const ara = kayitlar.at(-1);
  ara.maxRMS = 1;
  for (const [fn, ms] of kuyruk) if (ms === 3000) { kuyruk.delete(fn); fn(); }
  ara.dataavailableOlayi({ data: new Blob(['a']) });
  ara.stopOlayi();
  for (const [fn, ms] of kuyruk) if (ms === 50) { kuyruk.delete(fn); fn(); }
  const bitis = kayitlar.at(-1);
  assert.notEqual(bitis, ara);
  assert.equal(bitis.state, 'recording');
  bitis.maxRMS = 1;
  ses.finalize('ses', 11);
  bitis.dataavailableOlayi({ data: new Blob(['b']) });
  bitis.stopOlayi();
  okumalar[1].result = 'data:audio/webm;base64,Yg==';
  okumalar[1].onloadend();
  assert.equal(sesler.length, 2);
  okumalar[0].onloadend();
  assert.equal(sesler[2][1], 'YQ==');
  assert.equal(sesler[3][1].token, 11);
  assert.equal(sesler[3][1].veri, 'Yg==');
  assert.equal(kuyruk.size, 0);
  // İzin beklerken duraklatıp sürdürme ve gönderimden sonra gelen izin.
  let izin, kapatilan = 0;
  const dugme = { disabled: false };
  const durum = { classList: { remove() {} } };
  const modal = { querySelector: s => s === '.stt-status' ? durum : dugme };
  const akis = { getAudioTracks: () => [], getTracks: () => [{ stop() { kapatilan++; } }] };
  delete ctx.window.jQuery;
  ctx.document.getElementById = () => ({ closest: () => modal, querySelectorAll: () => [] });
  ctx.navigator = { mediaDevices: { getUserMedia: () => ({
    then(fn) { izin = fn; return { catch() {} }; }
  }) } };
  ctx.window.AudioContext = class {
    createAnalyser() { return { frequencyBinCount: 128, getByteFrequencyData() {} }; }
    createMediaStreamSource() { return { connect() {} }; }
    close() {}
  };
  ctx.setInterval = ctx.clearInterval = ctx.requestAnimationFrame = ctx.cancelAnimationFrame = () => {};
  ses.init({ barsId: 'ses', nsPrefix: 'ses' });
  ses.stopRecording('ses');
  ses.startRecording('ses');
  izin(akis);
  assert.equal(dugme.disabled, false);
  assert.equal(kayitlar.at(-1).state, 'recording');
  const duran = kayitlar.at(-1);
  duran.maxRMS = 1;
  ses.stopRecording('ses', 'dur-2-1');
  duran.dataavailableOlayi({ data: new Blob(['b']) });
  duran.stopOlayi();
  okumalar.at(-1).onloadend();
  assert.equal(sesler.at(-1)[1].token, 'dur-2-1');
  ses.stopAndCleanup('ses');
  const adet = kayitlar.length;
  ses.init({ barsId: 'ses', nsPrefix: 'ses' });
  ses.finalize('ses', 12);
  izin(akis);
  assert.equal(kayitlar.length, adet);
  assert.equal(kapatilan, 2);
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
