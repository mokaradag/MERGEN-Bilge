// Yerel sınama oturumunda Ana Söyleşi açıkken iki temada da çalıştırılır.
// İletileri tarayıcıdaki gerçek Shiny işleyicilerine verir, sunucuya istem göndermez.
(async function soylesiKatmanlariniDogrula() {
  const dogrula = (kosul, hata) => {
    if (!kosul) throw new Error(hata);
  };
  const ekle = (ust, sinif, etiket = 'div') => {
    const oge = document.createElement(etiket);
    oge.className = sinif;
    ust.append(oge);
    return oge;
  };
  const ilet = custom => Shiny.shinyapp.dispatchMessage(JSON.stringify({ custom }));
  const kok = ekle(document.body, 'denetim');
  kok.id = 'soylesi-katman-denetimi';
  try {
    const mesaj = ekle(kok, 'cc-message');
    mesaj.id = 'cc-streaming-msg';
    const bolum = ekle(mesaj, 'cc-tool-section');
    ekle(bolum, 'cc-tool-toggle-all');
    ekle(bolum, 'cc-tool-result-pending');
    const blok = ekle(bolum, 'cc-tool-block');
    ekle(blok, 'cc-tool-header').setAttribute('role', 'button');
    ekle(blok, 'cc-tool-result-pending');
    await ilet({ 'cc-stream-end': { target: kok.id } });
    dogrula(!bolum.querySelector('[role], .cc-tool-result-pending, .cc-tool-toggle-all'),
      'Eksik araç sonucunda işlevsiz düğme kaldı');

    const konusuyor = () => document.querySelector('.tts-visualizer-container.talking-mode');
    await ilet({ updateTTSVisualizer: { state: 'talking', duration: 3 } });
    await ilet({ updateTTSVisualizer: { state: null } });
    dogrula(konusuyor(), 'Kimlik güncellemesi konuşmayı kesti');
    window.ttsVisualizerState.stop();
    dogrula(!konusuyor(), 'Durdurma sonrası konuşma göstergesi kaldı');

    const tablo = ekle(kok, 'dataTable admin-datatable admin-bos-tablo', 'table');
    const hucre = tablo.createTBody().insertRow().insertCell();
    dogrula(getComputedStyle(hucre).backgroundColor === 'rgba(0, 0, 0, 0)',
      'Boş tabloya sıra numarası zemini uygulandı');
    const yuzey = ekle(kok, 'sso-auth-overlay mb-lacivert-yuzey');
    const govde = ekle(yuzey, 'sso-auth-container');
    for (const sinif of ['sso-loading-state', 'sso-error-state']) {
      const metin = ekle(ekle(govde, sinif), '', 'p');
      dogrula(getComputedStyle(metin).color === 'rgb(139, 149, 165)', 'Koyu giriş yüzeyi rengini kaybetti');
    }
    yuzey.remove();

    const oda = ekle(kok, 'oo-oda-yerlesim');
    const kutu = ekle(oda, 'oo-composer');
    const girdi = ekle(kutu, 'oo-composer-girdi', 'textarea');
    const sec = ekle(kutu, '', 'input');
    sec.type = 'radio';
    sec.dataset.ooModSec = 'yz';
    kutu.dataset.ooMod = 'oda';
    const yaz = ekle(kutu, 'oo-btn-odaya-yaz', 'button');
    const sor = ekle(kutu, 'oo-btn-yz-sor', 'button');
    dogrula(!sor.getClientRects().length, 'Oda kipinde soru düğmesi görünüyor');
    oda.dataset.ooOda = '23';
    const senaryo = ekle(oda, 'oo-by-senaryo-btn', 'button');
    senaryo.dataset.ooSablon = 'Güncel şablon';
    senaryo.click();
    dogrula(!sor.getClientRects().length, 'Yanıt beklenirken hedef değişti');
    const olay = $.Event('shiny:updateinput', {message: {value: senaryo.dataset.ooSablon}});
    $(girdi).trigger(olay);
    if (!olay.isDefaultPrevented()) girdi.value = olay.message.value;
    await Promise.resolve();
    dogrula(!yaz.getClientRects().length && sor.getClientRects().length, 'Senaryo soru kipine geçmedi');
    dogrula(document.activeElement === girdi && getComputedStyle(girdi).outlineStyle === 'none' &&
      kutu.matches(':focus-within'), 'Odak yalnızca yazma alanının çerçevesinde görünmeli');
    return true;
  } finally {
    kok.remove();
  }
})();
