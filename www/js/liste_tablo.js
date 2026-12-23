// ==============================================================================
// Dosya Yolu: www/js/liste_tablo.js
// Açıklama: Liste görünümlü DataTables tabloları (.mb-liste-tablo) için arama
//           alanı, gün/ay grup başlıkları ve Türkçe tarih/boyut gösterimi.
//           Arama, sıralama ve sayfalama DataTables'ta kalır.
// ==============================================================================

(function() {
  'use strict';

  const AYLAR = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz',
    'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
  const ARAMA_GECIKMESI = 250;
  const takvim = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Istanbul' });
  const EN_KISA_SAYFA = 10;
  const TARIH = /^(\d{2})\.(\d{2})\.(\d{4})(?: - (\d{2}:\d{2}))?/;
  const ISO_TARIH = /^(\d{4})-(\d{2})-(\d{2})(?: (\d{2}:\d{2}))?/;
  let aramaZamanlayici = null;

  function tarihOku(metin) {
    const yazi = String(metin ?? '');
    const yerel = TARIH.exec(yazi);
    if (yerel) return { gun: yerel[1], ay: yerel[2], yil: yerel[3], saat: yerel[4] || '' };
    const iso = ISO_TARIH.exec(yazi);
    return iso ? { gun: iso[3], ay: iso[2], yil: iso[1], saat: iso[4] || '' } : null;
  }

  function bugunMu(t) {
    return takvim.format(new Date()) === `${t.yil}-${t.ay}-${t.gun}`;
  }

  // Çözülemeyen değer olduğu gibi döner; sunucu onu zaten kaçırmıştır.
  function tarih(metin) {
    const t = tarihOku(metin);
    if (!t) return metin;
    if (bugunMu(t) && t.saat) return t.saat;
    if (!takvim.format(new Date()).startsWith(t.yil)) return `${t.gun}.${t.ay}.${t.yil} ${t.saat}`.trim();
    return `${Number(t.gun)} ${AYLAR[Number(t.ay) - 1].slice(0, 3)} ${t.saat}`.trim();
  }

  function grupAdi(metin) {
    const t = tarihOku(metin);
    if (!t) return 'Diğer';
    return bugunMu(t) ? 'Bugün' : `${AYLAR[Number(t.ay) - 1]} ${t.yil}`;
  }

  function boyut(metin) {
    const kb = Number.parseFloat(metin);
    if (!Number.isFinite(kb)) return metin;
    const buyuk = kb >= 1024;
    const sayi = (buyuk ? kb / 1024 : kb).toLocaleString('tr-TR', { maximumFractionDigits: buyuk ? 1 : 2 });
    return `${sayi} ${buyuk ? 'MB' : 'KB'}`;
  }

  // Kesme sunucuda, HTML kaçışından önce yapılır. Yalnız eşli biçim imlerini kaldır.
  function onizleme(metin) {
    const sade = String(metin ?? '').replace(/\[GÖRSEL:[^\]]*\]\s*/g, 'Görsel: ')
      .replace(/^#{1,6}\s+/, '').replace(/(^|\s)\*\*([^*]+)\*\*(?=$|[\s.,!?])/g, '$1$2').replace(/`([^`]+)`/g, '$1');
    const ayirac = /\|\s+\|(?:\s*:?-{3,}:?\s*\|)+\s+\|/;
    if (!sade.startsWith('|') || !ayirac.test(sade) || sade.includes('\\|') || sade.includes('||')) return sade;
    return sade.replace(ayirac, '|').split('|').map(hucre => hucre.trim()).filter(Boolean).join(' · ');
  }

  window.mergenListe = { tarih, boyut, onizleme, grupAdi };

  if (!window.jQuery) return;
  const $ = window.jQuery;

  function aramayiUygula(alan) {
    const kutu = document.getElementById(alan.dataset.listeArama);
    const tablo = kutu?.querySelector('table.dataTable');
    if (!tablo || !$.fn.dataTable?.isDataTable(tablo)) return;
    const api = $(tablo).DataTable();
    if (api.search() !== alan.value) api.search(alan.value).draw();
  }

  document.addEventListener('input', function(olay) {
    const alan = olay.target.closest?.('input[data-liste-arama]');
    if (!alan) return;
    clearTimeout(aramaZamanlayici);
    aramaZamanlayici = setTimeout(() => aramayiUygula(alan), ARAMA_GECIKMESI);
  });

  // Izgara yerleşimi tarayıcının örtük tablo rollerini düşürür.
  function rolleriYaz(tablo) {
    tablo.setAttribute('role', 'table');
    tablo.querySelectorAll('thead, tbody').forEach(el => el.setAttribute('role', 'rowgroup'));
    tablo.querySelectorAll('tr').forEach(el => el.setAttribute('role', 'row'));
    tablo.querySelectorAll('th').forEach(el => el.setAttribute('role', 'columnheader'));
    tablo.querySelectorAll('td').forEach(el => el.setAttribute('role', 'cell'));
  }

  function grupSatiri(ad, sutunSayisi) {
    const satir = document.createElement('tr');
    const hucre = document.createElement('td');
    satir.className = 'mb-liste-grup-satiri';
    hucre.colSpan = sutunSayisi;
    hucre.textContent = ad;
    satir.appendChild(hucre);
    return satir;
  }

  function gruplariCiz(tablo, sutun) {
    const api = $(tablo).DataTable();
    let onceki = null;
    let oncekiSatir = null;
    api.rows({ page: 'current' }).every(function() {
      const satir = this.node();
      satir.classList.remove('mb-liste-ilk', 'mb-liste-son');
      const ad = grupAdi(this.data()[sutun]);
      if (ad !== onceki) {
        satir.before(grupSatiri(ad, satir.cells.length));
        satir.classList.add('mb-liste-ilk');
        oncekiSatir?.classList.add('mb-liste-son');
      }
      onceki = ad;
      oncekiSatir = satir;
    });
    oncekiSatir?.classList.add('mb-liste-son');
  }

  $(document).on('init.dt', function(olay) {
    const kutu = olay.target.closest('.mb-liste-tablo .datatables');
    const alan = kutu && document.querySelector(`input[data-liste-arama="${CSS.escape(kutu.id)}"]`);
    if (alan?.value) aramayiUygula(alan);
  });

  $(document).on('draw.dt', function(olay) {
    const kap = olay.target.closest('.mb-liste-tablo');
    if (!kap) return;
    if (kap.dataset.grupSutunu) gruplariCiz(olay.target, Number(kap.dataset.grupSutunu));
    const bilgi = $(olay.target).DataTable().page.info();
    kap.classList.toggle('mb-tek-sayfa', bilgi.pages <= 1);
    kap.classList.toggle('mb-kisa-liste', bilgi.recordsTotal <= EN_KISA_SAYFA);
    rolleriYaz(olay.target);
  });
})();
