// Düşünce akışı davranışı: gerçek www/js/premium_reasoning.js küçük bir sahte DOM
// üzerinde çalıştırılır. Doğrulananlar: bekleme satırının aşamaları, gerçek metin
// gelince bloğa geçiş, yanıt başlarken bloğun yanıtın üstünde kapalı kalması,
// kullanıcının açtığı bloğun açık kalması, akışsız yanıtta ikinci blok eklenmemesi,
// bayat isteklerin yok sayılması ve yanıtsız biten isteğin iz bırakmaması.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const kaynak = fs.readFileSync(path.resolve(__dirname, '../../www/js/premium_reasoning.js'), 'utf8');

// --- Küçük sahte DOM: yalnız .sinif ve #kimlik seçicileri ----------------------
class Dugum {
  constructor(ad) {
    Object.assign(this, { ad, children: [], parentNode: null, nitelik: {}, className: '', id: '', metin: '', dinleyici: {},
      open: false, scrollTop: 0, scrollHeight: 0, clientHeight: 0 });
  }
  get isConnected() { let d = this; while (d.parentNode) d = d.parentNode; return d === belge.body; }
  get textContent() { return this.metin + this.children.map(c => c.textContent).join(''); }
  set textContent(v) { this.children.forEach(c => { c.parentNode = null; }); this.children = [];
    if (this.ad === '#text') this.metin = String(v); else { this.metin = ''; if (String(v)) this.appendChild(dugum('#text', { metin: String(v) })); } }
  get lastChild() { return this.children[this.children.length - 1] || null; }
  get length() { return this.metin.length; }
  deleteData(bas, adet) { this.metin = this.metin.slice(0, bas) + this.metin.slice(bas + adet); }
  appendChild(c) { return this.insertBefore(c, null); }
  insertBefore(c, once) {
    if (c.parentNode) c.parentNode.removeChild(c);
    this.children.splice(once ? this.children.indexOf(once) : this.children.length, 0, c);
    c.parentNode = this;
    return c;
  }
  removeChild(c) { this.children.splice(this.children.indexOf(c), 1); c.parentNode = null; return c; }
  contains(d) { while (d) { if (d === this) return true; d = d.parentNode; } return false; }
  setAttribute(k, v) { this.nitelik[k] = String(v); }
  removeAttribute(k) { delete this.nitelik[k]; }
  addEventListener(ad, f) { this.dinleyici[ad] = f; }
  focus() { belge.activeElement = this; }
  get classList() { return { contains: ad => this.className.split(' ').includes(ad) }; }
  uyar(s) { return s[0] === '#' ? this.id === s.slice(1) : this.className.split(' ').includes(s.slice(1)); }
  tumu(s) { return this.children.flatMap(c => (c.uyar(s) ? [c] : []).concat(c.tumu(s))); }
  querySelector(s) { return this.tumu(s)[0] || null; }
}
let belge, isleyici, saat, zamanlayici, api;

function dugum(ad, ozellik, cocuklar) {
  const d = Object.assign(new Dugum(ad), ozellik);
  (cocuklar || []).forEach(c => d.appendChild(c));
  return d;
}

// Zamanı elle ilerlet: süreli işler gerçek bekleme olmadan çalışır.
function ilerlet(ms) {
  const bitis = saat + ms;
  for (;;) {
    const sirada = [...zamanlayici.values()].filter(z => z.an <= bitis).sort((a, b) => a.an - b.an)[0];
    if (!sirada) break;
    saat = sirada.an;
    if (sirada.tekrar) sirada.an += sirada.sure; else zamanlayici.delete(sirada.no);
    sirada.is();
  }
  saat = bitis;
}

function kur() {
  saat = 1000; zamanlayici = new Map(); isleyici = {};
  let no = 0;
  const ekle = tekrar => (is, sure) => { no += 1; zamanlayici.set(no, { no, is, sure, tekrar, an: saat + sure }); return no; };
  const sil = n => zamanlayici.delete(n);
  belge = { body: new Dugum('body'), activeElement: null, createElement: ad => new Dugum(ad),
    createTextNode: v => dugum('#text', { metin: v }), getElementById: id => belge.body.querySelector('#' + id) };
  belge.body.appendChild(dugum('textarea', { id: 'user_input' }));
  const window = {};
  vm.runInNewContext(kaynak, { window, document: belge, console, Date: { now: () => saat },
    Shiny: { addCustomMessageHandler: (ad, f) => { isleyici[ad] = f; } },
    setTimeout: ekle(false), setInterval: ekle(true), clearTimeout: sil, clearInterval: sil });
  api = window.PremiumReasoning;
}

