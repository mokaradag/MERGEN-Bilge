// Dosya Yolu: www/js/destek_form.js
// Açıklama: Destek sayfası etkileşimleri.
//           Memnuniyet seçici, NPS puanlama, etiket/kategori seçimi,
//           dosya sürükle-bırak, konu ekleme/silme, form sıfırlama ve
//           destek merkezi satırlarından sekme geçişi.

// ==============================================================================
// SEÇİM DURUMU
// ==============================================================================

/**
 * Seçim düğmesinin etkin durumunu sınıf ve aria-pressed ile birlikte yazar
 * @param {HTMLElement} el - Seçim düğmesi
 * @param {boolean} etkin - Seçili mi
 */
function destekEtkin(el, etkin) {
  el.classList.toggle('active', etkin);
  if (el.hasAttribute('aria-pressed')) el.setAttribute('aria-pressed', etkin ? 'true' : 'false');
}

// ==============================================================================
// MEMNUNİYET SEÇİCİ (Tekrar tıklayarak iptal edilebilir)
// ==============================================================================

/**
 * Memnuniyet puanını seç veya iptal et (emoji butonları)
 * @param {string} inputId - Shiny gizli input ID'si
 * @param {number} value - Seçilen puan (1-5)
 */
function destekSelectSatisfaction(inputId, value) {
  var hiddenInput = document.getElementById(inputId);
  if (!hiddenInput) return;

  var container = hiddenInput.closest('.destek-form-group');
  var items = container.querySelectorAll('.destek-satisfaction-item');
  var currentValue = hiddenInput.value;

  // Aynı değere tıklanırsa iptal et (toggle)
  if (currentValue === String(value)) {
    items.forEach(function(item) {
      destekEtkin(item, false);
    });
    hiddenInput.value = '';
    Shiny.setInputValue(inputId, '', {priority: 'event'});
  } else {
    // Yeni değer seç
    items.forEach(function(item) {
      destekEtkin(item, false);
    });
    var selected = container.querySelector('.destek-satisfaction-item[data-value="' + value + '"]');
    if (selected) {
      destekEtkin(selected, true);
    }
    hiddenInput.value = value;
    Shiny.setInputValue(inputId, value, {priority: 'event'});
  }

  // Hata mesajını gizle
  var errorEl = document.getElementById(inputId.replace('memnuniyet', 'hata_memnuniyet'));
  if (errorEl) errorEl.style.display = 'none';
}

// ==============================================================================
// NPS SEÇİCİ (Tekrar tıklayarak iptal edilebilir)
// ==============================================================================

/**
 * NPS puanını seç veya iptal et (0-10 butonları)
 * @param {string} inputId - Shiny gizli input ID'si
 * @param {number} value - Seçilen puan (0-10)
 */
function destekSelectNPS(inputId, value) {
  var hiddenInput = document.getElementById(inputId);
  if (!hiddenInput) return;

  var container = hiddenInput.closest('.destek-form-group');
  var buttons = container.querySelectorAll('.destek-nps-btn');
  var currentValue = hiddenInput.value;

  // Aynı değere tıklanırsa iptal et (toggle)
  if (currentValue === String(value)) {
    buttons.forEach(function(btn) {
      destekEtkin(btn, false);
    });
    hiddenInput.value = '';
    Shiny.setInputValue(inputId, '', {priority: 'event'});
  } else {
    // Yeni değer seç
    buttons.forEach(function(btn) {
      destekEtkin(btn, false);
    });
    var selected = container.querySelector('.destek-nps-btn[data-value="' + value + '"]');
    if (selected) {
      destekEtkin(selected, true);
    }
    hiddenInput.value = value;
    Shiny.setInputValue(inputId, value, {priority: 'event'});
  }
}

// ==============================================================================
// ETİKET SEÇİCİ (Çoklu)
// ==============================================================================

