// www/js/surum_bilgilendirme.js
// Dosya Yolu: www/js/surum_bilgilendirme.js
// Açıklama: Destek > Yenilikler sayfasındaki sürüm içeriğini (sekmeler ve
// sürüm kartları) yönetir.

(function() {
  'use strict';

  // ============================================================
  // SÜRÜM KARTI HTML OLUŞTURMA
  // ============================================================
  function buildVersionCardHTML(version) {
    var html = '<article class="surum-card">';

    // Sürüm satırı: numara, rozet ve tarih
    html += '<div class="surum-card-header">';
    html += '<span class="surum-card-version">v' + escapeHtml(version.version) + '</span>';
    if (version.badge) {
      html += '<span class="surum-card-badge">' + escapeHtml(version.badge) + '</span>';
    }
    html += '<span class="surum-card-date">' + escapeHtml(formatDate(version.date)) + '</span>';
    html += '</div>';

    // Başlık
    html += '<h2 class="surum-card-title">' + escapeHtml(version.title) + '</h2>';

    // Öne çıkanlar: sade madde listesi
    if (version.highlights && version.highlights.length > 0) {
      html += '<ul class="surum-highlights">';
      version.highlights.forEach(function(h) {
        html += '<li>' + escapeHtml(h) + '</li>';
      });
      html += '</ul>';
    }

    // Ayrıntı bölümleri: küçük başlık ve ince çizgili liste
    if (version.details && version.details.length > 0) {
      version.details.forEach(function(section) {
        html += '<section class="surum-detail-section">';
        html += '<h3 class="surum-detail-title">' + escapeHtml(section.category) + '</h3>';
        html += '<ul class="surum-detail-list">';
        if (section.items) {
          section.items.forEach(function(item) {
            html += '<li>' + escapeHtml(item) + '</li>';
          });
        }
        html += '</ul>';
        html += '</section>';
      });
    }

    html += '</article>';
    return html;
  }

  // ============================================================
  // DESTEK SAYFASI İÇERİĞİ
  // ============================================================
  function initSurumPage(data) {
    if (!data || !data.versions) return;

    var tabsContainer = document.getElementById(data.tabsId);
    var contentContainer = document.getElementById(data.contentId);
    if (!tabsContainer || !contentContainer) return;

    var versions = data.versions;

    // Sekmeleri oluştur
    tabsContainer.innerHTML = '';
    versions.forEach(function(v, idx) {
      var tab = document.createElement('button');
      tab.type = 'button';
      tab.className = 'destek-surum-tab' + (idx === 0 ? ' active' : '');
      tab.setAttribute('aria-pressed', idx === 0 ? 'true' : 'false');
      tab.setAttribute('data-version-id', v.id);
      tab.textContent = 'v' + v.version;
      tab.onclick = function() {
        // Tüm sekmeleri pasif yap
        tabsContainer.querySelectorAll('.destek-surum-tab').forEach(function(t) {
          t.classList.remove('active');
          t.setAttribute('aria-pressed', 'false');
        });
        tab.classList.add('active');
        tab.setAttribute('aria-pressed', 'true');
        // İçeriği güncelle
        showVersionContent(contentContainer, v);
      };
      tabsContainer.appendChild(tab);
    });

    // İlk sürümü göster
    if (versions.length > 0) {
      showVersionContent(contentContainer, versions[0]);
    }
  }

  function showVersionContent(container, version) {
    container.innerHTML = buildVersionCardHTML(version);
  }

  // ============================================================
  // YARDIMCI FONKSİYONLAR
  // ============================================================
  function escapeHtml(str) {
    if (!str) return '';
    var div = document.createElement('div');
    div.appendChild(document.createTextNode(str));
    return div.innerHTML;
  }

  function formatDate(dateStr) {
    if (!dateStr) return '';
    try {
      var parts = dateStr.split('-');
      var months = [
        'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
        'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'
      ];
      var day = parseInt(parts[2], 10);
      var month = months[parseInt(parts[1], 10) - 1] || parts[1];
      var year = parts[0];
      return day + ' ' + month + ' ' + year;
    } catch(e) {
      return dateStr;
    }
  }

  // ============================================================
  // OLAY DİNLEYİCİLERİ
  // ============================================================
  $(document).ready(function() {
    if (typeof Shiny !== 'undefined') {
      Shiny.addCustomMessageHandler('initSurumPage', function(data) {
        initSurumPage(data);
      });
    }
  });
})();
