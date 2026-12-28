// Gerçek file_handlers.js: sunucu yükleme onayı ve çift tıklama sözleşmesi.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

let izle;
const dugumler = new Map();
const secim = { files: [] };
const olaylar = new Map();
const gonderilen = [];
const iletiler = new Map();

function dugum() {
  const siniflar = new Set();
  const veri = new Map();
  let metin = '';
  const el = { disabled: false };
  return Object.assign(el, {
    length: 1,
    css: () => el, html: () => el, trigger: () => el, empty: () => { metin = ''; return el; }, show: () => el,
    hide: () => el, append: () => el, off: () => el, val: () => el,
    closest: () => el, ready: fn => fn(),
    on: (ad, secici, fn) => {
      if (typeof secici === 'string') olaylar.set(ad + ':' + secici, fn);
      else el[ad] = secici;
      return el;
    },
    attr: (ad, deger) => { if (ad === 'id') dugumler.set('#' + deger, el); return el; },
    prop: (ad, deger) => { el[ad] = deger; return el; },
    data: (ad, deger) => deger === undefined ? veri.get(ad) : (veri.set(ad, deger), el),
    text: deger => {
      if (deger === undefined) return metin;
      metin = deger;
      return el;
    },
    hasClass: c => siniflar.has(c),
    addClass: c => { siniflar.add(c); return el; },
    removeClass: c => { for (const ad of c.split(' ')) siniflar.delete(ad); return el; },
    toggleClass: (c, acik) => { if (acik) siniflar.add(c); else siniflar.delete(c); return el; },
    find: c => c === '.progress-bar' ? cubuk : dugum()
  });
}

let yakalananDegisiklik;
const belge = {
  getElementById: () => secim,
  querySelector: () => ({}),
  addEventListener: (olay, isle, yakala) => {
    if (olay === 'change') yakalananDegisiklik = { isle, yakala };
  }
};
const durum = dugum();
const cubuk = dugum();
dugumler.set('#bulk_upload_div .shiny-file-input-progress', durum);
const kilit = dugum();
dugumler.set('#file_manager_module-bulk_upload, #file_manager_module-clear_pending_files', kilit);
durum.addClass('active');
const baglam = vm.createContext({
  document: belge,
  MutationObserver: class { constructor(fn) { izle = fn; } observe() {} },
  Shiny: {
    setInputValue: (...args) => gonderilen.push(args),
    addCustomMessageHandler: (ad, isle) => {
      assert.equal(isle.length, 1, 'Shiny tek argümanlı işleyici ister');
      iletiler.set(ad, isle);
    }
  },
  $: v => dugumler.get(v) || dugum()
});
baglam.window = baglam;
vm.runInContext(fs.readFileSync(path.resolve(__dirname, '../../www/js/file_handlers.js'), 'utf8'), baglam);
assert.equal(kilit.disabled, false, 'Shiny boş çubuğu etkin çizse bile ilk seçim açık kalmalı');
secim.files = [{ name: 'İstanbul-ölçüm.csv' }];
const sec = () => olaylar.get('change:#file_manager_module-bulk_upload').call(secim);
const tikla = btn => btn.click.call(btn, { preventDefault() {} });
const aktifAnahtar = '#file_manager_module-execute_bulk_upload';