/**
 * Etiket seçimini değiştir (toggle)
 * @param {HTMLElement} el - Tıklanan etiket butonu
 * @param {string} inputId - Shiny gizli input ID'si
 */
function destekToggleTag(el, inputId) {
  destekEtkin(el, !el.classList.contains('active'));

  // Seçili etiketleri topla
  var container = el.closest('.destek-tags-container');
  var activeTags = container.querySelectorAll('.destek-tag-btn.active');
  var values = Array.from(activeTags).map(function(btn) {
    return btn.getAttribute('data-tag');
  });

  var combinedValue = values.join(',');
  document.getElementById(inputId).value = combinedValue;
  Shiny.setInputValue(inputId, combinedValue, {priority: 'event'});
}

// ==============================================================================
// KATEGORİ SEÇİCİ (Çoklu)
// ==============================================================================

/**
 * Kategori seçimini değiştir (toggle)
 * @param {HTMLElement} el - Tıklanan kategori butonu
 * @param {string} inputId - Shiny gizli input ID'si
 */
function destekToggleCategory(el, inputId) {
  destekEtkin(el, !el.classList.contains('active'));

  var container = el.closest('.destek-category-container');
  var activeCategories = container.querySelectorAll('.destek-category-btn.active');
  var values = Array.from(activeCategories).map(function(btn) {
    return btn.getAttribute('data-category');
  });

  var combinedValue = values.join(',');
  document.getElementById(inputId).value = combinedValue;
  Shiny.setInputValue(inputId, combinedValue, {priority: 'event'});

  // Hata mesajını gizle
  var errorEl = document.getElementById(inputId.replace('secili_kategoriler', 'hata_kategoriler'));
  if (errorEl && values.length > 0) errorEl.style.display = 'none';
}

// ==============================================================================
// ÖNCELİK SEÇİCİ (Tekli - tekrar tıklayarak iptal edilebilir)
// ==============================================================================

/**
 * Öncelik seviyesini seç veya iptal et
 * @param {HTMLElement} el - Tıklanan öncelik butonu
 * @param {string} inputId - Shiny gizli input ID'si
 */
function destekSelectPriority(el, inputId) {
  var container = el.closest('.destek-priority-container');
  var hiddenInput = document.getElementById(inputId);
  if (!hiddenInput) return;

  var currentValue = hiddenInput.value;
  var clickedValue = el.getAttribute('data-priority');

  // Aynı değere tıklanırsa iptal et (toggle)
  if (currentValue === clickedValue) {
    container.querySelectorAll('.destek-priority-btn').forEach(function(btn) {
      destekEtkin(btn, false);
    });
    hiddenInput.value = '';
    Shiny.setInputValue(inputId, '', {priority: 'event'});
  } else {
    // Yeni değer seç
    container.querySelectorAll('.destek-priority-btn').forEach(function(btn) {
      destekEtkin(btn, false);
    });
    destekEtkin(el, true);
    hiddenInput.value = clickedValue;
    Shiny.setInputValue(inputId, clickedValue, {priority: 'event'});
  }
}

// ==============================================================================
// ONAY KUTUSU (CHECKBOX) - "0" ve "1" değerleri ile çalışır
// ==============================================================================

/**
 * İletişim izni onay kutusunu değiştir
 * @param {string} inputId - Shiny gizli input ID'si
 */
function destekToggleCheckbox(inputId) {
  var hiddenInput = document.getElementById(inputId);
  var visualCheckbox = document.getElementById(inputId.replace('iletisim_izni', 'iletisim_checkbox_visual'));

  if (!hiddenInput || !visualCheckbox) return;

  var isChecked = hiddenInput.value === '1';
  hiddenInput.value = isChecked ? '0' : '1';

  visualCheckbox.classList.toggle('checked', !isChecked);
  var sarmal = visualCheckbox.closest('[role="checkbox"]');
  if (sarmal) sarmal.setAttribute('aria-checked', isChecked ? 'false' : 'true');

  Shiny.setInputValue(inputId, hiddenInput.value, {priority: 'event'});
}

