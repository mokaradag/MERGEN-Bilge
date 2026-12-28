// Gerçek liste_tablo.js: Türkçe tarih, boyut, grup adı ve önizleme sözleşmesi.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
process.chdir(`${__dirname}/../..`);

const SIMDI = new Date('2026-12-22T15:00:00+03:00');
class SabitTarih extends Date {
  constructor(...arg) {
    super(...(arg.length ? arg : [SIMDI.getTime()]));
  }
}

const baglam = vm.createContext({ Date: SabitTarih });
baglam.window = baglam;
vm.runInContext(fs.readFileSync('www/js/liste_tablo.js', 'utf8'), baglam);
const { tarih, siraAnahtari, boyut, onizleme, grupAdi } = baglam.mergenListe;

assert.equal(tarih('22.12.2026 - 09:05'), '09:05');
assert.equal(tarih('03.08.2026 - 10:00'), '3 Ağu 10:00');
assert.equal(tarih('2025-12-22 09:05'), '22.12.2025 09:05');
assert.equal(tarih('bilinmiyor'), 'bilinmiyor');
assert.equal(tarih('15.13.2026 - 10:00'), '15.13.2026 - 10:00');
assert.equal(tarih('2026-00-15 10:00'), '2026-00-15 10:00');
assert.equal(grupAdi('22.12.2026 - 09:05'), 'Bugün');
assert.equal(grupAdi('03.08.2026 - 10:00'), 'Ağustos 2026');
assert.equal(grupAdi('15.99.2026 - 10:00'), 'Diğer');
assert.equal(grupAdi(''), 'Diğer');
assert.equal(siraAnahtari('22.12.2026 - 09:05'), '2026-12-22 09:05');
assert.equal(siraAnahtari('2025-01-02 08:04'), '2025-01-02 08:04');
assert.equal(siraAnahtari('15.13.2026 - 10:00'), '');
assert.equal(boyut('0.17 KB'), '0,17 KB');
assert.equal(boyut('2048 KB'), '2 MB');
assert.equal(boyut('-'), '-');

assert.equal(onizleme('## Özet **kalın** `kod`'), 'Özet kalın kod');
assert.equal(onizleme('| A | B | |---|---| | 1 | 2 |'), 'A · B · 1 · 2');
assert.equal(onizleme('[GÖRSEL:a.jpg] Çiçek'), 'Görsel: Çiçek');
// Sunucunun kaçırdığı işaretleme kaçırılmış kalır.
assert.equal(onizleme('&lt;img src=x&gt;'), '&lt;img src=x&gt;');
assert.equal(onizleme('ç'.repeat(100)), 'ç'.repeat(100));
assert.equal(onizleme('3 * 7 | -5 : +1 &amp; ç'), '3 * 7 | -5 : +1 &amp; ç');
assert.equal(onizleme('| Değer | |---| | -12 | -0,5 |'), 'Değer · -12 · -0,5');
// Boş hücreli tablolarda sütun sırası kaybolmaz, ham önizleme korunur.
for (const bosTablo of [
  '| A | B | C | | --- | --- | --- | | 12 | 34 |  |',
  '| A | B | C | | --- | --- | --- | |  | 12 | 34 |',
  '| A | B | C | | --- | --- | --- | | 12 |  | 34 |'
]) {
  assert.equal(onizleme(bosTablo), bosTablo);
}
for (const ifade of ['a || b', '2**3 + 4**5', '|---|', '| x | |---| | a\\|b |']) {
  assert.equal(onizleme(ifade), ifade);
}
SIMDI.setTime(Date.parse('2026-12-22T21:15:00Z'));
assert.equal(grupAdi('23.12.2026 - 00:15'), 'Bugün');
assert.equal(grupAdi('22.12.2026 - 23:55'), 'Aralık 2026');
console.log('liste_tablo_regressions: OK');
assert.equal(boyut('0,17 KB'), '0,17 KB');
assert.equal(onizleme('| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |'), 'A · B · 1 · 2 · 3 · 4');
assert.equal(onizleme('Python: `a ** b ** c`'), 'Python: a ** b ** c');
assert.equal(onizleme('Kod: `**x** | y || z`'), 'Kod: **x** | y || z');

assert.equal(onizleme('``df$`Ad Soyad` ``'), 'df$`Ad Soyad` ');
assert.equal(onizleme('``kapanmayan `kod'), '``kapanmayan `kod');
assert.equal(onizleme('(**İş**):\n## Özet'), '(İş):\nÖzet');
assert.equal(onizleme('... if __name__ == "__main__":'), '... if __name__ == "__main__":');
assert.equal(onizleme('...iller:\n\n| İl | Nüfus |\n|---|---|\n| Ankara | 5,8 milyon |...'), '...iller:\n\nİl · Nüfus · Ankara · 5,8 milyon...');
assert.equal(onizleme('...önce\n| A | B |\n|---|---|\n| 1 | 2 |\n\nAçıklama'), '...önce\nA · B · 1 · 2\n\nAçıklama');

