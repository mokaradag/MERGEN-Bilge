// www/js/ui_init.js
// Bu dosya arayüz başlatma işlemlerini ve tema ayarlarını içerir.

$(document).ready(function() {
  // Toast bildirim kapsayıcısının varlığını kontrol et
  if (!document.getElementById('toast-container')) {
    const tc = document.createElement('div');
    tc.id = 'toast-container';
    tc.className = 'toast-container';
    document.body.appendChild(tc);
  }

  // Material-darker temasının varlığını kontrol et, yoksa ekle
  (function ensureCMTheme(){
    const hasThemeCss = Array.from(document.styleSheets).some(ss => {
      try { return Array.from(ss.cssRules || []).some(r => (r.selectorText||'').includes('.cm-s-material-darker.CodeMirror')); }
      catch(e){ return false; }
    });
    if (!hasThemeCss) {
      const style = document.createElement('style');
      style.textContent = `
        .cm-s-material-darker.CodeMirror{background:#263238!important;color:#eceff1!important}
        .cm-s-material-darker .CodeMirror-gutters{background:#263238!important;border-right:none!important}
        .cm-s-material-darker .CodeMirror-linenumber{color:#90a4ae!important}
      `;
      document.head.appendChild(style);
      console.warn('[MERGEN] CodeMirror theme CSS not found; injected safe fallback.');
    }
  })();

  // Karartma önleyici (Anti-dimming)
  (function antiDim() {
    if (document.getElementById('anti-dim-style')) return;
    const style = document.createElement('style');
    style.id = 'anti-dim-style';
    style.textContent = `
      body.shiny-busy::before,
      body.shiny-busy::after {
        display: none !important;
        content: '' !important;
        opacity: 0 !important;
        pointer-events: none !important;
      }
    `;
    document.head.appendChild(style);
  })();

  // Uygulama başlığı; sekme simgesi ui.R'deki statik marka işaretidir.
  document.title = 'MERGEN Bilge';

  // "Sade pencere": başlıklı ve Esc/perde ile zaten kapanabilen Shiny
  // pencerelerine küçük yuvarlak kapat düğmesi eklenir. Sunucu kararı
  // bekleyen pencereler (data-keyboard="false") olduğu gibi kalır.
  $(document).on('show.bs.modal', '#shiny-modal', function() {
    if (this.getAttribute('data-keyboard') === 'false') return;
    const baslik = this.querySelector('.modal-header');
    if (!baslik || baslik.querySelector('.close')) return;
    const kapat = document.createElement('button');
    kapat.type = 'button';
    kapat.className = 'close';
    kapat.setAttribute('data-dismiss', 'modal');
    kapat.setAttribute('aria-label', 'Kapat');
    kapat.textContent = '\u00d7';
    baslik.appendChild(kapat);
  });
});