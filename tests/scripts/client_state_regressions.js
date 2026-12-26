const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
process.chdir(`${__dirname}/../..`);
const root = path.resolve(__dirname, '../..');

function surface() {
  const storage = new Map();
  const events = new Map();
  const messages = new Map();
  const sent = [];
  let timers = [];
  let connected = false;
  function element(attrs = {}) {
    const classes = new Set();
    return {
      style: { setProperty: () => {}, removeProperty: () => {} }, dataset: {}, disabled: false, offsetParent: {},
      classList: { add: (...x) => x.forEach(v => classes.add(v)), remove: (...x) => x.forEach(v => classes.delete(v)),
        contains: x => classes.has(x), toggle: (x, on) => on ? classes.add(x) : classes.delete(x) },
      getAttribute: x => attrs[x], setAttribute: (x, v) => { attrs[x] = v; }, removeAttribute: x => delete attrs[x],
      querySelector: () => null, querySelectorAll: () => [], contains: () => false, focus: () => {}, blur: () => {}
    };
  }
  const document = {
    readyState: 'loading', activeElement: null, body: element(),
    addEventListener: () => {}, getElementById: () => null,
    querySelector: () => null, querySelectorAll: () => [],
    createElement: () => element()
  };
  function jquery(target) {
    return {
      ready: fn => fn(),
      on: (name, selector, fn) => {
        const key = name + (typeof selector === 'string' ? ':' + selector : '');
        events.set(key, [...(events.get(key) || []), fn || selector]);
      },
      off: name => events.delete(name), attr: name => target.getAttribute(name)
    };
  }
  const localStorage = { getItem: key => storage.get(key) ?? null, setItem: (key, v) => storage.set(key, v), removeItem: key => storage.delete(key) };
  const Shiny = { shinyapp: { isConnected: () => connected }, setInputValue: (id, value) => sent.push({ id, value }),
    addCustomMessageHandler: (id, fn) => messages.set(id, fn) };
  const context = vm.createContext({ document, localStorage, Shiny, console, Date, $: jquery,
    setTimeout: (fn, ms) => { const t = { fn, ms }; timers.push(t); return t; },
    clearTimeout: t => { timers = timers.filter(x => x !== t); }, setInterval: () => 1, clearInterval: () => {},
    requestAnimationFrame: fn => fn(), matchMedia: () => ({ matches: true }) });
  context.window = context;
  context.jQuery = jquery;
  return {
    context, messages, sent, storage, events,
    load: name => vm.runInContext(fs.readFileSync(path.join(root, 'www/js', name), 'utf8'), context),
    tick: () => { const pending = timers; timers = []; pending.forEach(x => x.fn()); },
    trigger: name => {
      for (const [key, handlers] of [...events]) {
        if (key.split('.')[0] === name) [...handlers].forEach(fn => fn());
      }
    },
    connect: () => { connected = true; },
    initialized: () => {
      for (const [key, handlers] of [...events]) {
        if (key.split('.')[0] === 'shiny:sessioninitialized') [...handlers].forEach(fn => fn());
      }
    }
  };
}

// Aynı tercih sürüm artırmaz; bekleyen açık seçim geçerli kalır.
{
  const s = surface();
  s.load('api_key_choice_modal.js');
  const key = 'api_key_onboarding_suppressed.user-a';
  s.storage.set(key, JSON.stringify({ v: '', n: 4 }));
  const remember = s.messages.get('mergenApiKeyChoiceRemember');
  remember({ userTag: 'user-a', source: 'personal', base: 4 });
  assert.equal(JSON.parse(s.storage.get(key)).n, 4);
  remember({ userTag: 'user-a', source: 'default', base: 4 });
  assert.deepEqual(JSON.parse(s.storage.get(key)), { v: 'default', n: 5 });
  remember({ userTag: 'user-a', source: 'clear', base: 4 });
  assert.deepEqual(JSON.parse(s.storage.get(key)), { v: 'default', n: 5 });
}