// Sunucunun çizdiği iki parça: bekleme kabuğu ve yanıt balonu.
function kabukEkle() {
  return belge.body.appendChild(dugum('div', { id: 'typing-animation-wrapper' }, [
    dugum('div', { className: 'ai-message' }, [
      dugum('div', { className: 'message-header' }, [dugum('div', { className: 'message-info' })])
    ])
  ]));
}
function balonEkle(kimlik, arsiv) {
  const kabuk = belge.getElementById('typing-animation-wrapper');
  if (kabuk) belge.body.removeChild(kabuk);
  const ic = [dugum('div', { className: 'message-header' })];
  if (arsiv) ic.push(dugum('details', { className: 'reasoning-block' }, [
    dugum('summary', { className: 'reasoning-summary' }),
    dugum('div', { className: 'reasoning-archive-body' }, [dugum('div', { className: 'reasoning-archive-text', metin: arsiv })])
  ]));
  ic.push(dugum('div', { className: 'message-content', id: kimlik }));
  return belge.body.appendChild(dugum('div', { id: 'message_wrapper_' + kimlik }, [dugum('div', { className: 'ai-message' }, ic)]));
}
const durum = () => belge.body.querySelector('.reasoning-status-text')?.textContent;
const bloklar = () => belge.body.tumu('.reasoning-block');
const metin = b => b.querySelector('.reasoning-archive-text').textContent;
const baslik = b => b.querySelector('.reasoning-summary-text').textContent;
const basla = (istek, simulated) => isleyici.premiumReasoningStart({ requestId: istek, simulated });
const dusun = (istek, delta) => isleyici.streamingReasoningDelta({ requestId: istek, delta });
const yanitla = (istek, id) => isleyici.premiumReasoningStreamStart({ requestId: istek, id });

// 1) Aşamalar başlığın altında ilerler, son aşamada kalır; süre görünür.
kur(); kabukEkle(); basla('r1', true);
assert.equal(durum(), 'Soru çözümleniyor');
assert.equal(belge.body.querySelector('.reasoning-status').parentNode.className, 'ai-message');
ilerlet(1900); assert.equal(durum(), 'Bağlam toplanıyor');
ilerlet(60000); assert.equal(durum(), 'Yanıt hazırlanıyor');
assert.equal(belge.body.querySelector('.reasoning-time').textContent, '1 dk 1 sn');
yanitla('r1', 'm1'); balonEkle('m1'); ilerlet(100);
assert.equal(bloklar().length, 0, 'düşünce metni olmayan yanıtta blok kalmaz');
api.onResetChatState(); assert.equal(api.getState(), 'idle'); assert.equal(zamanlayici.size, 0, 'sayaç açıkta kalmaz');

// 2) Aşamalı başlayan istekte gerçek metin gelirse blok kalıcıdır (yeniden açılınca görülenle aynı).
kur(); kabukEkle(); basla('r2', true);
dusun('r2', '\n'); assert.equal(bloklar().length, 0, 'boş metin blok açmaz');
dusun('r2', '\nİlk adım. '); dusun('r2', 'İkinci adım.\n');
assert.equal(durum(), undefined);
assert.equal(bloklar().length, 1);
assert.deepEqual([bloklar()[0].open, baslik(bloklar()[0]), metin(bloklar()[0])], [true, 'Düşünüyor', 'İlk adım. İkinci adım.\n']);
ilerlet(5000); assert.equal(baslik(bloklar()[0]), 'Düşünüyor', 'aşamalar durmuştur');
let balon = balonEkle('m2'); yanitla('r2', 'm2');
const siniflar = () => balon.querySelector('.ai-message').children.map(c => c.className);
assert.deepEqual(siniflar(), ['message-header', 'reasoning-block', 'message-content']);
assert.deepEqual([bloklar().length, bloklar()[0].open, baslik(bloklar()[0])], [1, false, 'Düşünce Akışı']);
dusun('r2', 'Son not.\n\n'); api.onResetChatState();
assert.equal(metin(bloklar()[0]), 'İlk adım. İkinci adım.\nSon not.');
assert.deepEqual(bloklar()[0].nitelik, {}, 'canlı işaret kalmaz');
assert.equal(bloklar()[0].querySelector('.reasoning-time'), null);
dusun('r2', 'geç kalan'); assert.equal(metin(bloklar()[0]).includes('geç kalan'), false);
assert.equal(api.getState(), 'idle');

