/* ==========================================================================
 * Dosya: www/js/ortak_oturumlar.js
 * Açıklama: Ortak Oturumlar istemci köprüsü.
 *   - data-oo-hedef-input taşıyan butonlar için delege tıklama: hedef Shiny
 *     input'una {id, nonce} yazar (dinamik DT/renderUI yüzeylerinde güvenli).
 *   - Canlı durum kalp atışı: 30 sn'de bir sunucuya sayfa bilgisiyle bildirir
 *     (sunucu tarafı ayrıca 20 sn kısma uygular). Kalp atışı UYGULAMA
 *     GENELİNDEDİR: kullanıcı hangi sayfada olursa olsun gönderilir; böylece
 *     başka sayfalardaki oturum açmış kullanıcılar da "çevrim içi" görünür.
 *   - Oda çekmecesi, "⋯" menüsü, gönderim türü seçicisi, Enter ile gönderme
 *     ve yanıt kopyalama.
 * Not: Dosya adları/kimlikler CSS seçicisine ASLA enterpolasyonla gömülmez;
 * değerler dataset üzerinden düz metin olarak okunur (seçici güvenliği).
 * ========================================================================== */

(function () {
  'use strict';

  var OO_HEARTBEAT_MS = 30000;
  var heartbeatTimer = null;

  function ooSetInput(inputId, payload) {
    if (!inputId || typeof Shiny === 'undefined') {
      return;
    }
    if (typeof Shiny.setInputValue === 'function') {
      Shiny.setInputValue(inputId, payload, { priority: 'event' });
    } else if (typeof Shiny.onInputChange === 'function') {
      // Eski Shiny istemcileri için geriye dönük uyumlu yol.
      Shiny.onInputChange(inputId, payload);
    }
  }

  // Oda-açık kök sınıfı TEK yerden uygulanır: .content-wrapper paylaşılan bir
  // kabuktur (tüm sekmeler aynı kabı kullanır). Sınıf yalnızca (1) oda açıkken
  // VE (2) Ortak Çalışmalar hub sekmesi gerçekten görünürken durur; kullanıcı
  // başka bir sayfaya geçince kaldırılır. Aksi halde 100vh/overflow kilidi
  // diğer tüm sayfaların yerleşimini bozar (uygulama geneli daralma/kırpılma
  // regresyonunun kök nedeni).
  function ooKokSinifiniGuncelle() {
    var kok = document.querySelector('.content-wrapper');
    if (!kok) {
      return;
    }

    var hub = document.querySelector('.ortak-calismalar-container[data-oo-sayfa="hub"]');
    var odaAcik = !!(hub && hub.classList.contains('oo-oda-acik'));

    var hubGorunur = false;
    if (hub) {
      var pane = hub.closest('.tab-pane');
      hubGorunur = !pane || pane.classList.contains('active');
    }

    kok.classList.toggle('oo-oda-acik-kok', odaAcik && hubGorunur);
  }

  window.MergenOrtakOturum = window.MergenOrtakOturum || {};
  window.MergenOrtakOturum.kokGuncelle = ooKokSinifiniGuncelle;

  // Sekme geçişleri: shinydashboard sekmeleri Bootstrap jQuery olayı yayar;
  // hash tabanlı gezinme için hashchange de dinlenir.
  if (window.jQuery) {
    window.jQuery(document).on('shown.bs.tab', 'a[data-toggle="tab"]', function () {
      window.setTimeout(ooKokSinifiniGuncelle, 0);
    });
  }
  window.addEventListener('hashchange', function () {
    window.setTimeout(ooKokSinifiniGuncelle, 0);
  });

  // --- Oda çekmecesi ve "⋯" menüsü ---------------------------------------------
  // Çekmece ve menü kapalıyken display:none DEĞİL, visibility ile gizlenir;
  // içlerindeki Shiny çıktıları (katılımcılar, belgeler, indirme bağlantısı)
  // askıya alınmaz.
  function ooCekmeceAriaEsitle(oda, bolum) {
    if (!oda) return;
    var cekmece = oda.querySelector('[data-oo-cekmece]');
    var hedefId = cekmece && cekmece.id ? cekmece.id : '';
    oda.querySelectorAll('[data-oo-cekmece-ac]').forEach(function (btn) {
      if (hedefId) btn.setAttribute('aria-controls', hedefId);
      btn.setAttribute('aria-expanded', String(!!bolum && btn.getAttribute('data-oo-cekmece-ac') === bolum));
    });
  }

  function ooCekmeceAyarla(oda, bolum, odagiDondur) {
    if (!oda) return;
    var onceki = oda.dataset.ooBolum;
    var oncekiOdak = document.activeElement;
    oda.classList.toggle('oo-cekmece-acik', !!bolum);
    var cekmece = oda.querySelector('[data-oo-cekmece]');
    cekmece.inert = !bolum;
    if (bolum) {
      oda.dataset.ooBolum = bolum;
      ooCekmeceAriaEsitle(oda, bolum);
      var kapatBtn = cekmece.querySelector('[data-oo-cekmece-kapat]');
      if (kapatBtn) {
        kapatBtn.focus({ preventScroll: true });
        if (document.activeElement !== kapatBtn && typeof window.requestAnimationFrame === 'function') {
          window.requestAnimationFrame(function () {
            if (oda.dataset.ooBolum === bolum &&
                (document.activeElement === document.body || document.activeElement === oncekiOdak || !document.activeElement)) {
              kapatBtn.focus({ preventScroll: true });
            }
          });
        }
      }
      var icerik = cekmece.querySelector('.oo-cekmece-icerik');
      var hedef = icerik.querySelector(bolum === 'katilimcilar' ? '.oo-katilimcilar' : '.oo-belgeler');
      icerik.scrollTop = bolum === 'calisma' ? 0 :
        icerik.scrollTop + hedef.getBoundingClientRect().top - icerik.getBoundingClientRect().top;
    } else {
      delete oda.dataset.ooBolum;
      ooCekmeceAriaEsitle(oda, null);
      if (!odagiDondur) return;
      // Shiny belge sayısını güncellerken düğmenin kendisini de yeniler.
      var acan = onceki === 'katilimcilar' && oda.querySelector('.oo-avatar-yigini');
      if (!acan || !acan.getClientRects().length) acan = oda.querySelector('.oo-btn-cekmece');
      if (acan) acan.focus();
    }
  }

  document.addEventListener('focusin', function(ev) {
    ooMenuKapat(ev.target.closest?.('.oo-oda-menu'));
  });

  function ooMenuKapat(haric) {
    var acik = document.querySelectorAll('.oo-oda-menu.oo-menu-acik');
    for (var i = 0; i < acik.length; i++) {
      if (acik[i] === haric) {
        continue;
      }
      acik[i].classList.remove('oo-menu-acik');
      acik[i].querySelector('.oo-oda-menu-liste').inert = true;
      var dugme = acik[i].querySelector('[data-oo-menu-ac]');
      if (dugme) {
        dugme.setAttribute('aria-expanded', 'false');
      }
    }
  }

  document.addEventListener('click', function (ev) {
    var hedef = ev.target && ev.target.closest ? ev.target : null;
    if (!hedef) {
      return;
    }

    var menuDugme = hedef.closest('[data-oo-menu-ac]');
    var menu = hedef.closest('.oo-oda-menu');
    if (menuDugme && menu) {
      ev.preventDefault();
      var acilacak = !menu.classList.contains('oo-menu-acik');
      ooMenuKapat(menu);
      menu.classList.toggle('oo-menu-acik', acilacak);
      menu.querySelector('.oo-oda-menu-liste').inert = !acilacak;
      menuDugme.setAttribute('aria-expanded', acilacak ? 'true' : 'false');
      return;
    }
    // Menü öğesi seçilince veya dışarı tıklanınca menü kapanır; odak kaybolmaz.
    if (menu && hedef.closest('.oo-oda-menu-oge, a[download], a.shiny-download-link')) {
      menu.querySelector('[data-oo-menu-ac]')?.focus();
    }
    ooMenuKapat(null);

    // Kullanıcının genişlettiği kod bloğunda akış dibe sıçramasın.
    if (hedef.closest('[id$="-mesaj_akisi"] .code-collapse-btn, [id$="-mesaj_akisi"] .code-collapse-info')) {
      var akisKabi = hedef.closest('[id$="-mesaj_akisi"]');
      if (akisKabi) {
        akisKabi._ooYakinDip = false;
        akisKabi._ooSonKonum = akisKabi.scrollTop;
      }
    }

    var ac = hedef.closest('[data-oo-cekmece-ac]');
    if (ac) {
      ev.preventDefault();
      var oda = ac.closest('.oo-oda-yerlesim');
      var bolum = ac.getAttribute('data-oo-cekmece-ac');
      ooCekmeceAyarla(oda, oda.dataset.ooBolum === bolum ? null : bolum, false);
      return;
    }
    if (hedef.closest('[data-oo-cekmece-kapat]')) {
      ev.preventDefault();
      ooCekmeceAyarla(hedef.closest('.oo-oda-yerlesim'), null, true);
      return;
    }
    // Çekmece açıkken ana sütuna tıklamak çekmeceyi kapatır.
    var acikOda = document.querySelector('.oo-oda-yerlesim.oo-cekmece-acik');
    var senaryo = hedef.closest('.oo-by-senaryo-btn');
    if (senaryo) {
      var odaKoku = senaryo.closest('.oo-oda-yerlesim');
      var alan = odaKoku.querySelector('.oo-composer-girdi');
      if (alan) alan._ooSenaryo = { oda: odaKoku.dataset.ooOda, taslak: alan.value,
        sablon: senaryo.dataset.ooSablon, mod: alan.closest('.oo-composer')?.getAttribute('data-oo-mod') };
      if (odaKoku === acikOda) ooCekmeceAyarla(odaKoku, null, false);
    }
    if (acikOda && hedef.closest('.oo-oda-ana-panel') && !hedef.closest('.modal')) {
      ooCekmeceAyarla(acikOda, null, false);
    }
  });

  document.addEventListener('keydown', function (ev) {
    if (ev.key !== 'Escape' || ev.defaultPrevented || ev.isComposing || ev.repeat ||
        !ev.target.closest || ev.target.closest('.modal, [aria-modal="true"]') ||
        document.body.classList.contains('modal-open')) {
      return;
    }
    var oda = ev.target.closest('.oo-oda-yerlesim');
    if (!oda && ev.target === document.body) {
      var acik = document.querySelector('.oo-oda-menu.oo-menu-acik, .oo-oda-yerlesim.oo-cekmece-acik');
      if (acik && acik.getClientRects().length) oda = acik.closest('.oo-oda-yerlesim');
    }
    if (!oda) return;
    var menu = oda.querySelector('.oo-oda-menu.oo-menu-acik');
    if (menu) {
      ev.preventDefault();
      var odakIceride = menu.contains(document.activeElement);
      ooMenuKapat(null);
      if (odakIceride || ev.target === document.body) menu.querySelector('[data-oo-menu-ac]').focus();
    } else if (oda.classList.contains('oo-cekmece-acik')) {
      ev.preventDefault();
      ooCekmeceAyarla(oda, null, ev.target === document.body || !!ev.target.closest('[data-oo-cekmece]'));
    }
  });

  // --- Yazma alanı: gönderim türü, Enter ile gönderme ------------------------
  // Bölümlü seçici yalnızca hangi gönder düğmesinin görüneceğini seçer;
  // "Odaya Yaz" ve "Yapay Zekâya Sor" ayrı Shiny eylemleri olarak kalır.
  document.addEventListener('change', function (ev) {
    var secim = ev.target && ev.target.getAttribute ? ev.target : null;
    if (!secim || !secim.hasAttribute('data-oo-mod-sec')) {
      return;
    }
    var composer = secim.closest('.oo-composer');
    if (!composer) {
      return;
    }
    composer.setAttribute('data-oo-mod', secim.getAttribute('data-oo-mod-sec'));
    var girdi = composer.querySelector('.oo-composer-girdi');
    if (girdi && secim.getAttribute('data-oo-yer-tutucu')) {
      girdi.setAttribute('placeholder', secim.getAttribute('data-oo-yer-tutucu'));
    }
  });

  document.addEventListener('keydown', function (ev) {
    var girdi = ev.target;
    if (ev.key !== 'Enter' || ev.shiftKey || ev.isComposing || ev.defaultPrevented ||
        !girdi || !girdi.classList) return;
    if (ev.repeat && girdi.classList.contains('oo-gonder-btn')) ev.preventDefault();
    if (!girdi.classList.contains('oo-composer-girdi')) return;
    ev.preventDefault();
    if (ev.repeat) return;
    var composer = girdi.closest('.oo-composer');
    var mod = composer.getAttribute('data-oo-mod') === 'oda' ? '.oo-btn-odaya-yaz' : '.oo-btn-yz-sor';
    var dugme = composer.querySelector(mod);
    if (dugme && !dugme.disabled) dugme.click();
  });

  // Yalnız gönderilmiş bölümün dışındaki düzenlemeler yeni taslağa aittir.
  document.addEventListener('beforeinput', function(ev) {
    var alan = ev.target;
    var bekleyen = alan._ooBekleyen;
    if (!bekleyen || bekleyen.duzenlendi) return;
    var son = bekleyen.metin.trimEnd().length;
    var gecmis = ev.inputType === 'historyUndo' || ev.inputType === 'historyRedo';
    bekleyen.ekleme = alan.value.startsWith(bekleyen.metin.trimEnd()) && (gecmis ||
      (alan.selectionStart >= son && (ev.inputType.startsWith('insert') ||
       alan.selectionStart > son || alan.selectionEnd > son || ev.inputType.endsWith('Forward'))));
  });

  // Kesin teslim yalnız aynı taslakta kalan önek için önemlidir.
  function ooTeslimleriSuz(alan, metin) {
    let onceki = null;
    for (let kayit = alan._ooBekleyen; kayit; kayit = kayit.onceki) {
      if (kayit.teslim && !metin.startsWith(kayit.metin.trim())) {
        if (onceki) onceki.onceki = kayit.onceki;
        else alan._ooBekleyen = kayit.onceki;
      } else onceki = kayit;
    }
  }

  document.addEventListener('input', function(ev) {
    if (ev.target._ooBekleyen) ooTeslimleriSuz(ev.target, ev.target.value.trim());
    var bekleyen = ev.target._ooBekleyen;
    if (!bekleyen) return;
    if (ev.isComposing && !bekleyen.bilesim) {
      const alan = ev.target;
      bekleyen.bilesim = true;
      alan.addEventListener('compositionend', function() {
        bekleyen.bilesim = false;
        if (bekleyen.onaylandi && alan._ooBekleyen === bekleyen) {
          alan._ooBekleyen = bekleyen.onceki;
          if (!bekleyen.duzenlendi && alan.value.startsWith(bekleyen.metin) &&
              alan.closest('.oo-oda-yerlesim')?.dataset.ooOda === bekleyen.oda) {
            ooTeslimleriSuz(alan, '');
            alan.setRangeText('', 0, bekleyen.metin.length, 'preserve');
            alan.dispatchEvent(new Event('change', { bubbles: true }));
          }
        }
      }, { once: true });
    }
    if (bekleyen.ekleme && !ev.target.value.startsWith(bekleyen.metin)) {
      bekleyen.metin = bekleyen.metin.trimEnd();
    }
    if (!bekleyen.ekleme || !ev.target.value.startsWith(bekleyen.metin)) bekleyen.duzenlendi = true;
    bekleyen.sonDeger = ev.target.value;
    bekleyen.ekleme = false;
  });

  // Onay gelene kadar ikinci eylemi engelle. Bu sırada yazılan metin yeni taslaktır.
  function ooGonderimOnayi(ev) {
    var girdi = ev.target;
    if (!ev.message?.ooGonderim) {
      if (typeof ev.message?.value !== 'string' || !ev.message.value) return;
      const secim = girdi._ooSenaryo;
      if (secim?.sablon !== ev.message.value) return ev.preventDefault();
      delete girdi._ooSenaryo;
      const oda = girdi.closest('.oo-oda-yerlesim');
      if (secim.oda !== oda?.dataset.ooOda || secim.taslak !== girdi.value || girdi._ooBekleyen ||
          secim.mod !== girdi.closest('.oo-composer')?.getAttribute('data-oo-mod')) {
        ev.preventDefault();
        return;
      }
      queueMicrotask(function() {
        if (girdi.isConnected && oda.dataset.ooOda === secim.oda && girdi.value === ev.message.value) {
          oda.querySelector('[data-oo-mod-sec="yz"]')?.click();
          girdi.focus();
        }
      });
      return;
    }
    var bekleyen = girdi._ooBekleyen;
    var sonraki;
    while (bekleyen && bekleyen.nonce !== ev.message.ooGonderim) {
      sonraki = bekleyen;
      bekleyen = bekleyen.onceki;
    }
    // Geç yanıt yalnız kendi kaydını sonuçlandırır, güncel taslağa dokunamaz.
    if (!bekleyen || bekleyen.teslim || sonraki) {
      if (bekleyen && !bekleyen.teslim && !ev.message.tekrarOnayi) {
        if (ev.message.kabul && girdi.value.trim().startsWith(bekleyen.metin.trim())) bekleyen.teslim = true;
        else sonraki.onceki = bekleyen.onceki;
      }
      ev.preventDefault();
      return;
    }
    window.clearTimeout(bekleyen.sure);
    if (ev.message.tekrarOnayi) {
      bekleyen.belirsiz = true;
      ev.preventDefault();
      return;
    }
    if (ev.message.kabul && bekleyen.bilesim) {
      bekleyen.onaylandi = true;
      ev.preventDefault();
      return;
    }
    girdi._ooBekleyen = bekleyen.onceki;
    var oda = girdi.closest('.oo-oda-yerlesim');
    if (ev.message.kabul && oda?.dataset.ooOda === bekleyen.oda &&
        !bekleyen.duzenlendi && girdi.value === (bekleyen.sonDeger ?? bekleyen.metin)) {
      const uzunluk = bekleyen.metin.length;
      const kalan = girdi.value.slice(uzunluk);
      ooTeslimleriSuz(girdi, '');
      ev.message.value = kalan;
      if (document.activeElement === girdi && kalan) {
        const kalanKayit = girdi._ooBekleyen;
        const bas = Math.max(0, girdi.selectionStart - uzunluk);
        const son = Math.max(0, girdi.selectionEnd - uzunluk);
        const yon = girdi.selectionDirection;
        queueMicrotask(function() {
          if (document.activeElement === girdi && girdi.value === kalan && girdi._ooBekleyen === kalanKayit) {
            girdi.setSelectionRange(bas, son, yon);
          }
        });
      }
    } else {
      ev.preventDefault();
    }
  }

  // Yapay zekâ yanıtını panoya kopyala (yalnızca istemci).
  document.addEventListener('click', function (ev) {
    var dugme = ev.target && ev.target.closest ? ev.target.closest('[data-oo-kopyala]') : null;
    if (!dugme) {
      return;
    }
    var govde = dugme.closest('.oo-mesaj-govde');
    var metin = govde && govde.querySelector('.oo-mesaj-metin');
    if (metin) window.copyMessageContent(dugme, window.extractMessageTextFromNode(metin));
  });

  // Delege tıklama: dinamik render edilen kart/satır butonları için tek dinleyici.
  document.addEventListener('click', function (ev) {
    var el = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-hedef-input]')
      : null;

    if (!el) {
      return;
    }

    if (el.classList.contains('oo-liste-satir')) {
      var secim = window.getSelection();
      if (secim && !secim.isCollapsed && el.contains(secim.anchorNode)) return;
    }
    var hedefInput = el.getAttribute('data-oo-hedef-input');
    var kimlik = el.getAttribute('data-oo-oturum-id') ||
      el.getAttribute('data-oo-davet-id') ||
      el.getAttribute('data-oo-dosya-id') ||
      el.getAttribute('data-oo-model-deger') ||
      el.getAttribute('data-oo-arac-temizle') ||
      el.getAttribute('data-oo-kullanici-id');

    if (!hedefInput || kimlik === null || kimlik === undefined) {
      return;
    }

    ev.preventDefault();
    ooSetInput(hedefInput, { id: kimlik, nonce: Date.now() });
  });

  // Delege değişiklik köprüsü: belge bağlam seçim kutuları ve araç-özel ayar
  // girdileri (Derin Düşünme / Detay Seviyesi / Süreç Akışı). Girdiler
  // kontrolsüzdür (DOM canlı durumu taşır); sunucu yalnızca değişikliği alır.
  // Kimlikler CSS seçicisine gömülmez; dataset üzerinden düz okunur.
  document.addEventListener('change', function (ev) {
    var el = ev.target;
    if (!el || !el.getAttribute) {
      return;
    }

    // Ortak belge bağlam seçimi: {id, secili}.
    var secimHedef = el.getAttribute('data-oo-secim-input');
    if (secimHedef) {
      ooSetInput(secimHedef, {
        id: el.getAttribute('data-oo-dosya-id'),
        secili: !!el.checked,
        nonce: Date.now()
      });
      return;
    }

    // Araç ayar değişikliği: {alan, deger}. Checkbox için deger=checked,
    // select için deger=value.
    if (el.getAttribute('data-oo-arac-ayar')) {
      var ayarHedef = el.getAttribute('data-oo-hedef-input');
      if (!ayarHedef) {
        return;
      }
      var deger = (el.type === 'checkbox') ? !!el.checked : el.value;
      ooSetInput(ayarHedef, {
        alan: el.getAttribute('data-oo-alan') || '',
        deger: deger,
        nonce: Date.now()
      });
    }
  });

  // --- Ortak Belgeler sürükle-bırak köprüsü -----------------------------------
  // data-oo-belge-drop yüzeyine bırakılan dosyalar, yüzeyin İÇİNDEKİ gizli
  // fileInput'a atanır ve change tetiklenir: yükleme, mevcut doğrulanmış
  // Shiny sunucu yolundan (ortak_db_belge_yukle) değişmeden geçer. Kimlikler
  // CSS seçicisine gömülmez; girdi yüzey içinden bulunur.
  function ooBelgeDropGirdisi(zone) {
    return zone ? zone.querySelector('input[type="file"]') : null;
  }

  document.addEventListener('dragover', function (ev) {
    var zone = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-belge-drop]')
      : null;
    if (!zone) {
      return;
    }
    ev.preventDefault();
    zone.classList.add('oo-belge-drop-aktif');
  });

  document.addEventListener('dragleave', function (ev) {
    var zone = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-belge-drop]')
      : null;
    if (!zone) {
      return;
    }
    // Yüzeyin gerçekten dışına çıkıldıysa vurgu kaldırılır (iç öğe geçişleri değil).
    if (!ev.relatedTarget || !zone.contains(ev.relatedTarget)) {
      zone.classList.remove('oo-belge-drop-aktif');
    }
  });

  document.addEventListener('drop', function (ev) {
    var zone = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-belge-drop]')
      : null;
    if (!zone) {
      return;
    }
    ev.preventDefault();
    zone.classList.remove('oo-belge-drop-aktif');

    var files = ev.dataTransfer ? ev.dataTransfer.files : null;
    var input = ooBelgeDropGirdisi(zone);
    if (!files || !files.length || !input) {
      return;
    }

    try {
      var dt = new DataTransfer();
      for (var i = 0; i < files.length; i++) {
        dt.items.add(files[i]);
      }
      input.value = '';
      input.files = dt.files;
      input.dispatchEvent(new Event('change', { bubbles: true }));
    } catch (err) {
      if (window.showToast) {
        window.showToast('Belge bırakma başarısız oldu; Belge Seç düğmesini kullanın.', 'error');
      }
    }
  });

  // Yüzeye tıklama/klavye: dosya seçiciyi açar ("Belge Seç" etiketi zaten
  // girdiyi tetikler; çift açılmayı önlemek için o bölge dışlanır).
  document.addEventListener('click', function (ev) {
    var zone = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-belge-drop]')
      : null;
    if (!zone || ev.target.closest('.oo-belge-drop-secim')) {
      return;
    }
    var input = ooBelgeDropGirdisi(zone);
    if (input) {
      input.click();
    }
  });

  document.addEventListener('keydown', function (ev) {
    if (ev.key !== 'Enter' && ev.key !== ' ') {
      return;
    }
    var zone = ev.target && ev.target.closest
      ? ev.target.closest('[data-oo-belge-drop]')
      : null;
    if (!zone || ev.target !== zone) {
      return;
    }
    ev.preventDefault();
    var input = ooBelgeDropGirdisi(zone);
    if (input) {
      input.click();
    }
  });

  function ooAktifSayfa() {
    var kap = document.querySelector('.ortak-calismalar-container[data-oo-sayfa]');
    if (kap) {
      return kap.getAttribute('data-oo-sayfa') || '';
    }
    // Ortak sayfada değilsek aktif shinydashboard sekmesini bildir (varsa).
    var aktifTab = document.querySelector('.sidebar-menu li.active a[data-value]');
    if (aktifTab) {
      return aktifTab.getAttribute('data-value') || '';
    }
    return '';
  }

  function ooKalpAtisiGonder() {
    // UYGULAMA GENELİ: ortak sayfada olunmasa da kalp atışı gönderilir;
    // böylece tüm oturum açmış kullanıcılar davet panelinde çevrim içi görünür.
    ooSetInput('ortak_calismalar_module-canli_kalp_atisi', {
      sayfa: ooAktifSayfa(),
      nonce: Date.now()
    });
  }

  function ooKalpAtisiBaslat() {
    if (heartbeatTimer !== null) {
      return;
    }
    ooKalpAtisiGonder();
    heartbeatTimer = window.setInterval(ooKalpAtisiGonder, OO_HEARTBEAT_MS);
  }

  // Sonucu bilinmeyen iletinin geç onayı hâlâ kullanılabilir.
  function ooOnayBelirsiz(girdi, bekleyen) {
    if (!bekleyen || girdi._ooBekleyen !== bekleyen || bekleyen.belirsiz || bekleyen.onaylandi) return;
    window.clearTimeout(bekleyen.sure);
    bekleyen.belirsiz = true;
    if (girdi.isConnected && girdi.closest('.oo-oda-yerlesim')?.dataset.ooOda === bekleyen.oda) {
      window.showToast?.('İletinin ulaşıp ulaşmadığı doğrulanamadı. Taslağınız korundu. Göndermeden önce odayı kontrol edin.', 'warning');
    }
  }

  function ooKalpAtisiDurdur() {
    var girdi = document.querySelector('.oo-composer-girdi');
    if (girdi) ooOnayBelirsiz(girdi, girdi._ooBekleyen);
    if (heartbeatTimer !== null) {
      window.clearInterval(heartbeatTimer);
      heartbeatTimer = null;
    }
  }

  // --- Mesaj akışı otomatik kaydırma -----------------------------------------
  // Oda içerik değişiminde yeniden render edilir; kullanıcı akışın DİBİNE
  // yakınsa yeni mesajlarda otomatik en alta kaydırılır. Kullanıcı geçmişi
  // okumak için yukarı kaydırdıysa TAM konumu korunur (yeniden render içerik
  // yüksekliğini değiştirse bile sıçrama olmaz). Programatik kaydırma her
  // zaman ANLIK yapılır: CSS smooth animasyonu ile yarışıp "takılan" kaydırma
  // hissi yaratmaz (scroll-behavior CSS'ten kaldırıldı).
  document.addEventListener('scroll', function (ev) {
    var el = ev.target;
    if (!el || !el.id || el.id.indexOf('mesaj_akisi') === -1) {
      return;
    }
    el._ooYakinDip = (el.scrollHeight - el.scrollTop - el.clientHeight) < 160;
    el._ooSonKonum = el.scrollTop;
  }, true);

  function ooAkisiKonumla() {
    var akisi = document.querySelector('[id$="-mesaj_akisi"]');
    if (!akisi) {
      return;
    }
    if (akisi._ooYakinDip !== false) {
      // İlk render veya kullanıcı zaten dipte: anlık olarak en alta in.
      akisi.scrollTop = akisi.scrollHeight;
      akisi._ooSonKonum = akisi.scrollTop;
    } else if (typeof akisi._ooSonKonum === 'number') {
      // Kullanıcı geçmişte: içerik yenilense de okuma konumu korunur.
      akisi.scrollTop = akisi._ooSonKonum;
    }
  }

  // shiny:value DOM güncellenmeden ÖNCE tetiklenir; yeniden render, kod bloğu
  // zenginleştirmesi ve üretim paneli yüksekliği değiştirdiğinde konum kuralı
  // boyut gözlemcisiyle yeniden uygulanır (dipteyse dipte kalır, geçmişi
  // okuyan katılımcının konumu korunur).
  var ooAkisiGozlemcisi = null;
  function ooAkisiGozle() {
    var akisi = document.querySelector('[id$="-mesaj_akisi"]');
    if (!akisi || akisi._ooGozleniyor || typeof window.ResizeObserver !== 'function' ||
        !akisi.firstElementChild) {
      return;
    }
    if (ooAkisiGozlemcisi) {
      ooAkisiGozlemcisi.disconnect();
    }
    akisi._ooGozleniyor = true;
    ooAkisiGozlemcisi = new window.ResizeObserver(function () { ooAkisiKonumla(); });
    ooAkisiGozlemcisi.observe(akisi);
    ooAkisiGozlemcisi.observe(akisi.firstElementChild);
  }

  // Yerel kullanıcı kendi eylemini gönderirken ("Odaya Yaz" / "Yapay Zekâya
  // Sor") akış dibe sabitlenir: kendi mesajını görmek beklenen davranıştır.
  // Bu bayrak YALNIZCA tıklayan tarayıcıda değişir; geçmişi okuyan diğer
  // katılımcılar kendi konumlarında kalır (katılımcı-güvenli kaydırma).
  document.addEventListener('click', function (ev) {
    var buton = ev.target && ev.target.closest
      ? ev.target.closest('.oo-btn-yz-sor, .oo-btn-odaya-yaz')
      : null;
    if (!buton || buton.disabled || ev.defaultPrevented || !buton.getClientRects().length ||
        typeof Shiny === 'undefined' || document.body.classList.contains('modal-open')) return;
    var oda = buton.closest('.oo-oda-yerlesim');
    var girdi = oda.querySelector('.oo-composer-girdi');
    if (!oda.dataset.ooOda || window.getComputedStyle(buton).visibility !== 'visible') return;
    var onceki = girdi._ooBekleyen;
    if (onceki?.oda !== oda.dataset.ooOda) onceki = null;
    if (!girdi.value.trim() || (onceki && !onceki.belirsiz)) {
      window.showToast?.(girdi.value.trim() ? 'Önceki iletinin onayı bekleniyor.' : 'Önce bir ileti yazın.', 'warning');
      return;
    }
    var app = Shiny.shinyapp;
    if ((app && (!app.isConnected() || (app.$socket && app.$socket.readyState !== 1))) ||
        !(Shiny.setInputValue || Shiny.onInputChange)) {
      window.showToast?.('Bağlantı yok. İletiniz gönderilmedi.', 'warning');
      return;
    }
    var metin = girdi.value.trim();
    var tekrar = onceki;
    while (tekrar && !metin.startsWith(tekrar.metin.trim())) tekrar = tekrar.onceki;
    if (tekrar &&
        !window.confirm(tekrar.teslim ? 'Önceki iletiniz ulaştı. Aynı metni tekrar göndermek istiyor musunuz?' :
          'Önceki iletiniz ulaşmış olabilir. Aynı metni tekrar göndermek istiyor musunuz?')) return;
    // Metin alanının gecikmeli Shiny değeri yerine seçili eylemle tek paket gider.
    var nonce = Math.max(Date.now(), (girdi._ooSonGonderim || 0) + 1);
    girdi._ooSonGonderim = nonce;
    var istek = { oda: oda.dataset.ooOda, metin: girdi.value, nonce: nonce };
    girdi._ooBekleyen = istek;
    // Önceki teslim kanıtına taslak düzenleme veya zamanlayıcı sahipliği taşıma.
    if (onceki) {
      istek.onceki = {
        oda: onceki.oda, metin: onceki.metin, nonce: onceki.nonce,
        teslim: onceki.teslim, belirsiz: true, duzenlendi: true, onceki: onceki.onceki
      };
    }
    try {
      ooSetInput(buton.id, { oda: istek.oda, metin: istek.metin, nonce: nonce });
      istek.sure = window.setTimeout(function () { ooOnayBelirsiz(girdi, istek); }, 30000);
    } catch (hata) {
      ooOnayBelirsiz(girdi, istek);
      return;
    }
    var akisi = oda.querySelector('[id$="-mesaj_akisi"]');
    if (akisi) {
      akisi._ooYakinDip = true;
      akisi.scrollTop = akisi.scrollHeight;
      akisi._ooSonKonum = akisi.scrollTop;
    }
  });

  // Yapay zekâ yanıtlarındaki kod blokları (.code-container) tekil oturumla
  // aynı CodeMirror zenginleştirmesini alır. Ana söyleşinin chat-kökü
  // gözlemcisi ortak oda köküne bağlanmaz; init burada, oda render'ından
  // sonra çağrılır (yalnızca .cm-initialized olmayanlar başlatılır).
  function ooKodBloklariniBaslat() {
    var akisi = document.querySelector('[id$="-mesaj_akisi"]');
    if (!akisi || !akisi.id) {
      return;
    }
    if (typeof window.initializeCodeMirrorInElement === 'function' &&
        akisi.querySelector('.codemirror-textarea:not(.cm-initialized)')) {
      try {
        window.initializeCodeMirrorInElement(akisi.id);
      } catch (e) { /* CodeMirror yoksa sessiz geç */ }
    }
  }

  // Süren üretim için geçen süre sayacı: sunucu render anındaki saniyeyi
  // (data-oo-gecen) verir; istemci oradan İLERİYE sayar. İstemci/sunucu saat
  // farkına bağımlılık yoktur; öğe yeniden render edilince taban tazelenir.
  var ooSureTimer = null;

  function ooSureSayaciniIsle() {
    var alanlar = document.querySelectorAll('.oo-uretim-sure[data-oo-gecen]');
    if (!alanlar.length) {
      if (ooSureTimer !== null) {
        window.clearInterval(ooSureTimer);
        ooSureTimer = null;
      }
      return;
    }
    for (var i = 0; i < alanlar.length; i++) {
      var el = alanlar[i];
      if (!el._ooTaban) {
        el._ooTaban = Date.now();
        el._ooBaslangicSn = parseInt(el.getAttribute('data-oo-gecen'), 10) || 0;
      }
      var gecen = el._ooBaslangicSn + Math.floor((Date.now() - el._ooTaban) / 1000);
      var dk = Math.floor(gecen / 60);
      el.textContent = dk > 0 ? (dk + ' dk ' + (gecen % 60) + ' sn') : (gecen + ' sn');
    }
    if (ooSureTimer === null) {
      ooSureTimer = window.setInterval(ooSureSayaciniIsle, 1000);
    }
  }

  // Shiny çıktı olayları jQuery üzerinden yayılır: yerel addEventListener
  // dinleyicisi shiny:value olayını HİÇ almaz. Tek dinleyici jQuery kanalındadır.
  function ooCiktiDegeriniIsle(ev) {
    var ad = ev && ev.name ? String(ev.name) : '';

    if (ad.indexOf('oda_cekmece_dugmesi_alani') !== -1) {
      var hedefKap = ev && ev.target ? ev.target : null;
      var odakliydi = !!(hedefKap && hedefKap.contains(document.activeElement));
      var odaKoku = hedefKap && hedefKap.closest ? hedefKap.closest('.oo-oda-yerlesim') : null;
      window.setTimeout(function () {
        if (!odaKoku) return;
        ooCekmeceAriaEsitle(odaKoku, odaKoku.dataset.ooBolum || null);
        if (odakliydi && (document.activeElement === document.body || !document.activeElement ||
            !document.activeElement.getClientRects || !document.activeElement.getClientRects().length)) {
          odaKoku.querySelector('.oo-btn-cekmece')?.focus({ preventScroll: true });
        }
      }, 0);
      return;
    }

    // Üretim durumu paneli (kısmi yanıt/süre) büyürken kullanıcı dipteyse
    // akış dibe sabit kalır; geçmiş okuyan katılımcı çekilmez.
    if (ad.indexOf('uretim_durumu_alani') !== -1) {
      window.setTimeout(function () {
        ooSureSayaciniIsle();
        ooAkisiKonumla();
      }, 30);
      return;
    }

    if (ad.indexOf('mesajlar_alani') === -1 && ad.indexOf('oda_alani') === -1) {
      return;
    }
    window.setTimeout(function () {
      ooAkisiKonumla();
      ooAkisiGozle();
      ooKokSinifiniGuncelle();
      ooKodBloklariniBaslat();
    }, 30);
  }

  if (window.jQuery) {
    window.jQuery(document)
      .on('shiny:updateinput.ortakOturum', '.oo-composer-girdi', ooGonderimOnayi)
      .on('shiny:value.ortakOturum', ooCiktiDegeriniIsle)
      .on('shiny:connected.ortakOturum', ooKalpAtisiBaslat)
      .on('shiny:disconnected.ortakOturum', ooKalpAtisiDurdur);
  }

  // Ertelenmiş yüklemede shiny:connected kaçmış olabilir.
  window.setTimeout(function () {
    if (typeof Shiny !== 'undefined') {
      ooKalpAtisiBaslat();
    }
  }, 0);
})();