// ==============================================================================
// KARAKTER SAYACI
// ==============================================================================

/**
 * Metin alanı karakter sayacını güncelle
 * @param {HTMLTextAreaElement} textarea - Metin alanı
 * @param {string} counterId - Sayaç span ID'si
 */
function destekUpdateCharCount(textarea, counterId) {
  var counter = document.getElementById(counterId);
  if (!counter) return;

  var count = textarea.value.length;
  var max = textarea.getAttribute('maxlength') || 500;
  counter.textContent = count + ' / ' + max;

  if (count > max * 0.9) {
    counter.classList.add('destek-limit-warning');
  } else {
    counter.classList.remove('destek-limit-warning');
  }
}

// ==============================================================================
// KONU EKLEME / SİLME (Dinamik "Konu" / "Konular" etiketi)
// ==============================================================================

// Konu sayacı (benzersiz ID üretimi için)
var destekKonuSayac = 1;

/**
 * Konu etiketini güncelle (tekil/çoğul)
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekUpdateKonuLabel(nsPrefix) {
  var container = document.getElementById(nsPrefix + 'konular_container');
  if (!container) return;

  var rows = container.querySelectorAll('.destek-konu-row');
  var label = document.getElementById(nsPrefix + 'konu_label');
  if (label) {
    if (rows.length > 1) {
      label.textContent = 'Konular';
    } else {
      label.textContent = 'Konu';
    }
    // CSS ::after ile yıldız ekleniyor, ek HTML gerekmez
  }
}

/**
 * Yeni konu girişi ekle
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekAddKonu(nsPrefix) {
  destekKonuSayac++;
  var container = document.getElementById(nsPrefix + 'konular_container');
  if (!container) return;

  var row = document.createElement('div');
  row.className = 'destek-konu-row';
  row.setAttribute('data-index', destekKonuSayac);

  var input = document.createElement('input');
  input.type = 'text';
  input.className = 'destek-text-input destek-konu-input';
  input.id = nsPrefix + 'konu_' + destekKonuSayac;
  input.placeholder = 'Örn: Profil resmi yüklenmiyor';
  input.maxLength = 200;
  // Her tuş vuruşunda konuları topla
  input.oninput = function() {
    destekCollectKonular(nsPrefix);
  };

  var deleteBtn = document.createElement('button');
  deleteBtn.className = 'destek-konu-sil-btn';
  deleteBtn.type = 'button';
  deleteBtn.setAttribute('aria-label', 'Konuyu kaldır');
  deleteBtn.title = 'Konuyu kaldır';
  deleteBtn.innerHTML = '<i class="fas fa-xmark" aria-hidden="true"></i>';
  deleteBtn.setAttribute('data-index', destekKonuSayac);
  deleteBtn.onclick = function() {
    row.remove();
    destekCollectKonular(nsPrefix);
    destekUpdateKonuLabel(nsPrefix);
  };

  row.appendChild(input);
  row.appendChild(deleteBtn);
  container.appendChild(row);

  input.focus();

  // Etiketi güncelle
  destekUpdateKonuLabel(nsPrefix);
}

/**
 * Tüm konu girişlerini topla ve Shiny'ye gönder
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekCollectKonular(nsPrefix) {
  var container = document.getElementById(nsPrefix + 'konular_container');
  if (!container) return;

  var inputs = container.querySelectorAll('.destek-text-input');
  var values = [];
  inputs.forEach(function(input) {
    var val = input.value.trim();
    if (val) values.push(val);
  });

  var combined = values.join(' || ');
  Shiny.setInputValue(nsPrefix + 'konular_birlesik', combined, {priority: 'event'});

  // Geçerli değer varsa hata mesajını gizle
  if (combined.length > 0) {
    var errorEl = document.getElementById(nsPrefix + 'hata_konular');
    if (errorEl) errorEl.style.display = 'none';
  }
}

// ==============================================================================
// DOSYA SÜRÜKLE-BIRAK
// ==============================================================================

/**
 * Sürükle-bırak dosya işleme
 * @param {DragEvent} event - Sürükleme olayı
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekHandleDrop(event, nsPrefix) {
  event.preventDefault();
  event.currentTarget.classList.remove('destek-drag-over');

  var files = event.dataTransfer.files;
  if (!files || files.length === 0) return;

  // Shiny dosya yükleme mekanizmasını kullanarak dosyaları işle
  var fileInput = document.getElementById(nsPrefix + 'dosya_input');
  if (fileInput) {
    // DataTransfer nesnesini oluştur
    var dt = new DataTransfer();
    for (var i = 0; i < files.length; i++) {
      var file = files[i];
      // Kabul edilen dosya türlerini kontrol et
      var validTypes = ['image/png', 'image/jpeg', 'image/gif', 'video/mp4'];
      if (validTypes.indexOf(file.type) !== -1) {
        if (file.size <= 10 * 1024 * 1024) {
          dt.items.add(file);
        }
      }
    }
    fileInput.files = dt.files;
    // Change olayını tetikle (Shiny'nin dosyayı algılaması için)
    $(fileInput).trigger('change');
  }
}

/**
 * Yüklenen dosya listesini güncelle
 * @param {string} nsPrefix - Modül namespace öneki
 * @param {Array} files - Dosya bilgileri dizisi [{name, size}]
 */