// 3) Kullanıcının açık bıraktığı blok yanıt başlayınca kapanmaz.
kur(); kabukEkle(); basla('r3', false); assert.equal(durum(), 'Düşünüyor');
dusun('r3', 'Metin');
const tikla = b => { b.querySelector('.reasoning-summary').dinleyici.click(); b.open = !b.open; };
tikla(bloklar()[0]); tikla(bloklar()[0]);
balonEkle('m3'); yanitla('r3', 'm3');
assert.equal(bloklar()[0].open, true);

// 4) Akışsız yanıtta arşivi sunucu çizer; ikinci blok eklenmez.
kur(); kabukEkle(); basla('r4', false); dusun('r4', 'Metin');
balonEkle('m4', 'Metin'); yanitla('r4', 'm4'); dusun('r4', ' fazlası');
assert.deepEqual([bloklar().length, metin(bloklar()[0]), api.getState()], [1, 'Metin', 'idle']);

// 5) Balon geç çizilirse blok kısa süre sonra yerine oturur.
kur(); kabukEkle(); basla('r5', true); dusun('r5', 'Metin'); belge.body.removeChild(belge.getElementById('typing-animation-wrapper'));
yanitla('r5', 'm5'); assert.equal(bloklar().length, 0); balonEkle('m5'); ilerlet(50);
assert.equal(bloklar().length, 1);

// 6) Başka isteğin metni karışmaz; bekleme satırı hiç açılmamış istekte de blok oluşur.
kur(); kabukEkle(); basla('yeni', false); dusun('eski', 'sızan'); yanitla('eski', 'mx');
assert.deepEqual([bloklar().length, api.getState()], [0, 'preparing']);
kur(); dusun('r6', 'Metin'); balonEkle('m6'); yanitla('r6', 'm6');
assert.equal(metin(bloklar()[0]), 'Metin');

// 7) Yanıtsız durdurulan istek iz bırakmaz; odak yazma alanına döner.
kur(); kabukEkle(); basla('r7', false); dusun('r7', 'Metin');
bloklar()[0].querySelector('.reasoning-summary').focus(); api.onResetChatState();
assert.deepEqual([bloklar().length, belge.activeElement.id, zamanlayici.size], [0, 'user_input', 0]);

// 8) Kabuk hiç gelmezse deneme sonsuza kadar sürmez.
kur(); basla('r8', true); ilerlet(60000);
assert.ok(zamanlayici.size <= 1, 'yalnız süre sayacı kalabilir');

// 9) Tek satırlık görünüm: metin kapalı başlar, satırda düşüncenin sonu akar.
kur(); belge.body.className = 'dusunme-tek-satir'; kabukEkle(); basla('r9', false);
dusun('r9', 'a'.repeat(300)); dusun('r9', ' son söz ');
const canli = () => belge.body.querySelector('.reasoning-live-text');
assert.equal(bloklar()[0].open, false);
assert.deepEqual([canli().textContent.length <= 240, canli().textContent.endsWith('a son söz')], [true, true]);
assert.equal(belge.body.querySelector('.reasoning-live-line').nitelik['aria-hidden'], undefined);
assert.equal(belge.body.querySelector('.reasoning-summary').nitelik['aria-label'], 'Düşünüyor');
assert.equal(metin(bloklar()[0]).length, 309, 'blokta metnin tamamı durur');
balonEkle('m9'); yanitla('r9', 'm9');
assert.deepEqual([bloklar()[0].open, canli()], [false, null], 'biten blokta canlı satır kalmaz');
// Kullanıcının açtığı blok bu görünümde de açık kalır.
kur(); belge.body.className = 'dusunme-tek-satir'; kabukEkle(); basla('r10', false);
dusun('r10', 'Metin'); tikla(bloklar()[0]);
balonEkle('m10'); yanitla('r10', 'm10');
assert.equal(bloklar()[0].open, true);

