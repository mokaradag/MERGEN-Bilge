// Gerçek yerel yönetici oturumunda açık sekmenin çizimi tamamlanınca çalıştırılır.
// Tarayıcı konsolunda veya sayfa değerlendirmesinde çalışır. Üretimde yüklenmez.
(function yoneticiYerlesiminiDogrula() {
  const sayfa = document.querySelector('[id^="shiny-tab-"].active');
  const alan = sayfa.querySelector('.admin-scrollable-content');
  const kok = document.documentElement;
  const gorunum = window.visualViewport;
  const dogrula = (kosul, aciklama) => {
    if (!kosul) throw new Error(sayfa.id + ' — ' + aciklama);
  };
  // Tam sayılı DOM ölçülerinde bir piksellik canlı bölge taşması da hatadır.
  dogrula(kok.scrollHeight <= kok.clientHeight, 'Belge dikey taşıyor');
  dogrula(kok.scrollWidth <= kok.clientWidth, 'Belge yatay taşıyor');

  const grafikler = sayfa.querySelectorAll('.highcharts-root');
  for (const grafik of grafikler) {
    dogrula(parseFloat(getComputedStyle(grafik).fontSize) >= 15, 'Grafik yazısı küçük');
    if (grafik.querySelector('.highcharts-subtitle')?.textContent === 'Henüz veri yok') {
      dogrula(!grafik.querySelector('.highcharts-no-data')?.textContent.trim(),
        'Boş grafik açıklaması ikinci bir metinle örtüşüyor');
    }
    const etiket = grafik.querySelector('.highcharts-legend-item text');
    if (etiket) dogrula(parseFloat(getComputedStyle(etiket).fontSize) >= 12, 'Lejant küçük');
    dogrula(grafik.querySelector('.highcharts-title')?.textContent !== 'Chart title',
      'Başlıksız grafiğe varsayılan başlık eklendi');
  }

  if (!alan) return { grafik: grafikler.length };
  const genislik = alan.clientWidth;
  const yukseklik = alan.scrollHeight;
  const kaydirma = alan.scrollTop;
  dogrula(alan.scrollWidth <= genislik, 'Yönetici içeriği yatay taşıyor');
  const hedefler = alan.querySelectorAll('[data-admin-tooltip], [data-health-tooltip]');
  const katman = () => document.querySelector('.admin-tooltip[role="tooltip"]');
  for (const hedef of hedefler) {
    if (!hedef.getClientRects().length) continue;
    if (hedef.matches('.health-presence-pill')) {
      dogrula(hedef.tabIndex < 0 && alan.querySelector('.health-presence-note')?.textContent.includes('Sessiz'),
        'Durum açıklamaları satır başına ek Tab durağı gerektirmemeli');
    }
    hedef.scrollIntoView({ block: 'center', behavior: 'instant' });
    hedef.focus({ preventScroll: true });
    const ipucu = katman();
    dogrula(ipucu && ipucu.textContent === (hedef.dataset.adminTooltip || hedef.dataset.healthTooltip),
      'Klavye odağında açıklama okunamıyor');
    const kutu = ipucu.getBoundingClientRect();
    const sol = gorunum?.offsetLeft || 0, ustSinir = gorunum?.offsetTop || 0;
    dogrula(!ipucu.hidden && kutu.left >= sol - 0.5 && kutu.right <= sol + (gorunum?.width || kok.clientWidth) + 0.5 &&
      kutu.top >= ustSinir - 0.5 && kutu.bottom <= ustSinir + (gorunum?.height || kok.clientHeight) + 0.5,
      'İpucu ekran dışına çıktı');
    // Tıklamaları geçiren katmanı yalnızca isabet testi sırasında görünür kıl.
    const oncekiIsabet = ipucu.style.pointerEvents;
    ipucu.style.pointerEvents = 'auto';
    const ust = document.elementFromPoint(kutu.left + kutu.width / 2, kutu.bottom - 5);
    ipucu.style.pointerEvents = oncekiIsabet;
    dogrula(ust === ipucu, 'İpucu başka bir öğenin arkasında');
    dogrula(alan.scrollWidth === genislik && alan.scrollHeight === yukseklik,
      'İpucu kaydırma sınırını değiştirdi');
    hedef.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    dogrula(!katman(), 'Escape ipucunu kapatmadı');
    const baslik = hedef.querySelector('.metric-title');
    const deger = hedef.querySelector('.metric-value');
    if (baslik && deger) {
      deger.dispatchEvent(new MouseEvent('mouseover', { bubbles: true, relatedTarget: baslik }));
      dogrula(!katman(), 'Kart içi hareket kapatılan ipucunu yeniden açtı');
    }
    hedef.blur();
  }
  alan.scrollTop = kaydirma;
  for (const tablo of alan.querySelectorAll('.dataTables_wrapper, .dataTables_scrollBody, .health-table-wrap, .scrollable-table-equal, pre')) {
    if (tablo.scrollWidth <= tablo.clientWidth + 1) continue;
    const once = tablo.scrollLeft;
    dogrula(['auto', 'scroll', 'overlay'].includes(getComputedStyle(tablo).overflowX),
      'Geniş içerik kullanıcı kaydırmasına kapalı');
    try {
      tablo.scrollLeft = tablo.scrollWidth;
      dogrula(tablo.scrollLeft > 0 && tablo.scrollLeft + tablo.clientWidth >= tablo.scrollWidth - 1,
        'Geniş içeriğin sonuna kaydırarak erişilemiyor');
    } finally {
      tablo.scrollLeft = once;
    }
  }
  return { grafik: grafikler.length, hedef: hedefler.length };
})()
