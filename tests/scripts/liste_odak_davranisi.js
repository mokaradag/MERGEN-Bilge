// Uygulama açıldıktan sonra izole tarayıcı oturumunda çalıştırılır.
(async function () {
  const denetle = (kosul, mesaj) => { if (!kosul) throw new Error(mesaj); };
  const gonder = (ad, veri) => Shiny.shinyapp.dispatchMessage(JSON.stringify({ custom: { [ad]: veri } }));
  const alan = document.createElement('div');
  alan.id = 'ornek-akis';
  document.body.append(alan);
  try {
    alan.innerHTML = '<ol start="4"><li><p>İlk</p><ol><li>İç</li></ol></li>' +
      '<li value="8">Sekiz</li><li>Dokuz</li></ol><pre>  x = -1</pre>';
    const metin = window.extractMessageTextFromNode(alan);
    denetle(/4\. İlk\s+1\. İç\s+8\. Sekiz\s+9\. Dokuz\n  x = -1/.test(metin), metin);
    denetle(alan.querySelector('li').textContent === 'İlkİç', 'Kopyalama kaynağı değiştirdi.');
    alan.replaceChildren();
    await gonder('cc-stream-chunk', { target: alan.id, chunkType: 'tool_use', toolName: 'Read', toolId: 'tek' });
    alan.querySelector('.cc-tool-toggle-all').focus();
    await gonder('cc-stream-end', { target: alan.id });
    denetle(document.activeElement === alan.querySelector('.cc-shell-visibility-toggle'), 'Akışta odak kayboldu.');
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
    indir.click();
    denetle(document.activeElement === alan.querySelector('button'), 'İndirme odağı kayboldu.');
    window.openChatSearchModal();
    const sonuc = { results: [{ chat_id: '1', chat_title: 'İş' }], count: 1 };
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