function destekUpdateFileList(nsPrefix, files) {
  var listContainer = document.getElementById(nsPrefix + 'dosya_listesi');
  if (!listContainer) return;

  listContainer.innerHTML = '';

  if (!files || files.length === 0) return;

  files.forEach(function(file, index) {
    var item = document.createElement('div');
    item.className = 'destek-file-item';

    var sizeMB = (Number(file.size) / (1024 * 1024)).toFixed(2);
    var ad = String(file.name == null ? '' : file.name);
    var truncName = ad.length > 30 ? ad.substring(0, 27) + '...' : ad;

    // Dosya adı kullanıcı verisidir: işaretleme sabit kalır, ad yalnızca
    // textContent ile yazılır (HTML olarak ayrıştırılmaz).
    var icon = document.createElement('i');
    icon.className = 'fas fa-file destek-file-item-icon';

    var info = document.createElement('div');
    info.className = 'destek-file-item-info';
    var nameEl = document.createElement('div');
    nameEl.className = 'destek-file-item-name';
    nameEl.textContent = truncName;
    var sizeEl = document.createElement('div');
    sizeEl.className = 'destek-file-item-size';
    sizeEl.textContent = sizeMB + ' MB';
    info.appendChild(nameEl);
    info.appendChild(sizeEl);

    var removeBtn = document.createElement('button');
    removeBtn.className = 'destek-file-item-remove';
    removeBtn.type = 'button';
    removeBtn.title = 'Kaldır';
    removeBtn.setAttribute('aria-label', 'Dosyayı kaldır');
    var removeIcon = document.createElement('i');
    removeIcon.className = 'fas fa-xmark';
    removeBtn.appendChild(removeIcon);
    removeBtn.addEventListener('click', function() {
      destekRemoveFile(nsPrefix, index + 1);
    });

    item.appendChild(icon);
    item.appendChild(info);
    item.appendChild(removeBtn);

    listContainer.appendChild(item);
  });
}

/**
 * Dosyayı listeden kaldır
 * @param {string} nsPrefix - Modül namespace öneki
 * @param {number} index - Dosya indeksi (1-tabanlı)
 */
function destekRemoveFile(nsPrefix, index) {
  Shiny.setInputValue(nsPrefix + 'dosya_sil', index, {priority: 'event'});
}