// Deneyim modu ekranı: kayıtlı mod seçili açılır, Başla tek kez gönderir,
// persona yalnız Bütünleşik modda iletilir; Shiny yokken bağlantıda gönderilir;
// Görünüm seçimi uygulama temasını MergenTheme ile değiştirir.
function modEkrani({ shinyHazir = true, kayit = null, tema = 'dark' } = {}) {
  const storage = new Map();
  if (kayit) storage.set('mergen_settings', JSON.stringify(kayit));
  const sent = [];
  const jq = new Map();
  const dinleyiciler = {};
  const isleyiciler = new Map();
  function dugum(attrs = {}, siniflar = []) {
    const cls = new Set(siniflar);
    const n = {
      attrs, tabIndex: 0, textContent: '', hidden: true, parentNode: null, children: [],
      classList: { add: c => cls.add(c), remove: c => cls.delete(c), contains: c => cls.has(c),
        toggle: (c, on) => { const v = on === undefined ? !cls.has(c) : on; if (v) cls.add(c); else cls.delete(c); return v; } },
      getAttribute: k => (k in attrs ? attrs[k] : null), setAttribute: (k, v) => { attrs[k] = String(v); },
      removeAttribute: k => { delete attrs[k]; }, focus: () => {}, offsetParent: {}, querySelector: () => null,
      closest: sec => (sec.split(',').some(x => cls.has(x.trim().slice(1))) ? n : null)
    };
    return n;
  }
  const modlar = ['odak', 'denge', 'kesif'].map(m => dugum({ 'data-mode': m }, ['mb-mod-secenek']));
  const personalar = ['emre', 'selin'].map(c => dugum({ 'data-character': c, 'data-ad': c }, ['mb-mod-persona']));
  const temalar = ['dark', 'light'].map(t => dugum({ 'data-tema': t }, ['mb-mod-tema']));
  const temaCagrilari = [];
  let gecerliTema = tema;
  const basla = dugum({}, ['mb-mod-basla']);
  const gec = dugum({}, ['mb-mod-gec']);
  gec.hidden = true;
  const kap = dugum({}, ['mb-mod-persona-kap']);
  const bildirim = dugum();
  const ekran = dugum({ 'data-ozellikler': '{"odak":[],"denge":["takip"],"kesif":["takip","ses"]}' });
  ekran.addEventListener = (ad, fn) => { dinleyiciler[ad] = fn; };
  ekran.querySelectorAll = sec => (sec === '.mb-mod-secenek' ? modlar : sec === '.mb-mod-persona' ? personalar
    : sec === '.mb-mod-tema' ? temalar : []);
  ekran.querySelector = sec => (sec === '.mb-mod-gec' ? gec : sec === '.mb-mod-not' ? bildirim : sec === '.mb-mod-persona-kap' ? kap
    : sec === '.mb-mod-secenek.mb-secili' ? modlar.find(m => m.classList.contains('mb-secili')) || null : null);
  const body = dugum();
  body.appendChild = n => { n.parentNode = body; };
  const kok = dugum();
  const document = { body, documentElement: kok, readyState: "loading", addEventListener() {}, querySelector: () => null, getElementById: id => (id === 'mb-mod-ekrani' ? ekran : null) };
  const jquery = () => ({ one: (ad, fn) => jq.set(ad, fn), on(ad, fn) { jq.set(ad, fn); return this; } });
  const ctx = vm.createContext({
    document, console, Date, JSON, Object, Array, addEventListener() {},
    localStorage: { getItem: k => storage.get(k) ?? null, setItem: (k, v) => storage.set(k, v) },
    Shiny: shinyHazir ? { setInputValue: (id, value) => sent.push({ id, value }), addCustomMessageHandler: (ad, fn) => isleyiciler.set(ad, fn) } : undefined,
    jQuery: jquery, requestAnimationFrame: fn => fn(),
    setTimeout: fn => { ctx.sureDoldu = fn; return 1; }, clearTimeout: () => {},
    matchMedia: () => ({ matches: true }),
    MergenTheme: {
      get: () => gecerliTema,
      set: (t, ops) => { temaCagrilari.push({ t, ops }); gecerliTema = t; return t; }
    }
  });
  ctx.window = ctx;
  vm.runInContext(fs.readFileSync('www/js/startup_mode_screen.js', 'utf8'), ctx);
  const tikla = n => dinleyiciler.click({ target: n });
  const kopruyuYukle = () => {
    vm.runInContext(fs.readFileSync('www/js/theme_manager.js', 'utf8'), ctx);
    return isleyiciler.get('saveSettings');
  };
  return { ctx, sent, storage, jq, kopruyuYukle, modlar, personalar, temalar, temaCagrilari, basla, gec, kap, ekran, tikla };
}
{
  const e = modEkrani({ kayit: { experience_mode_chosen: true, experience_mode: 'kesif', selected_character: 'selin' } });
  assert.equal(e.ctx.MergenModEkrani.gerekliMi(), true);
  e.ctx.MergenModEkrani.goster();
  assert.equal(e.ekran.hidden, false);
  assert.equal(e.modlar.at(2).getAttribute('aria-checked'), 'true', 'kayıtlı mod seçili açılmalı');
  assert.equal(e.personalar.at(1).getAttribute('aria-checked'), 'true', 'kayıtlı persona seçili açılmalı');
  assert.equal(e.kap.getAttribute('inert'), null, 'Bütünleşik modda persona satırı etkin olmalı');
  e.tikla(e.modlar.at(1));
  assert.equal(e.kap.getAttribute('inert'), '', 'diğer modlarda persona satırı devre dışı kalmalı');
  assert.equal(e.modlar.at(1).tabIndex, 0);
  assert.equal(e.modlar.at(2).tabIndex, -1);
  e.tikla(e.basla);
  e.tikla(e.basla);
  const secim = e.sent.filter(x => x.id === 'selected_experience_mode');
  assert.equal(secim.length, 1, 'Başla tek kez göndermeli');
  assert.equal(secim.at(0).value.mode, 'denge');
  assert.equal(secim.at(0).value.character, null, 'persona yalnız Bütünleşik modda iletilir');
  assert.equal(e.sent.filter(x => x.id === 'explore_preheat_initial_greeting').length, 0);
  assert.equal(JSON.parse(e.storage.get('mergen_settings')).experience_mode, 'kesif', 'sunucu yanıtından önce kayıt değişmemeli');
  const kaydet = e.kopruyuYukle();
  const etkin = { experience_mode_chosen: true, experience_mode: 'denge', selected_character: 'selin',
    enable_tts_audio: false, enable_background_music: true, enable_ai_expert: false, enable_followups: true };
  const yaz = e.ctx.localStorage.setItem;
  e.ctx.localStorage.setItem = () => { throw Error('depolama dolu'); };
  kaydet(etkin);
  assert.equal(e.ctx.MergenModEkrani.gerekliMi(), true, 'başarısız kayıt yeniden denenebilmeli');
  assert.equal(e.sent.some(x => x.id === 'startup_mode_screen'), false);
  e.ctx.localStorage.setItem = yaz;
  e.tikla(e.basla);
  kaydet(etkin);
  const ayar = JSON.parse(e.storage.get('mergen_settings'));
  assert.deepEqual(ayar, etkin);
  assert.equal(e.sent.find(x => x.id === 'startup_mode_screen').value.goster, false);
  assert.equal(ayar.experience_mode_chosen, true);
  assert.equal(ayar.experience_mode, 'denge');
  assert.equal(e.ctx.MergenModEkrani.gerekliMi(), false, 'seçimden sonra ekran yeniden gerekmez');
}
{
  const e = modEkrani();
  e.ctx.MergenModEkrani.goster();
  e.tikla(e.basla);
  e.tikla(e.gec);
  assert.equal(e.sent.some(x => x.id === 'startup_mode_screen'), false, 'sunucu onayı olmadan geçilemez');
  const kaydet = e.kopruyuYukle();
  e.ctx.localStorage.setItem = () => { throw Error('depolama kapalı'); };
  kaydet({ experience_mode_chosen: true, experience_mode: 'denge' });
  assert.equal(e.gec.hidden, false);
  e.tikla(e.gec);
  e.tikla(e.gec);
  assert.equal(e.sent.filter(x => x.id === 'startup_mode_screen' && !x.value.goster).length, 1);
  assert.equal(e.storage.has('mergen_settings'), false);
}
{
  const e = modEkrani({ shinyHazir: false });
  e.ctx.MergenModEkrani.goster();
  assert.equal(e.modlar.at(1).getAttribute('aria-checked'), 'true', 'varsayılan mod Dinamik olmalı');
  e.tikla(e.modlar.at(2));
  e.tikla(e.basla);
  assert.equal(e.sent.length, 0);
  const sent = [];
  e.ctx.Shiny = { setInputValue: (id, value) => sent.push({ id, value }) };
  e.jq.get('shiny:connected')();
  e.jq.get('shiny:connected')();
  const secim = sent.filter(x => x.id === 'selected_experience_mode');
  assert.equal(secim.length, 1, 'bağlantı olayı yinelense de seçim bir kez gönderilmeli');
  assert.equal(secim.at(0).value.mode, 'kesif');
  assert.equal(secim.at(0).value.character, 'emre', 'kayıt yoksa ilk persona seçilir');
}
{
  for (const kayit of [{ skip_intro: true }, { experience_mode: 'kesif' }]) {
    assert.equal(modEkrani({ kayit }).ctx.MergenModEkrani.gerekliMi(), false, 'eski tercih korunmalı');
  }
  const e = modEkrani();
  e.ctx.MergenModEkrani.goster();
  e.tikla(e.basla);
  e.jq.get('shiny:disconnected')();
  assert.equal(e.storage.has('mergen_settings'), false, 'bağlantı kesilince tamamlanma işareti yazılmamalı');
  e.tikla(e.basla);
  assert.equal(e.sent.filter(x => x.id === 'selected_experience_mode').length, 2, 'yeniden denemeye izin verilmeli');
}
{
  const e = modEkrani({ tema: 'light' });
  e.ctx.MergenModEkrani.goster();
  assert.equal(e.temalar.at(1).getAttribute('aria-checked'), 'true', 'geçerli tema seçili açılmalı');
  assert.equal(e.temaCagrilari.length, 0, 'açılışta tema değiştirilmemeli');
  e.tikla(e.temalar.at(0));
  assert.deepEqual(e.temaCagrilari.map(x => x.t), ['dark'], 'Koyu seçimi temayı uygulamalı');
  assert.equal(e.temaCagrilari.at(0).ops.persist, true, 'tema seçimi kalıcı olmalı');
  assert.equal(e.temalar.at(0).getAttribute('aria-checked'), 'true');
  assert.equal(e.temalar.at(1).getAttribute('aria-checked'), 'false');
}
// İlk temizleme sürümlü mezar taşı bırakır; eski yazım geri gelemez.
{
  const s = surface();
  s.load('api_key_choice_modal.js');
  const key = 'api_key_onboarding_suppressed.user-a';
  const remember = s.messages.get('mergenApiKeyChoiceRemember');
  remember({ userTag: 'user-a', source: 'clear', base: 0 });
  assert.deepEqual(JSON.parse(s.storage.get(key)), { v: '', n: 1 });
  remember({ userTag: 'user-a', source: 'default', base: 0 });
  assert.deepEqual(JSON.parse(s.storage.get(key)), { v: '', n: 1 });
}
// jQuery aynı olaydaki tüm dinleyicileri korur.
{
  const s = surface();
  let called = 0;
  s.context.$(s.context.document).on('sample.test', () => called++);
  s.context.$(s.context.document).on('sample.test', () => called++);
  s.trigger('sample');
  assert.equal(called, 2);
}
{
  const s = surface();
  s.load('api_key_choice_modal.js');
  const key = 'api_key_onboarding_suppressed.user-a';
  s.storage.set(key, JSON.stringify({ v: '', n: 4 }));
  const read = s.context.localStorage.getItem;
  let reads = 0;
  s.context.localStorage.getItem = name => {
    if (name === key && ++reads === 2) s.storage.set(key, JSON.stringify({ v: 'default', n: 5 }));
    return read(name);
  };
  s.messages.get('mergenApiKeyChoiceRemember')({ userTag: 'user-a', source: 'personal', base: 4, resultInputId: 'ack' });
  assert.deepEqual(JSON.parse(s.storage.get(key)), { v: 'default', n: 5 });
  assert.equal(s.sent.find(x => x.id === 'ack').value.ok, false);
}
{
  const e = modEkrani({});
  e.personalar.splice(0);
  e.ctx.MergenModEkrani.goster();
  e.tikla(e.modlar.at(2));
  let bagli = false;
  e.ctx.Shiny.shinyapp = { isConnected: () => bagli };
  e.tikla(e.basla);
  assert.equal(e.ekran.getAttribute('aria-busy'), null);
  assert.equal(e.gec.hidden, true);
  bagli = true;
  e.tikla(e.basla);
  assert.equal(e.ekran.getAttribute('aria-busy'), 'true');
  e.ctx.MergenModEkrani.kayitSonucu(true, { experience_mode: 'denge' });
  assert.equal(e.ekran.getAttribute('aria-busy'), 'true');
  e.ctx.MergenModEkrani.kayitSonucu(true, { experience_mode: 'kesif', selected_character: 'emre' });
  assert.equal(e.ekran.getAttribute('aria-busy'), null);
  assert.equal(e.sent.filter(x => x.id === 'selected_experience_mode').length, 1);
  assert.equal(e.sent.filter(x => x.id === 'startup_mode_screen' && !x.value.goster).length, 1);
}

