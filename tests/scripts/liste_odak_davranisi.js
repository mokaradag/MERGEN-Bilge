// Uygulama açıldıktan sonra izole tarayıcı oturumunda çalıştırılır.
(async function () {
  const denetle = (kosul, mesaj) => { if (!kosul) throw new Error(mesaj); };
  const gonder = (ad, veri) => Shiny.shinyapp.dispatchMessage(JSON.stringify({ custom: { [ad]: veri } }));
  const alan = document.createElement('div');
  alan.id = 'ornek-akis';
  document.body.append(alan);
  function panoIceriginiDogrula() {
    alan.innerHTML = '<ol start="4"><li><p>İlk</p><ol><li>İç</li></ol></li>' +
      '<li value="8">Sekiz</li><li>Dokuz</li></ol><pre>  x = -1</pre>';
    const metin = window.extractMessageTextFromNode(alan);
    denetle(/4\. İlk\s+1\. İç\s+8\. Sekiz\s+9\. Dokuz\n  x = -1/.test(metin), metin);
    denetle(alan.querySelector('li').textContent === 'İlkİç', 'Kopyalama kaynağı değiştirdi.');
    // Görsel adreslerinin indirme başlatmaması için etkin olmayan belge kullan.
    const ornek = document.implementation.createHTMLDocument('').body;
    ornek.innerHTML = '<ol start="0"><li>Sıfır</li><li value="5">Beş</li></ol>' +
      '<blockquote><p>Önceki metin</p></blockquote><p>Yanıt</p>' +
      '<img src="session/deneme/dataobj/ozel" alt="Özel">' +
      '<img src="https://example.org/a(b).png" alt="Rapor ] Q4">';
    const pano = window.extractMessageTextFromNode(ornek);
    denetle(pano.startsWith('0. Sıfır\n5. Beş') && pano.includes('> Önceki metin\nYanıt'), pano);
    denetle(!pano.includes('dataobj') && pano.includes('Özel') && pano.includes('![Rapor \\] Q4](https://example.org/a%28b%29.png)'), pano);
    ornek.innerHTML = '<ol><li>\n<p>İlk</p></li><li>\n<p>İkinci</p></li></ol><ul><li>[x] Hazır</li></ul>' +
      '<blockquote><pre>oku()</pre><p>Açıklama</p></blockquote><a href="docs/kurulum.md">Belge</a>' +
      '<a href="?sayfa=2">Devam</a><a href="javascript:yanlis">Yasak</a>' +
      '<table><tr><td>12&#9;34</td><td>56</td></tr></table>';
    const sonucMetni = window.extractMessageTextFromNode(ornek);
    for (const beklenen of ['1. İlk', '2. İkinci', '- [x] Hazır', 'oku()\n> Açıklama',
      '(docs/kurulum.md)', '(?sayfa=2)', '"12\t34"\t56']) denetle(sonucMetni.includes(beklenen), sonucMetni);
    denetle(!sonucMetni.includes('javascript:'), 'Güvensiz adres kopyalandı.');
    ornek.innerHTML = '<ol start="9"><li>Üst<ul><li>Alt</li></ul></li><li>Son<ol><li>İç</li></ol></li></ol>';
    const adimlar = window.extractMessageTextFromNode(ornek);
    denetle(adimlar.includes('9. Üst\n   - Alt') && adimlar.includes('10. Son\n    1. İç'), adimlar);
    ornek.innerHTML = '<ul>\n<li>\n<p>Hizmet A</p>\n<p>Silme yetkisi yok.</p>\n' +
      '<ol start="10"><li><p>Rapor</p><p>Yalnız görüntüle.</p></li></ol></li><li>Hizmet B</li></ul>';
    const maddeler = window.extractMessageTextFromNode(ornek);
    denetle(maddeler.includes('- Hizmet A\n\n  Silme yetkisi yok.\n\n  10. Rapor\n\n      Yalnız görüntüle.'),
      maddeler);
    denetle(maddeler.endsWith('\n- Hizmet B'), 'Sonraki madde üst listeden ayrıldı.');
    ornek.innerHTML = '<p>=düz</p><table><tr><td> =1+1</td><td>@ad</td><td>-12,5</td><td>+1e3</td><td>-1+2</td></tr></table>';
    const hucreler = window.extractMessageTextFromNode(ornek);
    denetle(hucreler.includes("=düz\n'=1+1\t'@ad\t-12,5\t+1e3\t'-1+2"), hucreler);
    ornek.innerHTML = '<ol><li>Hazırlık<ul><li>Önce<br>\nSonra</li></ul></li></ol>';
    const satir = window.extractMessageTextFromNode(ornek);
    denetle(satir.includes('   - Önce\n     Sonra'), satir);
    ornek.innerHTML = '<table><tr><td>A&#10;&#10;&#10;B</td><td>7</td></tr>' +
      '<tr><td>A&#10;&#10;B</td><td>8</td></tr></table>';
    const tablo = window.extractMessageTextFromNode(ornek);
    denetle(tablo === '"A\n\n\nB"\t7\n"A\n\nB"\t8', tablo);
    ornek.innerHTML = '<img src="plan.png" alt="Plan"><img src="çizim.png">' +
      '<img src="//yasak.test"><img src="javascript:yasak"><img src="session/x/dataobj/y">';
    const resim = window.extractMessageTextFromNode(ornek);
    denetle(resim === '![Plan](plan.png)çizim.png', resim);
    ornek.innerHTML = '<ol start="10"><li><p>Kayıt</p><blockquote><p>Uyarı</p></blockquote>' +
      '<pre>- satır\n  değer  </pre></li></ol><blockquote><pre>son  </pre></blockquote>' +
      '<table><tr><td>-1.234,50</td><td>-</td><td> <code>  kod  </code> </td><td>+1+2</td></tr></table>' +
      '<img src="çizim%20yeni.png?v=1" alt="Plan"><img src="javascript:yanlis.png" alt="Yasak">';
    const yapi = window.extractMessageTextFromNode(ornek);
    for (const bolum of ['    > Uyarı', '        - satır\n          değer  ', '>     son  \n',
      "-1.234,50\t-\t  kod  \t'+1+2", '![Plan](çizim%20yeni.png?v=1)']) denetle(yapi.includes(bolum), yapi);
    denetle(!yapi.includes('javascript:'), yapi);
    const kod = '```python\nprint("\\n")\n```';
    ornek.innerHTML = '<pre>örnek</pre>';
    ornek.dataset.copyB64 = btoa(kod);
    denetle(!window.extractMessageTextFromNode(ornek).includes('print'), 'Görünmeyen kaynak kopyalandı.');
    ornek.querySelector('pre').textContent = 'print("\\n")';
    denetle(window.extractMessageTextFromNode(ornek) === kod, 'Özgün kod bozuldu.');
  }

  async function aracSonuclariniDogrula() {
    const arac = id => {
      const blok = document.createElement('div');
      blok.className = 'cc-tool-block';
      blok.dataset.toolId = id;
      const baslik = document.createElement('div');
      baslik.className = 'cc-tool-header';
      baslik.setAttribute('role', 'button');
      const sonuc = document.createElement('div');
      sonuc.className = 'cc-tool-result';
      sonuc.textContent = 'önce';
      blok.append(baslik, sonuc);
      return blok;
    };
    const eski = document.createElement('div');
    eski.className = 'cc-message';
    eski.append(arac('ortak'));
    alan.replaceChildren(eski);
    const ekle = id => gonder('cc-stream-chunk', { target: alan.id, chunkType: 'tool_use', html: arac(id).outerHTML });
    await ekle('ortak');
    const tumu = alan.querySelector('.cc-tool-toggle-all');
    tumu.click();
    await ekle('ikinci');
    await gonder('cc-stream-chunk', { target: alan.id, chunkType: 'tool_result', toolId: 'ortak', html: 'sonra' });
    const sonuclar = alan.querySelectorAll('.cc-tool-result');
    denetle(sonuclar[0].textContent === 'önce' && sonuclar[1].textContent === 'sonra', 'Sonuç başka mesaja yazıldı.');
    denetle(tumu.getAttribute('aria-expanded') === 'false' && tumu.title.endsWith('göster') &&
      sonuclar[2].classList.contains('cc-tool-result-hidden'), 'Yeni sonuç toplu görünümü bozdu.');
    tumu.click();
    const ilk = sonuclar[1];
    ilk.closest('.cc-tool-block').querySelector('.cc-tool-header').click();
    sonuclar[2].classList.add('cc-tool-result-pending');
    await gonder('cc-stream-end', { target: alan.id });
    const topluDurum = (acik, eylem, ikon) => {
      denetle(tumu.getAttribute('aria-expanded') === String(acik) &&
        tumu.title === 'Tüm araç sonuçlarını ' + eylem && tumu.getAttribute('aria-label') === tumu.title &&
        tumu.querySelector('i').classList.contains(ikon) &&
        ilk.classList.contains('cc-tool-result-hidden') !== acik, 'Toplu araç düğmesi kalan sonuçla uyuşmuyor.');
    };
    denetle(!sonuclar[2].isConnected, 'Bekleyen araç sonucu kaldırılmadı.');
    topluDurum(false, 'göster', 'fa-eye-slash');
    tumu.click();
    topluDurum(true, 'gizle', 'fa-eye');
    alan.replaceChildren();
    await gonder('cc-stream-chunk', { target: alan.id, chunkType: 'tool_use', toolName: 'Read', toolId: 'tek' });
    alan.querySelector('.cc-tool-toggle-all').focus();
    await gonder('cc-stream-end', { target: alan.id });
    denetle(document.activeElement === alan.querySelector('.cc-shell-visibility-toggle'), 'Akışta odak kayboldu.');
    alan.replaceChildren();
    alan.style.cssText = 'height:180px;overflow:auto';
    await ekle('bir');
    await ekle('iki');
    const baslik = alan.querySelector('.cc-tool-header');
    baslik.tabIndex = 0;
    baslik.focus();
    const sonAraclar = alan.querySelector('.cc-tool-section').outerHTML;
    baslik.click();
    await gonder('cc-stream-end', { target: alan.id, finalContent: '<p>Yanıt</p>'.repeat(100),
      finalToolUsesHtml: sonAraclar });
    denetle(alan.querySelector('.cc-tool-result').classList.contains('cc-tool-result-hidden') &&
      !alan.querySelectorAll('.cc-tool-result')[1].classList.contains('cc-tool-result-hidden'),
      'Akış sonunda yalnız ilk sonuç kapalı kalmalı.');
    const sinir = alan.getBoundingClientRect();
    const odak = document.activeElement.getBoundingClientRect();
    denetle(document.activeElement.matches('.cc-tool-header') && odak.top >= sinir.top && odak.bottom <= sinir.bottom,
      'Son yanıt odaklanan aracı görünümden çıkardı.');
    alan.removeAttribute('style');
  }

  try {
    for (const secici of ['mb-topbar-tool-btn', 'mb-arama-ac', 'message-action-btn', 'destek-tab-btn']) {
      const hedef = document.createElement('button');
      hedef.className = secici;
      alan.append(hedef);
      for (const repeat of [true, false]) {
        const tus = new KeyboardEvent('keydown', {key: 'Enter', repeat, bubbles: true, cancelable: true});
        denetle(hedef.dispatchEvent(tus) !== repeat, 'Enter tekrarı hatalı: ' + secici);
      }
    }
    alan.innerHTML = '<div class="destek-tab-content active"><textarea></textarea><button class="destek-submit-btn"></button></div>'.repeat(2);
    const tiklar = [0, 0];
    alan.querySelectorAll('button').forEach((el, i) => el.onclick = () => tiklar[i]++);
    const yaz = alan.lastChild.firstChild;
    const gonderTus = () => yaz.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', ctrlKey: true, bubbles: true, cancelable: true }));
    gonderTus();
    alan.lastChild.style.display = 'none';
    gonderTus();
    const sekme = document.createElement('button');
    sekme.className = 'destek-tab-btn';
    alan.append(sekme);
    sekme.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', ctrlKey: true, bubbles: true, cancelable: true }));
    denetle(tiklar.join() === '0,1', 'Kısayol önceki forma taşındı.');
    panoIceriginiDogrula();
    await aracSonuclariniDogrula();
    alan.innerHTML = '<details class="ccs-row-more" open><summary>Menü</summary><button>Sil</button></details>';
    const sil = alan.querySelector('button');
    sil.focus();
    sil.click();
    denetle(document.activeElement === alan.querySelector('summary') && !alan.firstChild.open, 'Menü odağı kayboldu.');
    alan.innerHTML = '<div class="oo-oda-menu"><button data-oo-menu-ac>Aç</button>' +
      '<div class="oo-oda-menu-liste"><a href="#" download>Tutanak</a></div></div>';
    alan.querySelector('button').click();
    const indir = alan.querySelector('a');
    indir.addEventListener('click', e => e.preventDefault());
    indir.focus();
    indir.dispatchEvent(new KeyboardEvent('keydown', { key: '/', ctrlKey: true, bubbles: true }));
    document.querySelector('.shortcuts-close').dispatchEvent(new KeyboardEvent('keydown', {
      key: 'Escape', bubbles: true
    }));
    denetle(document.activeElement === alan.querySelector('button'), 'Kısayollar menüye dönmedi.');
    alan.querySelector('button').click();
    indir.focus();
    indir.click();
    denetle(document.activeElement === alan.querySelector('button'), 'İndirme odağı kayboldu.');
    alan.querySelector('button').click();
    alan.appendChild(document.createElement('button')).focus();
    denetle(!alan.querySelector('.oo-menu-acik'), 'Odak çıkınca menü kapanmadı.');
    window.openChatSearchModal();
    const sonuc = { results: [{ chat_id: '1', chat_title: 'İş' }], count: 1 };
    for (const ornek of ['[GÖRSEL:rapor.png]', '[GÖRSEL:rapor.png] Diğer dosya: `rapor`.txt']) {
      await gonder('chatSearchResults', { term: 'rapor.', results: [{ snippets: [{ snippet: ornek }] }] });
      const vurgu = document.querySelector('.chat-search-highlight');
      denetle(vurgu?.nextSibling.textContent.startsWith('png'), 'Vurgu kaynak dosyayla eşleşmedi.');
    }
    await gonder('chatSearchResults', {results: [sonuc.results[0], {chat_id: '2', chat_title: 'Plan'}], count: 2});
    const kartlar = document.querySelectorAll('.chat-search-result-card');
    kartlar[0].focus();
    kartlar[0].dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
    kartlar[1].focus();
    kartlar[1].dispatchEvent(new KeyboardEvent('keyup', { key: 'Enter', bubbles: true }));
    denetle(document.activeElement === kartlar[1], 'Önceki karttaki basış sonraki sonucu açtı.');
    await gonder('chatSearchResults', sonuc);
    for (const veri of [sonuc, { results: [] }]) {
      document.querySelector('.chat-search-result-card').focus();
      await gonder('chatSearchResults', veri);
      denetle(document.activeElement.matches('.chat-search-input'), 'Odak arama penceresinden çıktı.');
    }
    return 'Pano, akış, oturum menüleri ve arama odağı doğrulandı.';
  } finally {
    window.closeChatSearchModal();
    alan.remove();
  }
})
