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

  function kur(kok) {
    var select = kok.querySelector('select');
    var dugme = kok.querySelector('.mb-model-secim-dugme');
    var liste = kok.querySelector('.mb-model-secim-liste');
    if (!select || !dugme || !liste) return;
    var ogeler = Array.prototype.slice.call(liste.querySelectorAll('[role="option"]'));

    // Klavye ve ekran okuyucu tek denetim görür.
    select.tabIndex = -1;
    select.setAttribute('aria-hidden', 'true');

    function acikMi() {
      return !liste.hidden;
    }

    function esitle() {
      var secili = null;
      ogeler.forEach(function (oge) {
        var eslesti = oge.dataset.deger === select.value;
        oge.setAttribute('aria-selected', eslesti ? 'true' : 'false');
        if (eslesti) secili = oge;
      });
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
      var secili = esitle();
      if (dugme.disabled) return;
      liste.hidden = false;
      dugme.setAttribute('aria-expanded', 'true');
      (secili || ogeler[0] || dugme).focus();
    }

    /** @param {boolean} odagiGeriVer Kapanınca odağı düğmeye taşı. */
    function kapat(odagiGeriVer) {
      if (!acikMi()) return;
      liste.hidden = true;
      dugme.setAttribute('aria-expanded', 'false');
      if (odagiGeriVer) dugme.focus();
    }

    /** @param {HTMLElement} oge Kullanıcının seçtiği model satırı. */
    function sec(oge) {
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

    ogeler.forEach(function (oge, sira) {
      oge.addEventListener('click', function () { sec(oge); });
      oge.addEventListener('keydown', function (olay) {
        if (olay.key === 'Tab') {
          kapat(olay.shiftKey);
          if (olay.shiftKey) olay.preventDefault();
          return;
        }
        var hedef = null;
        if (olay.key === 'ArrowDown') hedef = ogeler[Math.min(sira + 1, ogeler.length - 1)];
        else if (olay.key === 'ArrowUp') hedef = ogeler[Math.max(sira - 1, 0)];
        else if (olay.key === 'Home') hedef = ogeler[0];
        else if (olay.key === 'End') hedef = ogeler[ogeler.length - 1];
        else if (olay.key === 'Enter' || olay.key === ' ') {
          olay.preventDefault();
          sec(oge);
          return;
        } else if (olay.key === 'Escape') {
          olay.preventDefault();
          olay.stopPropagation();
          kapat(true);
          return;
        }
        if (!hedef) return;
        olay.preventDefault();
        hedef.focus();
      });
    });

    // Dışarı tıklanınca ya da odak başka yere geçince liste kapanır.
    document.addEventListener('pointerdown', function (olay) {
      if (!kok.contains(olay.target)) kapat(false);
    });
    kok.addEventListener('focusout', function (olay) {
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
    document.querySelectorAll('.mb-model-secim').forEach(/** @param {HTMLElement} kok */ function (kok) {
      if (kok.dataset.hazir) return;
      kok.dataset.hazir = 'true';
      kur(kok);
    });
  }

  if (window.jQuery) window.jQuery(document).on('shiny:connected', baslat);
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', baslat);
  } else {
    baslat();
  }
})();
