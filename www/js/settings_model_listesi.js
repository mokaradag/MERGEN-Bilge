// www/js/settings_model_listesi.js
// Dosya Yolu: www/js/settings_model_listesi.js
// Açıklama: Ayarlar > Varsayılan model satırındaki simgeli liste. Değerin
//           sahibi yerel <select> öğesidir; bu dosya yalnızca onun görünümünü
//           (düğme + liste) çizilmiş işaretlemeyle eşitler. Seçim select'e
//           yazılır ve "change" olayıyla Shiny'ye ulaşır.

(function () {
  'use strict';

  // Araç kendi modelini kullanırken seçili değer listede bulunmayabilir.
  var LISTE_DISI_MODEL = 'Araca özel model';

  /** @param {HTMLElement} kok Model seçicinin kapsayıcısı. */
  function kur(kok) {
    var select = kok.querySelector('select');
    var dugme = kok.querySelector('.mb-model-secim-dugme');
    var liste = kok.querySelector('.mb-model-secim-liste');
    if (!select || !dugme || !liste) return;
    var ogeler = Array.prototype.slice.call(liste.querySelectorAll('[role="option"]'));

    // Klavye ve ekran okuyucu tek denetim görür.
    select.tabIndex = -1;
    select.setAttribute('aria-hidden', 'true');

    var arama = '';
    var sonTus = 0;

    /** @param {KeyboardEvent} olay */
    function aramaTusu(olay) {
      return olay.key.length === 1 && olay.key !== ' ' && !olay.ctrlKey && !olay.metaKey && !olay.altKey;
    }

    /** @param {KeyboardEvent} olay
     * @param {number} sira
     * @returns {HTMLElement|false} */
    function harfleBul(olay, sira) {
      if (!aramaTusu(olay)) return false;
      var tus = olay.key.normalize('NFC').toLocaleLowerCase('tr-TR');
      var simdi = Date.now();
      arama = simdi - sonTus > 700 ? tus : (arama + tus).slice(0, 256);
      sonTus = simdi;
      var ilk = arama.charAt(0);
      var tekrar = 1;
      while (arama.charAt(tekrar) === ilk) tekrar += 1;
      // Yinelenen tek harf seçenekler arasında gezinir. Farklı harf gelince önce
      // yazılan tam önek aranır, çift harfle başlayan adlar böyle bulunur.
      if (tekrar === arama.length) return onekiBul(ilk, sira + 1);
      return onekiBul(arama, sira) || onekiBul(arama.slice(tekrar - 1), sira);
    }

    /** @param {string} onek
     * @param {number} bas
     * @returns {HTMLElement|false} */
    function onekiBul(onek, bas) {
      for (var i = 0; i < ogeler.length; i++) {
        var aday = ogeler[(Math.max(0, bas) + i) % ogeler.length];
        if (!aday.disabled && aday.querySelector('.model-name').textContent.trim().normalize('NFC').toLocaleLowerCase('tr-TR').startsWith(onek)) {
          return aday;
        }
      }
      return false;
    }

    function acikMi() {
      return !liste.hidden;
    }

    /** @param {boolean} odagiGeriVer Kapanınca odağı düğmeye taşı. */
    function kapat(odagiGeriVer) {
      if (!acikMi()) return;
      arama = '';
      sonTus = 0;
      liste.hidden = true;
      dugme.setAttribute('aria-expanded', 'false');
      if (odagiGeriVer) dugme.focus();
    }

    function esitle() {
      var secili = false;
      for (const oge of ogeler) {
        var eslesti = oge.dataset.deger === select.value;
        oge.setAttribute('aria-selected', eslesti ? 'true' : 'false');
        if (eslesti) secili = oge;
      }
      var simge = secili && secili.querySelector('.model-item-icon i');
      dugme.querySelector('.mb-model-secim-simge').replaceChildren(
        simge ? simge.cloneNode(true) : ''
      );
      dugme.querySelector('.mb-model-secim-ad').textContent = secili
        ? secili.querySelector('.model-name').textContent
        : LISTE_DISI_MODEL;
      dugme.disabled = select.disabled;
      if (select.disabled) kapat(false);
      return secili;
    }

    function ac() {
      arama = '';
      sonTus = 0;
      var secili = esitle();
      if (dugme.disabled) return;
      liste.hidden = false;
      dugme.setAttribute('aria-expanded', 'true');
      (secili || ogeler[0] || dugme).focus();
    }

    /** @param {HTMLElement} oge Kullanıcının seçtiği model satırı. */
    function sec(oge) {
      if (select.disabled || oge.disabled) return;
      if (oge.dataset.deger !== select.value) {
        select.value = oge.dataset.deger;
        select.dispatchEvent(new Event('change', { bubbles: true }));
      }
      kapat(true);
    }

    dugme.addEventListener('click', function () {
      if (acikMi()) kapat(true);
      else ac();
    });
    dugme.addEventListener('keydown', /** @param {KeyboardEvent} olay */ function (olay) {
      if (olay.isComposing) return;
      var eslesen = harfleBul(olay, ogeler.findIndex(/** @param {HTMLElement} oge */ function (oge) { return oge.dataset.deger === select.value; }));
      if (eslesen) {
        olay.preventDefault();
        sec(eslesen);
        return;
      }
      if (olay.repeat && (olay.key === 'Enter' || olay.key === ' ')) {
        olay.preventDefault();
        return;
      }
      if (olay.key === 'Escape' && acikMi()) {
        olay.preventDefault();
        olay.stopPropagation();
        kapat(true);
        return;
      }
      if (olay.key !== 'ArrowDown' && olay.key !== 'ArrowUp') return;
      olay.preventDefault();
      ac();
    });

    /** @param {KeyboardEvent} olay
     * @param {number} sira
     * @returns {HTMLElement|false} */
    function gezintiHedefi(olay, sira) {
      var son = ogeler.length - 1;
      switch (olay.key) {
        case 'Home': return ogeler[0];
        case 'End': return ogeler[son];
        case 'ArrowDown': return ogeler[Math.min(sira + 1, son)];
        case 'ArrowUp': return ogeler[Math.max(sira - 1, 0)];
        case 'PageDown':
        case 'PageUp': {
          var adim = Math.max(1, Math.floor(liste.clientHeight / ogeler[sira].offsetHeight) || 1);
          var yeni = sira + (olay.key === 'PageDown' ? adim : -adim);
          return ogeler[Math.max(0, Math.min(yeni, son))];
        }
        default: return harfleBul(olay, sira);
      }
    }

    ogeler.forEach(/** @param {HTMLElement} oge @param {number} sira */ function (oge, sira) {
      oge.addEventListener('click', function () { sec(oge); });
      oge.addEventListener('keydown', /** @param {KeyboardEvent} olay */ function (olay) {
        if (olay.isComposing) return;
        if (olay.key === 'Tab') {
          kapat(olay.shiftKey);
          if (olay.shiftKey) olay.preventDefault();
          return;
        }
        if (olay.key === 'Enter' || olay.key === ' ') {
          olay.preventDefault();
          if (!olay.repeat) sec(oge);
          return;
        } else if (olay.key === 'Escape') {
          olay.preventDefault();
          olay.stopPropagation();
          kapat(true);
          return;
        }
        var hedef = gezintiHedefi(olay, sira);
        if (!hedef) return;
        olay.preventDefault();
        hedef.focus();
      });
    });

    // Dışarı tıklanınca ya da odak başka yere geçince liste kapanır.
    document.addEventListener('pointerdown', /** @param {PointerEvent} olay */ function (olay) {
      if (olay.target === liste) olay.preventDefault();
      else if (!kok.contains(olay.target)) kapat(false);
    });
    kok.addEventListener('focusout', /** @param {FocusEvent} olay */ function (olay) {
      if (!kok.contains(olay.relatedTarget)) arama = '';
      if (olay.relatedTarget && !kok.contains(olay.relatedTarget)) kapat(false);
    });

    select.addEventListener('change', esitle);
    if (window.jQuery) {
      // Shiny güncellemesi jQuery olayıyla gelir; değer olaydan sonra yazılır.
      window.jQuery(select).on('change shiny:updateinput', function () {
        window.setTimeout(esitle, 0);
      });
    }
    // Araç kilidi select'in "disabled" özniteliğini değiştirir.
    new MutationObserver(esitle).observe(select, {
      attributes: true,
      attributeFilter: ['disabled']
    });
    esitle();
  }

  function baslat() {
    for (const kok of document.querySelectorAll('.mb-model-secim')) {
      if (kok.dataset.hazir) continue;
      kok.dataset.hazir = 'true';
      kur(kok);
    }
  }

  if (window.jQuery) window.jQuery(document).on('shiny:connected', baslat);
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', baslat);
  } else {
    baslat();
  }
})();