// ==============================================================================
// FORM SIFIRLAMA
// ==============================================================================

/**
 * Geri bildirim formunu sıfırla
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekResetFeedbackForm(nsPrefix) {
  // Memnuniyet seçimini temizle
  document.querySelectorAll('.destek-satisfaction-item').forEach(function(item) {
    destekEtkin(item, false);
  });
  var memnuniyetInput = document.getElementById(nsPrefix + 'memnuniyet');
  if (memnuniyetInput) {
    memnuniyetInput.value = '';
    Shiny.setInputValue(nsPrefix + 'memnuniyet', '', {priority: 'event'});
  }

  // NPS seçimini temizle
  document.querySelectorAll('.destek-nps-btn').forEach(function(btn) {
    destekEtkin(btn, false);
  });
  var npsInput = document.getElementById(nsPrefix + 'nps_puan');
  if (npsInput) {
    npsInput.value = '';
    Shiny.setInputValue(nsPrefix + 'nps_puan', '', {priority: 'event'});
  }

  // Etiketleri temizle
  document.querySelectorAll('.destek-tag-btn').forEach(function(btn) {
    destekEtkin(btn, false);
  });
  var tagsInput = document.getElementById(nsPrefix + 'secili_etiketler');
  if (tagsInput) {
    tagsInput.value = '';
    Shiny.setInputValue(nsPrefix + 'secili_etiketler', '', {priority: 'event'});
  }

  // Metin alanlarını temizle
  ['en_cok_sevilen', 'gelistirme'].forEach(function(fieldId) {
    var textarea = document.getElementById(nsPrefix + fieldId);
    if (textarea) textarea.value = '';
  });

  // Sayaçları sıfırla
  ['sevilen_counter', 'gelistirme_counter'].forEach(function(counterId) {
    var counter = document.getElementById(nsPrefix + counterId);
    if (counter) {
      counter.textContent = '0 / 500';
      counter.classList.remove('destek-limit-warning');
    }
  });

  // İletişim iznini sıfırla (değer: "0")
  var iletisimInput = document.getElementById(nsPrefix + 'iletisim_izni');
  var checkboxVisual = document.getElementById(nsPrefix + 'iletisim_checkbox_visual');
  if (iletisimInput) {
    iletisimInput.value = '0';
    Shiny.setInputValue(nsPrefix + 'iletisim_izni', '0', {priority: 'event'});
  }
  if (checkboxVisual) {
    checkboxVisual.classList.remove('checked');
    var sarmal = checkboxVisual.closest('[role="checkbox"]');
    if (sarmal) sarmal.setAttribute('aria-checked', 'false');
  }
}

/**
 * Hata bildirim formunu sıfırla
 * @param {string} nsPrefix - Modül namespace öneki
 */
