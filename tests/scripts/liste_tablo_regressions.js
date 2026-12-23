// Gerçek liste_tablo.js: Türkçe tarih, boyut, grup adı ve önizleme sözleşmesi.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
process.chdir(`${__dirname}/../..`);

const SIMDI = new Date(2026, 11, 22, 15, 0, 0);
class SabitTarih extends Date {
  constructor(...arg) {
    super(...(arg.length ? arg : [SIMDI.getTime()]));
  }
}

const baglam = vm.createContext({ Date: SabitTarih });
baglam.window = baglam;
vm.runInContext(fs.readFileSync('www/js/liste_tablo.js', 'utf8'), baglam);
const { tarih, boyut, onizleme, grupAdi } = baglam.mergenListe;

assert.equal(tarih('22.12.2026 - 09:05'), '09:05');
assert.equal(tarih('03.08.2026 - 10:00'), '3 Ağu 10:00');
assert.equal(tarih('2025-12-22 09:05'), '22.12.2025 09:05');
assert.equal(tarih('bilinmiyor'), 'bilinmiyor');
assert.equal(grupAdi('22.12.2026 - 09:05'), 'Bugün');
assert.equal(grupAdi('03.08.2026 - 10:00'), 'Ağustos 2026');
assert.equal(grupAdi(''), 'Diğer');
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
for (const ifade of ['a || b', '2**3 + 4**5', '|---|', '| x | |---| | a\\|b |']) {
  assert.equal(onizleme(ifade), ifade);
}
SIMDI.setTime(Date.parse('2026-12-22T21:15:00Z'));
assert.equal(grupAdi('23.12.2026 - 00:15'), 'Bugün');
assert.equal(grupAdi('22.12.2026 - 23:55'), 'Aralık 2026');
console.log('liste_tablo_regressions: OK');