{
  const e = modEkrani();
  e.ctx.MergenModEkrani.goster();
  e.tikla(e.basla);
  e.ctx.sureDoldu();
  assert.equal(e.gec.hidden, true, 'onaysız seçimle devam edilemez');
  e.tikla(e.basla);
  assert.equal(e.sent.filter(x => x.id === 'selected_experience_mode').length, 2);
  const gonder = e.ctx.Shiny.setInputValue;
  e.ctx.Shiny.setInputValue = () => { throw Error('gönderilemedi'); };
  e.ctx.MergenModEkrani.kayitSonucu(true, { experience_mode: 'denge' });
  assert.equal(e.ekran.inert, false, 'kapanış iletilemezse yeniden deneme açık kalmalı');
  e.tikla(e.basla);
  e.ctx.Shiny.setInputValue = gonder;
  e.tikla(e.basla);
  e.ctx.MergenModEkrani.kayitSonucu(false, { experience_mode: 'denge' });
  e.ctx.Shiny.shinyapp = { isConnected: () => false };
  e.tikla(e.gec);
  assert.equal(e.ekran.inert, false);
  e.ctx.Shiny.shinyapp.isConnected = () => true;
  e.tikla(e.gec);
  assert.equal(e.ekran.inert, true);
  e.jq.get('shiny:connected')();
  assert.equal(e.sent.filter(x => x.id === 'startup_mode_screen' && !x.value.goster).length, 2);
}

