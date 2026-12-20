// www/js/surum_bilgilendirme.js
// Dosya Yolu: www/js/surum_bilgilendirme.js
// Açıklama: Destek > Yenilikler sayfasındaki sürüm içeriğini (sekmeler ve
// sürüm kartları) yönetir.

(function() {
  'use strict';

  // ============================================================
  // SÜRÜM KARTI HTML OLUŞTURMA
  // ============================================================
  function buildVersionCardHTML(version, isCurrent) {
    var html = '<div class="surum-card' + (isCurrent ? ' current' : '') + '">';

    // Başlık satırı
    html += '<div class="surum-card-header">';
    html += '<span class="surum-card-version">v' + escapeHtml(version.version) + '</span>';
    if (version.badge) {
      html += '<span class="surum-card-badge">' + escapeHtml(version.badge) + '</span>';
    }
    html += '<span class="surum-card-date">' + formatDate(version.date) + '</span>';
    html += '</div>';

    // Başlık
    html += '<h4 class="surum-card-title">' + escapeHtml(version.title) + '</h4>';

    // Öne çıkan özellikler
    if (version.highlights && version.highlights.length > 0) {
      html += '<div class="surum-highlights">';
      version.highlights.forEach(function(h) {
        html += '<span class="surum-highlight-tag">' + escapeHtml(h) + '</span>';
      });
      html += '</div>';
    }

    // Detay kategorileri
    if (version.details && version.details.length > 0) {
      version.details.forEach(function(section) {
        html += '<div class="surum-detail-section">';
        html += '<div class="surum-detail-title">';
        html += '<i class="fas fa-' + escapeHtml(section.icon || 'circle') + '"></i>';
        html += escapeHtml(section.category);
        html += '</div>';
        html += '<ul class="surum-detail-list">';
        if (section.items) {
          section.items.forEach(function(item) {
            html += '<li>' + escapeHtml(item) + '</li>';
          });
        }
        html += '</ul>';
        html += '</div>';
      });
    }

    html += '</div>';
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
    var currentVersion = data.current_version;

    // Sekmeleri oluştur
    tabsContainer.innerHTML = '';
    versions.forEach(function(v, idx) {
      var tab = document.createElement('button');
      tab.className = 'destek-surum-tab' + (idx === 0 ? ' active' : '');
      tab.setAttribute('data-version-id', v.id);
      tab.textContent = 'v' + v.version;
      tab.onclick = function() {
        // Tüm sekmeleri pasif yap
        tabsContainer.querySelectorAll('.destek-surum-tab').forEach(function(t) {
          t.classList.remove('active');
        });
        tab.classList.add('active');
        // İçeriği güncelle
        showVersionContent(contentContainer, v, v.version === currentVersion);
      };
      tabsContainer.appendChild(tab);
    });

    // İlk sürümü göster
    if (versions.length > 0) {
      showVersionContent(contentContainer, versions[0], versions[0].version === currentVersion);
    }
  }

  function showVersionContent(container, version, isCurrent) {
    container.innerHTML = buildVersionCardHTML(version, isCurrent);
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
