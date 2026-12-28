// settings_tools.js
// Dosya Yolu: www/js/settings_tools.js
// Açıklama: Ayarlar > Araçlar bölümündeki uzman araç satırları. Her satır gizli
//           bir Shiny onay kutusunu yönetir; aynı anda tek araç etkin olabilir,
//           etkin araca yeniden tıklamak onu kapatır.

(function () {
  'use strict';

  var NS = 'settings_yapilandirma_module-';

  // Araç tanımları: ikon, ad ve tek satırlık açıklama (metin textContent ile yazılır).
  var ARACLAR = [
    { id: 'enable_rdata_tools', ikon: 'chart-bar', ad: 'Proje ve Kaynak Analizi',
      aciklama: 'Proje ve kaynak verilerini SQL sorgularıyla analiz eder.' },
    { id: 'enable_mcp_tools', ikon: 'file-excel', ad: 'Excel Analizi (MCP)',
      aciklama: 'Yüklenen Excel dosyalarını okur, sorgular ve özetler.' },
    { id: 'enable_summarization_tools', ikon: 'file-lines', ad: 'Dosya Özetleme',
      aciklama: 'PDF, DOCX ve TXT belgelerini kısa ya da ayrıntılı özetler.' },
    { id: 'enable_coding_tools', ikon: 'code', ad: 'Kod Uzmanı',
      aciklama: 'Kod yazma, hata ayıklama ve iyileştirmede yardım eder.' },
    { id: 'enable_process_tools', ikon: 'briefcase', ad: 'Süreç Yönetimi',
      aciklama: 'Kurumsal süreç, rehber ve şablonlar hakkında bilgi verir.' },
    { id: 'enable_app_expert_tools', ikon: 'window-maximize', ad: 'Uygulama Uzmanı',
      aciklama: 'Mimari, API ve veritabanı tasarımında danışmanlık sunar.' },
    { id: 'enable_image_tools', ikon: 'image', ad: 'Görsel Uzmanı',
      aciklama: 'Metin açıklamasından görsel üretir.' }
  ];

  function kutu(id) {
    return document.getElementById(NS + id);
  }

  // Satırların görünümünü onay kutularının durumundan türetir.
  function esitle() {
    document.querySelectorAll('.tool-select-btn[data-tool]').forEach(function (btn) {
      var cb = kutu(btn.getAttribute('data-tool'));
      var etkin = !!(cb && cb.checked);
      btn.classList.toggle('active', etkin);
      btn.setAttribute('aria-pressed', etkin ? 'true' : 'false');
    });
  }

  function sec(id) {
    var hedef = kutu(id);
    var acilacak = !(hedef && hedef.checked);
    ARACLAR.forEach(function (arac) {
      var cb = kutu(arac.id);
      if (!cb) return;
      var yeni = acilacak && arac.id === id;
      if (cb.checked !== yeni) {
        cb.checked = yeni;
        window.jQuery(cb).trigger('change');
      }
    });
    esitle();
  }

  function satirOlustur(arac) {
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'tool-select-btn';
    btn.setAttribute('data-tool', arac.id);
    btn.setAttribute('aria-pressed', 'false');

    var ikon = document.createElement('i');
    ikon.className = 'fas fa-' + arac.ikon;
    ikon.setAttribute('aria-hidden', 'true');

    var metin = document.createElement('span');
    metin.className = 'tool-select-metin';
    var ad = document.createElement('span');
    ad.className = 'tool-select-ad';
    ad.textContent = arac.ad;
    var aciklama = document.createElement('span');
    aciklama.className = 'tool-select-aciklama';
    aciklama.textContent = arac.aciklama;
    metin.appendChild(ad);
    metin.appendChild(aciklama);

    var durum = document.createElement('i');
    durum.className = 'fas fa-check tool-select-durum';
    durum.setAttribute('aria-hidden', 'true');

    btn.appendChild(ikon);
    btn.appendChild(metin);
    btn.appendChild(durum);
    btn.addEventListener('click', function () { sec(arac.id); });
    return btn;
  }

  function baslat() {
    var kap = document.querySelector('.tool-selector-buttons');
    if (!kap || kap.dataset.initialized) return;
    kap.dataset.initialized = 'true';
    ARACLAR.forEach(function (arac) { kap.appendChild(satirOlustur(arac)); });
    esitle();
  }

  if (window.jQuery) {
    // Araç durumu sohbet tarafından da değişebilir (updateCheckboxInput).
    window.jQuery(document).on('change', 'input[type="checkbox"][id^="' + NS + 'enable_"]', esitle);
    window.jQuery(document).on('shiny:connected', baslat);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', baslat);
  } else {
    baslat();
  }
})();