// Zaman aşımı önceki seçime kalıcı yazma yetkisi vermez.
function gecikenTercihTesti() {
  const e = modEkrani();
  e.ctx.MergenModEkrani.goster();
  e.tikla(e.basla);
  const kaydet = e.kopruyuYukle();
  e.ctx.sureDoldu();
  const odak = e.modlar.find(dugme => dugme.getAttribute('data-mode') === 'odak');
  assert.ok(odak);
  e.tikla(odak);
  kaydet({ experience_mode_chosen: true, experience_mode: 'denge' });
  assert.equal(e.storage.has('mergen_settings'), false, 'geç yanıt eski seçimi saklamamalı');
  e.tikla(e.basla);
  e.ctx.sureDoldu();
  e.ctx.localStorage.setItem = () => { throw Error('kota'); };
  kaydet({ experience_mode_chosen: true, experience_mode: 'odak' });
  assert.equal(e.gec.hidden, false, 'geç depolama hatası oturumluk geçişi açmalı');
}

// Yeniden denenen aynı modun eski onayı da kalıcı ayara yazılmamalı.
function yinelenenTercihTesti() {
  const e = modEkrani();
  e.ctx.MergenModEkrani.goster();
  const kaydet = e.kopruyuYukle();
  e.tikla(e.basla);
  e.ctx.sureDoldu();
  e.tikla(e.basla);
  const [ilk, son] = e.sent.filter(x => x.id === 'selected_experience_mode').map(x => x.value.timestamp);
  assert.ok(son > ilk);
  const etkin = { experience_mode_chosen: true, experience_mode: 'denge' };
  kaydet({ ...etkin, startup_timestamp: ilk });
  assert.equal(e.storage.has('mergen_settings'), false);
  kaydet({ ...etkin, startup_timestamp: son });
  const sonuc = JSON.parse(e.storage.get('mergen_settings'));
  assert.equal(sonuc.experience_mode_chosen, true);
  assert.equal('startup_timestamp' in sonuc, false);
}

gecikenTercihTesti();
yinelenenTercihTesti();
console.log('Client state regressions passed');