// Geciken kabuk ve balon aynı istekle ilişkilendirilir.
kur(); basla('ilk', true); dusun('ilk', ' \n'); kabukEkle(); ilerlet(1900);
assert.equal(durum(), 'Bağlam toplanıyor');
api.onResetChatState(); api.onResetChatState(); kur();
basla('ikinci', false); dusun('ikinci', 'Gerekçe'); basla('ikinci', false);
kabukEkle(); ilerlet(120);
assert.equal(metin(bloklar()[0]), 'Gerekçe');
yanitla('ikinci', 'yanit'); ilerlet(120);
balon = balonEkle('yanit'); ilerlet(100);
assert.equal(metin(balon.querySelector('.reasoning-block')), 'Gerekçe');
assert.ok(!balon.querySelector('.message-content').textContent.includes('Gerekçe'));
api.onResetChatState(); basla('ucuncu', false); api.onResetChatState();
dusun('ikinci', 'geç kalan'); assert.equal(api.getState(), 'idle');

// Yeni istek bekleme paneli olmadan da yalnız kendi gerekçesini alır.
kur(); kabukEkle(); basla('onceki', false); dusun('onceki', 'Önceki');
balonEkle('b0'); yanitla('onceki', 'b0'); api.onResetChatState();
isleyici.premiumReasoningStart({ requestId: '  sonraki  ', panel: false });
dusun('onceki', 'geç kalan'); dusun('sonraki', 'Yeni gerekçe');
balon = balonEkle('b1'); yanitla('sonraki', 'b1'); ilerlet(100);
assert.equal(metin(balon.querySelector('.reasoning-block')), 'Yeni gerekçe');
// Erken biten yanıt sunucunun kısalttığı metni geciken balona aktarır.
kur(); kabukEkle(); basla('hizli', false); dusun('hizli', 'Gerekçe SON');
yanitla('hizli', 'h'); api.finalize({ requestId: 'hizli', id: 'h', reasoningTrace: 'Gerekçe' });
api.finalize({ requestId: 'eski', id: 'h', reasoningTrace: 'Eski' });
api.onResetChatState(); balonEkle('h'); ilerlet(150);
assert.deepEqual([metin(bloklar()[0]), api.getState(), zamanlayici.size], ['Gerekçe', 'idle', 0]);

// Akışsız yanıtta arşive odak ve kaydırma konumu birlikte geçer.
kur(); kabukEkle(); basla('arsiv', false); dusun('arsiv', 'Metin');
const panel = bloklar()[0];
panel.querySelector('.reasoning-summary').onfocus();
const alan = panel.querySelector('.reasoning-archive-body');
alan.scrollTop = 25; alan.scrollHeight = 500; alan.clientHeight = 40; alan.dinleyici.scroll();
belge.activeElement = belge.body;
balonEkle('son', 'Metin'); yanitla('arsiv', 'son');
assert.equal(bloklar()[0].querySelector('.reasoning-archive-body').scrollTop, 25);
assert.equal(belge.activeElement, bloklar()[0].querySelector('.reasoning-summary'));