if (process.argv.includes('--boyut-korumasini-sina')) {
  const uyarilar = [];
  baglam.alert = uyari => uyarilar.push(uyari);
  const boyutKorumaBetigi = Buffer.from(fs.readFileSync(0, 'utf8'), 'base64').toString('utf8');
  vm.runInContext(boyutKorumaBetigi, baglam);
  assert.equal(yakalananDegisiklik?.yakala, true, 'sınır denetimi Shiny giriş dinleyicisinden önce çalışmalı');
  const buyukSecim = {
    id: 'file_manager_module-bulk_upload',
    files: [{ name: 'büyük.txt', size: Number.MAX_SAFE_INTEGER }],
    set value(deger) {
      assert.equal(deger, '');
      this.files = [];
    }
  };
  const sarmal = dugum();
  sarmal.find = secici => {
    assert.equal(secici, '.shiny-file-input-progress');
    return durum;
  };
  dugumler.set(buyukSecim, sarmal);
  durum.addClass('active');
  cubuk.addClass('upload-complete');
  cubuk.text('Upload complete');

  yakalananDegisiklik.isle({ target: buyukSecim });
  assert.equal(buyukSecim.files.length, 0);
  assert.equal(uyarilar.length, 1);
  assert.equal(gonderilen.pop()[0], 'file_manager_module-bulk_upload_client_error');
  assert.equal(durum.hasClass('active'), false);
  assert.equal(cubuk.hasClass('upload-complete'), false);
  assert.equal(cubuk.text(), '');
}

durum.addClass('active');
sec();
let btn = dugumler.get(aktifAnahtar);
assert.equal(btn.disabled, true);
cubuk.text('Upload complete'); // Dosya adı böyle olsa da aktarım sürüyor.
izle();
assert.equal(kilit.disabled, true, 'gerçek aktarım sürerken yeni seçim engellenmeli');
tikla(btn);
assert.equal(btn.disabled, true);
assert.equal(gonderilen.length, 0);

durum.removeClass('active');
cubuk.addClass('progress-bar-danger');
izle();
assert.equal(kilit.disabled, false, 'hata sonrasında tekrar seçim yapılabilmeli');
assert.equal(btn.disabled, true, 'aktarım hatası onay değildir');
cubuk.removeClass('progress-bar-danger');
izle();
assert.equal(btn.disabled, false);
assert.equal(cubuk.text(), 'Aktarım için hazır');
tikla(btn);
izle();
tikla(btn);
assert.equal(btn.disabled, true);
assert.equal(gonderilen.length, 1);
assert.equal(gonderilen[0][0], 'file_manager_module-execute_bulk_upload');

durum.addClass('active');
secim.files = [{ name: 'İkinci.csv' }, { name: 'Üçüncü.txt' }];
sec();
btn = dugumler.get(aktifAnahtar);
assert.equal(btn.disabled, true, 'yeni seçim yeniden onay beklemeli');

cubuk.text('Aktarım için hazır');
cubuk.addClass('upload-complete');
const yanit = iletiler.get('resetBulkUpload');
yanit({ secim: gonderilen[0][1], kabul: true });
assert.equal(cubuk.text(), 'Aktarım için hazır', 'önceki yanıt yeni seçimin ilerlemesini silmemeli');
durum.removeClass('active');
izle();
tikla(btn);
yanit({ secim: gonderilen[1][1], kabul: false });
assert.equal(btn.disabled, false);
tikla(btn);
yanit({ secim: gonderilen[1][1], kabul: true });
assert.equal(cubuk.text(), 'Aktarım için hazır');
yanit({ secim: gonderilen[2][1], kabul: true });
assert.equal(cubuk.text(), '', 'yükleme teslim alınınca ilerleme metni silinmeli');
assert.equal(cubuk.hasClass('upload-complete'), false);
const temizle = olaylar.get('click:.js-file-action, #file_manager_module-confirm_clear_files');
const onay = { id: 'file_manager_module-confirm_clear_files' };
temizle.call(onay);
assert.ok(onay.disabled);
sec();
temizle.call(onay);
cubuk.text('Yeni seçim');
yanit({ temizlik: true });
yanit({ temizlik: true });
assert.equal(cubuk.text(), 'Yeni seçim', 'Geciken ve yinelenen temizlik yeni seçimi etkilememeli');
temizle.call({ id: onay.id });
yanit({ temizlik: true });
assert.equal(cubuk.text(), '');
sec();
cubuk.text('En son');
yanit({ temizlik: true });
assert.equal(cubuk.text(), 'En son');
yanit({ zorla: true });
assert.equal(cubuk.text(), '');
console.log('file_upload_readiness_regressions: OK');
