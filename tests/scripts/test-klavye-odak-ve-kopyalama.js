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
  const dosya = '[GÖRSEL:rapor.png] Diğer dosya: `rapor`.txt';
  assert.equal(baglam.sadeMetin(dosya, 'rapor.'), dosya);
  assert.equal(baglam.sadeMetin('**kalın**', 'kalın'), 'kalın');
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
  // Okuma tamamlanmadan duraklat ve sürdür. İkinci parça ilkini geçemez.
  let aygitKaybi;
  akis.getAudioTracks = () => [{ addEventListener(ad, fn) { if (ad === 'ended') aygitKaybi = fn; } }];
  const baslat = () => {
    ses.init({ barsId: 'ses', nsPrefix: 'ses' });
    izin(akis);
    okumalar.length = sesler.length = 0;
  };
  function bitir(kayit) {
    kayit.maxRMS = 1;
    kayit.dataavailableOlayi({ data: new Blob(['ses']) });
    kayit.stopOlayi();
  }
  function zaman(ms) {
    const is = [...kuyruk].find(x => x[1] === ms)?.[0];
    assert.ok(is, 'zamanlayıcı kurulmuş olmalı');
    kuyruk.delete(is);
    is();
  }
  function bol() {
    zaman(3000);
    bitir(kayitlar.at(-1));
    zaman(50);
  }
  baslat();
  bol();
  ses.stopRecording('ses', 'dur-3-1');
  bitir(kayitlar.at(-1));
  ses.startRecording('ses');
  assert.equal(kayitlar.at(-1).state, 'recording', 'önceki iki okuma sürerken mikrofon etkin olmalı');
  ses.stopRecording('ses', 'dur-3-3');
  bitir(kayitlar.at(-1));
  ses.startRecording('ses');
  assert.notEqual(durum.textContent, 'Dinleniyor', 'okuma sınırında dinleme durumu gösterilmemeli');
  okumalar[2].onloadend();
  okumalar[1].onloadend();
  assert.equal(sesler.length, 0);
  okumalar[0].onloadend();
  assert.deepEqual(sesler.map(x => x[1].token), [undefined, 'dur-3-1', 'dur-3-3']);
  assert.equal(kayitlar.filter(k => k.state === 'recording').length, 1);

  // Üç bekleyen kayıt temizlenince eski okumalara yeni onay verilmez.
  baslat();
  for (const jeton of [1, 3, 5]) {
    ses.stopRecording('ses', jeton);
    bitir(kayitlar.at(-1));
    if (jeton < 5) ses.startRecording('ses');
  }
  ses.clearRecording('ses', 'yeni');
  ses.startRecording('ses');
  ses.finalize('ses', 20);
  const yeni = kayitlar.at(-1);
  yeni.dataavailableOlayi({ data: new Blob(['yeni']) });
  yeni.stopOlayi();
  assert.equal(okumalar.length, 4, 'Ölçümsüz dolu parça okunmalı');
  okumalar.slice(0, 3).forEach(x => x.onloadend());
  assert.equal(sesler.length, 0);
  okumalar[3].onloadend();
  assert.equal(sesler[0][1].token, 20);

  baslat();
  aygitKaybi();
  bitir(kayitlar.at(-1));
  okumalar[0].onloadend();
  ses.stopRecording('ses', 21);
  assert.equal(sesler.at(-1)[1].ok, false);
  ses.finalize('ses', 22);
  assert.equal(sesler.at(-1)[1].ok, false);

  // İlk sessiz örnek tek başına konuşmayı geçersiz kılmaz.
  baslat();
  const eksikOlcum = kayitlar.at(-1);
  eksikOlcum.maxRMS = 0;
  ses.finalize('ses', 23);
  eksikOlcum.dataavailableOlayi({ data: new Blob(['a'.repeat(48000)]) });
  eksikOlcum.stopOlayi();
  assert.equal(okumalar.length, 1);
  okumalar[0].onloadend();
  baslat();
  for (let i = 0; i < 2; i++) {
    const bozuk = kayitlar.at(-1);
    bozuk.errorOlayi();
    bozuk.state = 'inactive';
    bitir(bozuk);
    if (!i) zaman(50);
  }
  assert.equal(kuyruk.size, 0);
  assert.equal(dugme.disabled, true);

  // Kayıtçı hatasından sonra eski zamanlayıcı sıradaki hata sonucunu ezemez.
  baslat();
  bol();
  const eskiZaman = [...kuyruk.keys()][0];
  const hatali = kayitlar.at(-1);
  hatali.errorOlayi();
  hatali.state = 'inactive';
  bitir(hatali);
  eskiZaman();
  zaman(50);
  okumalar[0].onloadend();
  assert.equal(kayitlar.at(-1).state, 'recording');
  ses.finalize('ses', 18);
  bitir(kayitlar.at(-1));
  okumalar[1].onloadend();
  assert.equal(sesler.at(-1)[1].ok, false);

  // Başarılı son kayıt, önceki okuma hatasını örtemez.
  baslat();
  bol();
  ses.finalize('ses', 19);
  bitir(kayitlar.at(-1));
  okumalar[1].onloadend();
  okumalar[0].result = null;
  okumalar[0].onloadend();
  assert.equal(sesler.length, 1);
  assert.equal(sesler[0][1].token, 19);
  assert.equal(sesler[0][1].veri, 'YQ==');
  assert.equal(sesler[0][1].ok, false);

  // Aygıt kaybında önceden tamamlanan kayıt teslim edilir. İptalde ise düşer.
  baslat();
  bol();
  aygitKaybi();
  bitir(kayitlar.at(-1));
  okumalar[0].onloadend();
  assert.equal(sesler[0][1], 'YQ==');
  assert.equal(durum.textContent, 'Mikrofon kapalı');
  const eskiOkuma = okumalar[1];
  ses.stopAndCleanup('ses');
  baslat();
  eskiOkuma.onloadend();
  assert.equal(sesler.length, 0);
  assert.equal(kayitlar.at(-1).state, 'recording');
  ses.stopAndCleanup('ses');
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