assert.equal(onizleme('PowerShell: \\`$env:PATH\\`'), 'PowerShell: `$env:PATH`');
assert.equal(onizleme('**Önemli**\n| A | B |\n|---|---|\n| 1 | |\n## Son'),
  'Önemli\n| A | B |\n|---|---|\n| 1 | |\nSon');
assert.equal(onizleme('**Özet**\n| A | B |\n|---|---|\n| 1 | 2 |\n[GÖRSEL:a] Son'),
  'Özet\nA · B · 1 · 2\nGörsel: Son');

const tablo = '| A | B |\n|---|---|\n| 1 | 2 |';
const ornek = 'Örnek: `başlangıç\n**ham**\nson`.';
assert.equal(onizleme(ornek + '\n\n' + tablo), 'Örnek: başlangıç\n**ham**\nson.\n\nA · B · 1 · 2');
assert.equal(onizleme(tablo + '\n' + ornek), 'A · B · 1 · 2\nÖrnek: başlangıç\n**ham**\nson.');
const kodTablosu = '`örnek\n' + tablo + '\nson`';
assert.equal(onizleme(kodTablosu), kodTablosu);
for (const satir of ['| 1', '| 1 |', '| 1 | 2 | 3 |', '| 1 ||']) {
  const eksik = '| A | B |\n|---|---|\n' + satir + '\n| 3 | 4 |';
  assert.equal(onizleme(eksik), eksik, 'Uyumsuz satırda sütunlar kaymamalı');
}

// Bir listenin gecikmesi diğer sekmenin süzgecini iptal etmez.
const zamanlar = new Set();
const sorgular = {};
const olay = {};
const belge = {
  addEventListener(ad, fn) { olay[ad] = fn; },
  getElementById(id) { return { querySelector: () => ({ id }) }; }
};
function sec(tablo) {
  return { on() {}, DataTable: () => ({
    search(deger) {
      if (deger === undefined) return '';
      sorgular[tablo.id] = deger;
      return this;
    }, draw() {}
  }) };
}
sec.fn = { dataTable: { isDataTable: () => true } };
vm.runInNewContext(fs.readFileSync('www/js/liste_tablo.js', 'utf8'), {
  window: { jQuery: sec }, document: belge, clearTimeout: fn => zamanlar.delete(fn),
  setTimeout(fn) { zamanlar.add(fn); return fn; }
});
for (const id of ['gecmis', 'dosya']) {
  const alan = { dataset: { listeArama: id }, value: id, closest: () => alan };
  olay.input({ target: alan });
}
zamanlar.forEach(fn => fn());
assert.deepEqual(sorgular, { gecmis: 'gecmis', dosya: 'dosya' });
const hesap = 'Hesap:\n\n    sonuc = a ** b ** c';
assert.equal(onizleme(hesap), hesap);
assert.equal(onizleme('`Sürüm`# 42\n## Başlık'), 'Sürüm# 42\nBaşlık');

assert.equal(onizleme('**Önemli**: 2 ** 3 ** 2 = 512'), 'Önemli: 2 ** 3 ** 2 = 512');
assert.equal(onizleme('Diskler: \x60C:\\\x60 ve \x60D:\\\x60'), 'Diskler: C:\\ ve D:\\');
for (const alinti of ['>', '&gt;']) {
  const komut = alinti + ' ~~~sh\n' + alinti + ' ls **/docs/**\n' + alinti + ' ~~~';
  assert.equal(onizleme(komut), komut);
}
assert.equal(onizleme('| İl | Sayı |\n|---|---|\n| Ankara | 123...'), 'İl · Sayı · Ankara · 123...');
assert.equal(onizleme('| İl | Sayı |\n|---|---|\n| Ankara | 123…'), 'İl · Sayı · Ankara · 123…');
const iller = '| İl | Sayı |\n|---|---|\n' + Array.from({length: 28}, (_, i) => '| İl ' + i + ' | ' + i + ' milyon |').join('\n');
const konum = iller.indexOf('İl 15');
const pencere = '...' + iller.slice(konum - 80, konum + 'İl 15'.length + 81) + '...';
assert.ok(onizleme(pencere).includes('İl 15 · 15 milyon'));
assert.ok(onizleme(pencere).endsWith('...'));
