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
  const aramaZamanlayici = new WeakMap();

  function tarihOku(metin) {
    const yazi = String(metin ?? '');
    const yerel = TARIH.exec(yazi);
    const t = yerel
      ? { gun: yerel[1], ay: yerel[2], yil: yerel[3], saat: yerel[4] || '' }
      : (() => {
          const iso = ISO_TARIH.exec(yazi);
          return iso ? { gun: iso[3], ay: iso[2], yil: iso[1], saat: iso[4] || '' } : null;
        })();
    if (!t) return null;
    const ay = Number(t.ay);
    const gun = Number(t.gun);
    return ay >= 1 && ay <= 12 && gun >= 1 && gun <= 31 ? t : null;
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

  function siraAnahtari(metin) {
    const t = tarihOku(metin);
    return t ? `${t.yil}-${t.ay}-${t.gun} ${t.saat || '00:00'}` : '';
  }

  function grupAdi(metin) {
    const t = tarihOku(metin);
    if (!t) return 'Diğer';
    return bugunMu(t) ? 'Bugün' : `${AYLAR[Number(t.ay) - 1]} ${t.yil}`;
  }

  function boyut(metin) {
    const kb = Number.parseFloat(String(metin).replace(',', '.'));
    if (!Number.isFinite(kb)) return metin;
    const buyuk = kb >= 1024;
    const sayi = (buyuk ? kb / 1024 : kb).toLocaleString('tr-TR', { maximumFractionDigits: buyuk ? 1 : 2 });
    return `${sayi} ${buyuk ? 'MB' : 'KB'}`;
  }

  // Kesme sunucuda, HTML kaçışından önce yapılır. Boş hücreli tablolarda ham düzen korunur.
  function onizleme(metin) {
    const ham = String(metin ?? '');
    if (/^(?: {0,3}(?:>|&gt;) ?)*(?: {4}| *\t| *`{3,}| *~~~)/m.test(ham)) return ham;
    if (ham.includes('\n') && ham.includes('|')) {
      const tablo = tabloOnizlemesi(ham);
      if (tablo != null) return tablo;
    }
    const temiz = duzyaziOnizlemesi(ham);
    if (temiz == null) return ham;
    const ayirac = /\|\s+\|(?:\s*:?-{3,}:?\s*\|)+\s+\|/;
    if (!temiz.startsWith('|') || !ayirac.test(temiz) || ham.includes('`') || temiz.includes('\\|') || temiz.includes('||')) return temiz;
    const [baslik, govde] = temiz.replace(/\r?\n/g, ' ').replace(ayirac, '|\n|').split('\n');
    const baslikHucre = baslik.trim().replace(/^\|/, '').replace(/\|$/, '').split('|').map(h => h.trim());
    const veriHucre = (govde || '').trim().replace(/^\|/, '').replace(/\|$/, '').split('|').map(h => h.trim());
    if (!baslikHucre.length || baslikHucre.some(h => !h) || !veriHucre.length) return temiz;
    const sutun = baslikHucre.length;
    const temizVeri = [];
    for (let i = 0; i < veriHucre.length; i++) {
      if (!veriHucre[i]) {
        const satirSiniri = (i + 1) % (sutun + 1) === 0 && i + 1 < veriHucre.length &&
          (veriHucre.length + 1) % (sutun + 1) === 0;
        if (!satirSiniri) return temiz;
      } else {
        temizVeri.push(veriHucre[i]);
      }
    }
    return [...baslikHucre, ...temizVeri].join(' · ');
  }

  function duzyaziOnizlemesi(ham) {
    const sade = ham.split(/((?<!\\)\\+`+|(?<!`)`+(?!`))/).reduce((durum, parca, i) => {
      if (i % 2) {
        if (parca.startsWith('\\')) {
          const egik = parca.lastIndexOf('\\') + 1;
          if (!durum.acik && egik % 2) {
            durum.metin += parca.slice(1);
            return durum;
          }
          durum.metin += parca.slice(0, egik);
          parca = parca.slice(egik);
        }
        if (!durum.acik) durum.acik = parca;
        else if (durum.acik === parca) durum.acik = '';
        else durum.metin += parca;
      } else {
        durum.metin += durum.acik ? parca : parca.replace(/\[GÖRSEL:[^\]]*\]\s*/g, 'Görsel: ')
          .replace(/(^|\n)#{1,6}[ \t]+/g, (tum, satir, konum) => satir || (i && !konum ? tum : '')).replace(/(^|[\s(])\*\*(?!\s)([^*\n]+)(?<!\s)\*\*(?=$|[\s.,!?:;)'’])/g, '$1$2');
      }
      return durum;
    }, { acik: '', metin: '' });
    return sade.acik ? null : sade.metin;
  }

  // Düzyazıyı bütün olarak işle. Kod sınırına veya eksik hücreye denk gelen tabloyu birleştirme.
  function tabloOnizlemesi(ham) {
    const satir = ham.split(/\r?\n/);
    const ayrac = satir.findIndex(x => /^\s*\|(?:\s*:?-{3,}:?\s*\|)+\s*$/.test(x));
    if (ayrac < 0) {
      // Başlık pencereden taşmışsa yalnız ardışık, eş genişlikli tam satırlar kanıttır.
      if (!ham.startsWith('...') || /[\x60\\]/.test(ham)) return null;
      const tamSatir = x => /^\s*\|(?:[^|]+\|){2,}\s*$/.test(x);
      const ilk = satir.findIndex((x, i) => tamSatir(x) && tamSatir(satir[i + 1]));
      if (ilk < 0) return ham;
      const sutun = satir[ilk].split('|').length - 2;
      if (satir.some(x => tamSatir(x) && x.split('|').length !== sutun + 2)) return ham;
      return satir.map(x => {
        if (!x.trim().startsWith('|')) return x;
        const hucre = x.trim().slice(1).replace(/\|(?=\.{3}$|…$|$)/, '').split('|').map(y => y.trim());
        return hucre.length > sutun || hucre.some(y => !y) ? x : hucre.join(' · ');
      }).join('\n');
    }
    if (ayrac > 0 && !satir[ayrac - 1].trim().startsWith('|') && !ham.startsWith('...')) return null;
    const bas = Math.max(0, ayrac - 1);
    let son = ayrac + 1;
    while (son < satir.length && satir[son].trim().startsWith('|')) son++;
    const once = duzyaziOnizlemesi(satir.slice(0, bas).join('\n'));
    const sonra = duzyaziOnizlemesi(satir.slice(son).join('\n'));
    if (once == null || sonra == null) return ham;
    const tablo = satir.slice(bas, son);
    const kesik = tablo.at(-1).trim().endsWith('|...');
    if (kesik) tablo[tablo.length - 1] = tablo.at(-1).trimEnd().slice(0, -3);
    const genislik = satir[ayrac].split('|').length;
    if ((ham.startsWith('...') || /(\.{3}|…)$/.test(ham)) && !/[\x60\\]/.test(tablo.join(''))) {
      const ozetler = [];
      for (let i = bas; i < son; i++) {
        if (i === ayrac) continue;
        const bolum = satir[i].trim().replace(/^\|/, '').replace(/\s*\|(?=\.{3}$|…$|$)/, '').split('|');
        if (bolum.length > genislik - 2 || bolum.some(x => !x.trim())) return ham;
        ozetler.push(...bolum.map(x => x.trim()));
      }
      if (ozetler.length) return (bas ? once + '\n' : '') + ozetler.join(' · ') + (son < satir.length ? '\n' + sonra : '');
    }
    const tam = tablo.every(x => x.trim().endsWith('|') && x.split('|').length === genislik);
    const ozet = tam ? onizleme(tablo.join(' ').trim()) : '';
    const sonuc = ozet && !ozet.startsWith('|') ? ozet + (kesik ? '...' : '') : satir.slice(bas, son).join('\n');
    return (ayrac > 1 ? once + '\n' : '') + sonuc + (son < satir.length ? '\n' + sonra : '');
  }

  window.mergenListe = { tarih, siraAnahtari, boyut, onizleme, grupAdi };

  if (!window.jQuery) return;
  const $ = window.jQuery;

  // Yalnız değiştirilen çıktıdaki aynı söyleşi ve aynı eyleme dön.
  $(function() {
    $('.ccs-sessions-area').on('shiny:value', function() {
      const odak = document.activeElement;
      const satir = odak.closest('[data-record-id]');
      if (!satir || !this.contains(odak)) return;
      const eylem = ['.ccs-open-btn', '.ccs-resume-btn', '.ccs-restore-btn'].find(s => odak.matches(s)) || 'summary';
      requestAnimationFrame(() => {
        if (odak.isConnected || document.activeElement !== document.body) return;
        const hedef = this.querySelector('[data-record-id="' + CSS.escape(satir.dataset.recordId) + '"] ' + eylem);
        if (hedef?.getClientRects().length) hedef.focus();
      });
    });
    $('[id$="-saved_chats_list"]').on('shiny:value', function() {
      const odak = document.activeElement;
      if (!this.contains(odak) || !odak.matches('.mb-liste-ac, .mb-ikon-btn-sil')) return;
      const id = odak.closest('[data-chat-id]').dataset.chatId;
      const eylem = odak.matches('.mb-liste-ac') ? '.mb-liste-ac' : '.mb-ikon-btn-sil';
      requestAnimationFrame(() => {
        if (odak.isConnected || document.activeElement !== document.body) return;
        this.querySelector('[data-chat-id="' + CSS.escape(id) + '"] ' + eylem)?.focus();
      });
    });
  });

  function tabloApiBul(id) {
    const kutu = document.getElementById(id);
    const tablo = kutu?.querySelector('table.dataTable');
    return tablo && $.fn.dataTable?.isDataTable(tablo) ? $(tablo).DataTable() : null;
  }

  function aramayiUygula(alan) {
    const api = tabloApiBul(alan.dataset.listeArama);
    if (api && api.search() !== alan.value) api.search(alan.value).draw();
  }

  function siralamayiUygula(secim) {
    const api = tabloApiBul(secim.dataset.listeSira);
    if (!api) return;
    const [sutunMetin, yon] = String(secim.value || '').split(':');
    const sutun = Number(sutunMetin);
    if (!Number.isInteger(sutun) || (yon !== 'asc' && yon !== 'desc')) return;
    api.order([[sutun, yon]]).draw();
  }

  document.addEventListener('input', function(olay) {
    const alan = olay.target.closest?.('input[data-liste-arama]');
    if (!alan) return;
    clearTimeout(aramaZamanlayici.get(alan));
    aramaZamanlayici.set(alan, setTimeout(() => aramayiUygula(alan), ARAMA_GECIKMESI));
  });

  document.addEventListener('change', function(olay) {
    const secim = olay.target.closest?.('select[data-liste-sira]');
    if (secim) siralamayiUygula(secim);
  });

  // Izgara yerleşimi tarayıcının örtük tablo rollerini düşürür.
  function rolleriYaz(tablo) {
    tablo.setAttribute('role', 'table');
    tablo.querySelectorAll('thead, tbody').forEach(el => el.setAttribute('role', 'rowgroup'));
    tablo.querySelectorAll('tr').forEach(el => el.setAttribute('role', 'row'));
    tablo.querySelectorAll('th').forEach(el => {
      el.setAttribute('role', 'columnheader');
      // Kırpılmış başlıkların tüm sıralama yönleri görünür seçicide sunulur.
      el.removeAttribute('tabindex');
    });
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
    const sira = api.order();
    const tariheGore = !sira.length || Number(sira[0][0]) === sutun;
    let onceki = null;
    let oncekiSatir = null;
    api.rows({ page: 'current' }).every(function() {
      const satir = this.node();
      satir.classList.remove('mb-liste-ilk', 'mb-liste-son');
      if (tariheGore) {
        const ad = grupAdi(this.data()[sutun]);
        if (ad !== onceki) {
          satir.before(grupSatiri(ad, satir.cells.length));
          satir.classList.add('mb-liste-ilk');
          oncekiSatir?.classList.add('mb-liste-son');
        }
        onceki = ad;
      } else if (!oncekiSatir) {
        satir.classList.add('mb-liste-ilk');
      }
      oncekiSatir = satir;
    });
    oncekiSatir?.classList.add('mb-liste-son');
  }

  function gunDonusumunuYenile() {
    if (document.hidden) return;
    const bugun = takvim.format(new Date());
    document.querySelectorAll('.mb-liste-tablo table.dataTable').forEach(tablo => {
      if (tablo.dataset.cizimGunu !== bugun && $.fn.dataTable?.isDataTable(tablo)) $(tablo).DataTable().rows().invalidate('data').draw(false);
    });
  }
  window.mergenListe.gunuYenile = gunDonusumunuYenile;
  document.addEventListener('visibilitychange', gunDonusumunuYenile);

  $(document).on('init.dt', function(olay) {
    const kutu = olay.target.closest('.mb-liste-tablo .datatables');
    const alan = kutu && document.querySelector(`input[data-liste-arama="${CSS.escape(kutu.id)}"]`);
    if (alan?.value) aramayiUygula(alan);
    const secim = kutu && document.querySelector(`select[data-liste-sira="${CSS.escape(kutu.id)}"]`);
    if (secim && secim.value && secim.value !== '1:desc') siralamayiUygula(secim);
  });

  $(document).on('draw.dt', function(olay) {
    const kap = olay.target.closest('.mb-liste-tablo');
    if (!kap) return;
    olay.target.dataset.cizimGunu = takvim.format(new Date());
    const api = $(olay.target).DataTable();
    if (kap.dataset.grupSutunu) gruplariCiz(olay.target, Number(kap.dataset.grupSutunu));
    const bilgi = api.page.info();
    kap.classList.toggle('mb-tek-sayfa', bilgi.pages <= 1);
    kap.classList.toggle('mb-kisa-liste', bilgi.recordsTotal <= EN_KISA_SAYFA);
    const kutu = olay.target.closest('.datatables');
    const secim = kutu && document.querySelector(`select[data-liste-sira="${CSS.escape(kutu.id)}"]`);
    const sira = api.order();
    if (secim && sira.length) {
      const hedef = `${sira[0][0]}:${sira[0][1]}`;
      if ([...secim.options].some(o => o.value === hedef)) secim.value = hedef;
    }
    rolleriYaz(olay.target);
  });
})();