function destekResetBugForm(nsPrefix) {
  // Konu girişlerini tek girişe indir
  var konuContainer = document.getElementById(nsPrefix + 'konular_container');
  if (konuContainer) {
    var rows = konuContainer.querySelectorAll('.destek-konu-row');
    rows.forEach(function(row, i) {
      if (i === 0) {
        var input = row.querySelector('.destek-text-input');
        if (input) input.value = '';
      } else {
        row.remove();
      }
    });
  }

  // Konu etiketini güncelle
  destekUpdateKonuLabel(nsPrefix);

  // Konuları sıfırla
  Shiny.setInputValue(nsPrefix + 'konular_birlesik', '', {priority: 'event'});

  // Kategorileri temizle
  var katContainer = document.getElementById(nsPrefix + 'kategori_container');
  if (katContainer) {
    katContainer.querySelectorAll('.destek-category-btn').forEach(function(btn) {
      destekEtkin(btn, false);
    });
  }
  var katInput = document.getElementById(nsPrefix + 'secili_kategoriler');
  if (katInput) {
    katInput.value = '';
    Shiny.setInputValue(nsPrefix + 'secili_kategoriler', '', {priority: 'event'});
  }

  // Önceliği temizle (seçim yok)
  var oncContainer = document.getElementById(nsPrefix + 'oncelik_container');
  if (oncContainer) {
    oncContainer.querySelectorAll('.destek-priority-btn').forEach(function(btn) {
      destekEtkin(btn, false);
    });
  }
  var oncInput = document.getElementById(nsPrefix + 'secili_oncelik');
  if (oncInput) {
    oncInput.value = '';
    Shiny.setInputValue(nsPrefix + 'secili_oncelik', '', {priority: 'event'});
  }

  // Açıklamayı temizle
  var aciklama = document.getElementById(nsPrefix + 'hata_aciklama');
  if (aciklama) aciklama.value = '';

  var aciklamaCounter = document.getElementById(nsPrefix + 'aciklama_counter');
  if (aciklamaCounter) {
    aciklamaCounter.textContent = '0 / 500';
    aciklamaCounter.classList.remove('destek-limit-warning');
  }

  // Dosya listesini temizle
  var dosyaListesi = document.getElementById(nsPrefix + 'dosya_listesi');
  if (dosyaListesi) dosyaListesi.innerHTML = '';

  // Hata mesajlarını gizle
  ['hata_konular', 'hata_kategoriler', 'hata_aciklama_msg'].forEach(function(id) {
    var el = document.getElementById(nsPrefix + id);
    if (el) el.style.display = 'none';
  });
}

// ==============================================================================
// KLAVYE KISAYOLLARI
// ==============================================================================

// Form gönderimi için Ctrl+Enter / Cmd+Enter kısayolu. Yalnız ekranda görünen
// destek formu gönderilir; başka sayfadaki (ör. Ana Söyleşi) kısayol gizli
// geri bildirim formunu tetiklemez.
document.addEventListener('keydown', function(e) {
  if (e.isComposing) return;
  if (e.key === 'Enter' && e.repeat && e.target.closest(
    '.destek-checkbox-wrapper, .destek-submit-btn, .destek-satisfaction-item, .destek-nps-btn, .destek-tag-btn, .destek-category-btn, .destek-priority-btn'
  )) {
    e.preventDefault();
    return;
  }
  if (!(e.ctrlKey || e.metaKey) || e.key !== 'Enter') return;
  if (e.defaultPrevented || e.repeat ||
      $('.modal:visible, [aria-modal="true"]:visible').length) return;
  var form = e.target.closest('.destek-tab-content');
  if (!form) return;
  for (const dugme of form.querySelectorAll('.destek-tab-content .destek-submit-btn')) {
    if (!dugme.disabled && dugme.offsetParent !== null) {
      e.preventDefault();
      dugme.click();
      return;
    }
  }
});

// ==============================================================================
// DESTEK MERKEZİ GEZİNMESİ
// ==============================================================================

// Merkez satırları ve alt sayfa dönüş bağlantısı gizli kenar çubuğu sekmesini
// açar (sekme yönlendirmesi ve sunucu denetimi aynı kalır). data-destek-sekme
// verilmişse Geri Bildirim & Hata sayfasında ilgili bölüm düğmesi tıklanır.
document.addEventListener('click', function(olay) {
  var oge = olay.target.closest ? olay.target.closest('[data-destek-git]') : null;
  if (!oge) return;
  olay.preventDefault();
  var hedef = oge.getAttribute('data-destek-git');
  var baglanti = document.querySelector('.sidebar-menu a[data-value="' + hedef + '"]');
  if (baglanti) baglanti.click();
  var sekme = oge.getAttribute('data-destek-sekme');
  var dugme = sekme ? document.getElementById(sekme) : null;
  if (dugme) dugme.click();
  var odak = dugme || document.querySelector('.tab-pane.active .destek-page :is(button, input, textarea, a[href])');
  if (odak) odak.focus();
});