// Canlı metin, kayıt adlarını biçimlendirmeden ve kod aralığını silmeden gösterir.
function metinSinamasi() {
  const ortam = { window: {} };
  for (const dosya of ['streaming_markdown_safety.js', 'markdown-parser.js']) {
    vm.runInNewContext(fs.readFileSync(path.resolve(__dirname, '../../www/js', dosya), 'utf8'), ortam);
  }
  const ciz = ortam.window.parseStreamingMarkdown;
  const ad = ciz('A &#91;İş&#93; &amp; B \\*Y\\* \\~Z\\~ \\`K\\` &lt;img&gt;');
  assert.doesNotMatch(ad, /<em>|<code|<img|&amp;#/);
  assert.match(ad, /&#96;K&#96;/);
  const aralik = ciz('Metin\n\n```r\nx <- 3\n```\n\n');
  assert.equal((aralik.match(/streaming-paragraph-gap/g) || []).length, 1);
  assert.match(aralik, /<pre/);
  assert.match(ciz('\\\\`değer`'), /<code class="inline-code">değer<\/code>/);
}
metinSinamasi();

// Başka yere tıklayan kullanıcıdan odak geri alınmaz.
kur(); kabukEkle(); basla('odak', false); dusun('odak', 'Gerekçe');
const tercihBasligi = bloklar()[0].querySelector('.reasoning-summary');
tercihBasligi.onfocus(); tercihBasligi.onblur({ relatedTarget: null });
belge.activeElement = belge.body;
balonEkle('tercih', 'Gerekçe'); yanitla('odak', 'tercih');
assert.equal(belge.activeElement, belge.body);

kur(); kabukEkle(); basla('ilk', false); dusun('ilk', 'Önceki düşünce');
yanitla('ilk', 'ilk-yanit'); api.onResetChatState(); balonEkle('ilk-yanit');
ilerlet(10); basla('ikinci', false); dusun('ikinci', 'Yeni düşünce');
assert.equal(metin(belge.getElementById('message_wrapper_ilk-yanit').querySelector('.reasoning-block')), 'Önceki düşünce');
// Son denemeden geç eklenen balon, sonlandırmada bir kez daha aranır.
kur(); kabukEkle(); basla('gec', false); dusun('gec', 'Açıklama');
belge.body.removeChild(belge.getElementById('typing-animation-wrapper'));
yanitla('gec', 'gec-balon'); ilerlet(2300); balonEkle('gec-balon');
api.finalize({requestId: 'gec', id: 'gec-balon'}); api.onResetChatState();
assert.equal(bloklar().length, 1);
assert.equal(metin(bloklar()[0]), 'Açıklama');

// Yanıt biterken aynı metnin düğümleri yerinde kalır, kullanıcının seçimi silinmez.
kur(); kabukEkle(); basla('secim', false); dusun('secim', 'Birinci adım'); dusun('secim', ' ve ikinci.\n\n');
balonEkle('secim-yanit'); yanitla('secim', 'secim-yanit'); ilerlet(100);
const secilenDugum = bloklar()[0].querySelector('.reasoning-archive-text').children[0];
api.finalize({ requestId: 'secim', id: 'secim-yanit', reasoningTrace: null });
assert.equal(secilenDugum.isConnected, true);
dusun('secim', ' geç parça');
api.finalize({ requestId: 'secim', id: 'secim-yanit', reasoningTrace: 'İkinci iz' });
assert.equal(metin(bloklar()[0]), 'Birinci adım ve ikinci.\n\n'.trimEnd(), 'ilk sonlandırma kalıcıdır');
api.onResetChatState();
assert.equal(secilenDugum.isConnected, true);
// Sunucu metni kısalttıysa arşiv yine güncellenir.
kur(); kabukEkle(); basla('kisa', false); dusun('kisa', 'Uzun düşünce');
balonEkle('kisa-yanit'); yanitla('kisa', 'kisa-yanit'); ilerlet(100);
api.finalize({ requestId: 'kisa', id: 'kisa-yanit', reasoningTrace: 'Uzun…' });
assert.equal(metin(bloklar()[0]), 'Uzun…');

// Sunucunun kendi durum satırıyla çizdiği kabuğa (görsel üretimi) ikinci satır eklenmez.
kur();
kabukEkle().querySelector('.ai-message').appendChild(dugum('div', { className: 'reasoning-status' }, [
  dugum('span', { className: 'reasoning-status-text', metin: 'Görsel oluşturuluyor...' })]));
basla('gorsel', true); ilerlet(6000);
assert.equal(belge.body.tumu('.reasoning-status').length, 1);
assert.equal(durum(), 'Görsel oluşturuluyor...');
assert.equal(zamanlayici.size, 0);
console.log('dusunce_akisi_davranisi: OK');
