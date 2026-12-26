// www/js/settings_bolumler.js
// Açıklama: Ayarlar sayfalarının sol bölüm listesi. Kişiselleştirme ve
// Yapılandırma aynı listeyi paylaşır; bölüm diğer sekmedeyse önce o sekmeye
// geçilir (gizli kenar çubuğu bağlantısı ile; sekme yönlendirmesi aynen kalır),
// sonra bölüm gösterilir. Bölümler `hidden` ile gizlenir; girdiler bağlı kalır.

(function () {
  'use strict';

  function sekmePaneli(sekme) {
    return document.getElementById('shiny-tab-' + sekme);
  }

  // Panelde yalnızca istenen bölümü gösterir, gezinme işaretini eşitler.
  function bolumuGoster(panel, anahtar) {
    if (!panel) return;
    var bolumler = panel.querySelectorAll('[data-mb-ayar-bolum]');
    var hedef = null;
    bolumler.forEach(function (bolum) {
      var eslesir = bolum.getAttribute('data-mb-ayar-bolum') === anahtar;
      bolum.hidden = !eslesir;
      if (eslesir) hedef = bolum;
    });
    if (!hedef) return;

    document.querySelectorAll('.mb-ayar-gezinme-oge').forEach(function (oge) {
      if (oge.getAttribute('data-mb-ayar-bolum-git') === anahtar) {
        oge.setAttribute('aria-current', 'true');
      } else {
        oge.removeAttribute('aria-current');
      }
    });

    var govde = panel.querySelector('.mb-ayar-govde');
    if (govde) govde.scrollTop = 0;
    // Eski Shiny sürümleri çıktı görünürlüğünü 'shown' olayıyla yeniden ölçer.
    if (window.jQuery) window.jQuery(hedef).trigger('shown');
  }

  function sekmeyeGec(sekme) {
    var baglanti = document.querySelector('.sidebar-menu a[data-value="' + sekme + '"]');
    if (baglanti) baglanti.click();
  }

  document.addEventListener('click', function (olay) {
    var oge = olay.target.closest ? olay.target.closest('[data-mb-ayar-bolum-git]') : null;
    if (!oge) return;
    var anahtar = oge.getAttribute('data-mb-ayar-bolum-git');
    var sekme = oge.getAttribute('data-mb-ayar-sekme');
    var panel = sekmePaneli(sekme);
    var buradaMi = panel && panel.contains(oge);

    bolumuGoster(panel, anahtar);
    if (!buradaMi) {
      sekmeyeGec(sekme);
      // Yeni sekmede aynı öğeye odak verilir (klavye kullanıcısı yerini korur).
      window.setTimeout(function () {
        var yeni = panel && panel.querySelector('[data-mb-ayar-bolum-git="' + anahtar + '"]');
        if (yeni) yeni.focus();
      }, 0);
    }
  });

  // Üst çubuk menüsünden veya kenar çubuğundan sekmeye gelindiğinde
  // sekmenin varsayılan (ilk görünür) bölümü işaretlenir.
  if (window.jQuery) {
    window.jQuery(document).on('shown.bs.tab', '.sidebar-menu a[data-toggle="tab"]', function () {
      var panel = sekmePaneli(this.getAttribute('data-value'));
      if (!panel || !panel.querySelector('.mb-ayar')) return;
      var gorunur = panel.querySelector('[data-mb-ayar-bolum]:not([hidden])');
      if (gorunur) bolumuGoster(panel, gorunur.getAttribute('data-mb-ayar-bolum'));
    });
  }
})();
