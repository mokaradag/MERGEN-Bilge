// www/js/shortcuts_manager.js
// Klavye kısayolları penceresi (Ctrl + /). İçerik sabittir; kullanıcı verisi
// taşımaz. Görünüm modals_custom.css içindeki sınıflardan gelir.

$(document).ready(function() {
  // Listelenen kısayollar input_handlers.js içindeki gerçek tuşlarla aynıdır.
  const KISAYOLLAR = [
    ['Enter', 'Mesaj gönder'],
    ['Shift + Enter', 'Yeni satır'],
    ['Ctrl + Alt + N', 'Yeni söyleşi'],
    ['Ctrl + Alt + U', 'Dosya yükle'],
    ['Page Up / Down', 'Söyleşide sayfa kaydır'],
    ['Esc', 'Yazıyı temizle, pencereyi kapat'],
    ['Ctrl + /', 'Bu listeyi göster']
  ];

  $(document).on('keydown', function(e) {
    if (e.ctrlKey && e.key === '/') {
      e.preventDefault();
      showKeyboardShortcuts();
    }
  });

  function showKeyboardShortcuts() {
    if ($('.modal:visible, [aria-modal="true"]:visible').length) return;
    $('.mb-topbar-tool.open .dropdown-toggle').each(function() { this.click(); this.focus(); });
    const odak = document.activeElement;
    const panel = odak?.closest('.cc-popover-open');
    const menu = odak?.closest('.oo-oda-menu-liste')?.closest('.oo-oda-menu');
    const onceki = panel ? document.querySelector('[data-cc-popover="' + CSS.escape(panel.id) + '"]') :
      menu?.querySelector('[data-oo-menu-ac]') || odak?.closest('.ccs-row-more')?.querySelector('summary') || odak;

    const satirlar = KISAYOLLAR.map(function(k) {
      return $('<tr>')
        .append($('<td>').append($('<kbd>').text(k[0])))
        .append($('<td>').text(k[1]));
    });

    // Sade pencere: başlık + tek satır açıklama, küçük yuvarlak kapat düğmesi.
    const kapat = $('<button type="button" class="shortcuts-close" aria-label="Kapat" title="Kapat (Esc)">')
      .append($('<i class="fas fa-xmark" aria-hidden="true">'));
    const pencere = $('<div id="shortcuts_modal" tabindex="-1" class="shortcuts-modal mb-belirtec-yuzey" role="dialog" aria-modal="true" aria-labelledby="shortcuts_modal_title">')
      .append($('<h3 id="shortcuts_modal_title" class="shortcuts-title">').text('Klavye kısayolları'))
      .append($('<p class="shortcuts-alt">').text('Ana Söyleşi’de kullanabileceğiniz tuşlar.'))
      .append(kapat)
      .append($('<table class="shortcuts-table">').append($('<tbody>').append(satirlar)));
    const perde = $('<div class="shortcuts-backdrop">');

    function kapatPencere() {
      pencere.remove();
      perde.remove();
      if (onceki && typeof onceki.focus === 'function') onceki.focus();
    }

    kapat.on('click', kapatPencere);
    perde.on('click', kapatPencere);
    pencere.on('keydown', function(e) {
      if (e.originalEvent?.isComposing) return;
      if (!['Escape', 'Tab', 'Enter'].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      if (e.key === 'Tab') kapat.trigger('focus');
      else if (!e.originalEvent?.repeat) kapatPencere();
    });

    $('body').append(perde).append(pencere);
    kapat.trigger('focus');
  }
});
