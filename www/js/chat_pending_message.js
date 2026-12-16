// www/js/chat_pending_message.js
// İyimser (bekleyen) istem balonu. Gönderilen istem sunucu turunu beklemeden
// "bekleyen" balon olarak çizilir. Yalnızca sunumdur: yetki, hız sınırı ve
// kalıcılık sunucuda kalır. input_handlers.js bu modülü
// window.MergenBekleyenIstem üzerinden kullanır.
//
// Durum sözleşmesi (istek başına, istemci kimliğiyle):
//   bekliyor  -> sunucu sonucu (mergenIstemSonucu) gelene kadar kayıt tutulur;
//                gönderim kilitlidir.
//   kabul     -> sunucu eklenen mesajın kimliğini (mesaj_id) döner; bekleyen
//                balon YALNIZCA o kimlikli asıl balon DOM'dayken kalkar.
//   ret       -> balon kalkar, metin girdiye geri yüklenir (taslak korunur).
//   ayrıldı   -> kap başka bir akışla temizlendi (Yeni Söyleşi/yükleme);
//                kilit kalkar ama sonuç hâlâ beklenir (ret metni kaybolmaz).
//   koptu     -> sonucu gelmemiş istemin akıbeti bilinemez (oturum yeniden
//                bağlanmaz); metin girdiye geri yüklenir, asla otomatik
//                gönderilmez.
//   zaman aşımı -> bağlantı açıkken sonuç sınırlı süre içinde gelmezse (olay
//                kayboldu) kilit kalkar, metin belirsiz-teslim bildirimiyle
//                girdiye geri yüklenir; asla otomatik gönderilmez. Bekleyen
//                balon gizli bir görünüm çapası olarak kapta kalır. Geç gelen
//                "kabul" (istemci kimliğiyle) onaylanan istemin DÜZENLENMEMİŞ
//                bölümünü girdiden HEMEN kaldırır (onaylanmış metin sonraki
//                gönderime karışmaz); görünüm değişmediyse istem, asıl balon
//                gelene dek kabul edilmiş balon olarak görünür kalır.
// Metin eşleşmesi yalnızca görsel bir ipucudur (çift balon titremesini
// önlemek için bekleyen balonu gizler); kabul/ret ve bağlantı kopması kararı
// asla metinden çıkarılmaz.

$(document).ready(function() {
  const bekleyenIstemler = [];
  let istemSirasi = 0;
  const kabulBekleyenler = [];
  const KABUL_DUGUM_BEKLEME_MS = 4000;
  // Sunucu sonucu için üst sınır: kayıp bir gönderim olayı (bağlantı açık)
  // gönderimi sonsuza dek kilitlemez. Sunucu turu bunun çok altında biter.
  const ISTEM_SONUC_BEKLEME_MS = 60000;
  // Zaman aşımına uğramış istemler (sınırlı): geç sonuç doğru eşlenir.
  const zamanAsimlari = [];
  let dugmeOnceki = null;
  // Sunucunun bildirdiği oturum sahibi nesli; her isteme eklenir.
  let canliBolge = null;

  function istemMetniCoz(b64) {
    try {
      return new TextDecoder().decode(Uint8Array.from(atob(b64 || ''), function(c) { return c.charCodeAt(0); }));
    } catch (e) { return null; }
  }

  // Ekran okuyucu bildirimi: meşgul balonun dışında, tek bir kibar canlı bölge.
  // Bölge modül yüklenirken (boş) oluşturulur; aynı görevde oluşturulup
  // doldurulan bir canlı bölgenin ilk duyurusu bazı ekran okuyucularda kaçar.
  if (document.body && typeof document.createElement === 'function') {
    canliBolge = document.createElement('div');
    canliBolge.setAttribute('role', 'status');
    canliBolge.setAttribute('aria-live', 'polite');
    canliBolge.className = 'mergen-istem-canli-bolge';
    canliBolge.style.cssText = 'position:absolute;top:0;left:0;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap;';
    document.body.appendChild(canliBolge);
  }
  function canliBildir(metin) {
    if (canliBolge) canliBolge.textContent = metin;
  }

  // Kilit yalnızca sonucu beklenen istemlere aittir: onaylanmış istem metni
  // girdide tutulmadığı için kabul sonrası ek bir kilit gerekmez.
  function kilitliMi() {
    for (const kayit of bekleyenIstemler) {
      if (!kayit.ayrildi) return true;
    }
    return false;
  }

  // Düğme bekleme durumu: Durdur simgesi GÖSTERİLMEZ (tıklama yutulurken
  // yanıltıcıydı); döner simge + "gönderiliyor" erişilebilir adı kullanılır.
  // Sunucu durdurma moduna geçtiyse simge/etiket sunucuya aittir, dokunulmaz.
  function dugmeDurumunuGuncelle() {
    const btn = document.querySelector('#send_stop_btn');
    if (!btn || !btn.classList) return;
    const aktif = kilitliMi();
    const durdurModu = btn.classList.contains('stop-mode');
    const ikon = typeof btn.querySelector === 'function' ? btn.querySelector('i') : null;
    if (aktif) {
      // Anlık görüntü yalnızca kilit etiketleri gerçekten değiştirdiğinde alınır
      // (durdurma modunda etiketler sunucunundur).
      if (!btn.classList.contains('mergen-istem-bekliyor')) {
        dugmeOnceki = durdurModu ? null : { title: btn.getAttribute('title'), aria: btn.getAttribute('aria-label') };
      }
      btn.classList.add('mergen-istem-bekliyor');
      btn.setAttribute('aria-busy', 'true');
      btn.setAttribute('aria-disabled', 'true');
      if (!durdurModu) {
        if (ikon) ikon.className = 'fa-solid fa-spinner fa-spin';
        btn.setAttribute('title', 'Gönderiliyor…');
        btn.setAttribute('aria-label', 'İstem gönderiliyor');
      }
      return;
    }
    if (!btn.classList.contains('mergen-istem-bekliyor')) return;
    btn.classList.remove('mergen-istem-bekliyor');
    btn.removeAttribute('aria-busy');
    btn.removeAttribute('aria-disabled');
    // Etiket/simge yalnızca hâlâ kilidin koyduğu değerdeyse geri yüklenir;
    // sunucu bu arada etiketi değiştirdiyse (ör. durdurma modundan çıkış)
    // sunucunun değeri korunur.
    if (!durdurModu && dugmeOnceki) {
      if (ikon && ikon.className === 'fa-solid fa-spinner fa-spin') ikon.className = 'fa-solid fa-paper-plane';
      if (btn.getAttribute('title') === 'Gönderiliyor…') {
        if (dugmeOnceki.title === null) btn.removeAttribute('title'); else btn.setAttribute('title', dugmeOnceki.title);
      }
      if (btn.getAttribute('aria-label') === 'İstem gönderiliyor') {
        if (dugmeOnceki.aria === null) btn.removeAttribute('aria-label'); else btn.setAttribute('aria-label', dugmeOnceki.aria);
      }
    }
    dugmeOnceki = null;
  }

  function bekleyenBalonOlustur(id, metin) {
    const sarmal = document.createElement('div');
    sarmal.id = 'message_wrapper_' + id;
    sarmal.className = 'mergen-bekleyen-istem';
    sarmal.setAttribute('aria-busy', 'true');
    sarmal.style.opacity = '0.85';
    const balon = document.createElement('div');
    balon.className = 'message-bubble';
    balon.style.animation = 'none'; // .message-bubble solması ilk kareleri boş gösteriyordu
    const kullanici = document.createElement('div');
    kullanici.className = 'user-message';
    const sonBaslik = document.querySelector('#chat_content_container .user-message .message-header');
    let baslik;
    if (sonBaslik) {
      baslik = sonBaslik.cloneNode(true);
      for (const el of baslik.querySelectorAll('.message-actions, [id]')) {
        if (el.classList.contains('message-actions')) el.remove(); else el.removeAttribute('id');
      }
    } else {
      const yeni = function(sinif, ebeveyn) {
        const el = document.createElement(sinif === 'fas fa-user' ? 'i' : 'div');
        el.className = sinif;
        if (ebeveyn) ebeveyn.appendChild(el);
        return el;
      };
      baslik = yeni('message-header');
      const avatar = yeni('user-avatar gradient-user', baslik);
      avatar.style.width = '40px';
      avatar.style.height = '40px';
      yeni('fas fa-user', avatar);
      const bilgi = yeni('message-info', baslik);
      const ad = document.querySelector('.mb-sidebar-user-name');
      yeni('message-author', bilgi).textContent = ad ? (ad.getAttribute('title') || ad.textContent || '') : '';
      yeni('message-time', bilgi);
    }
    const zaman = baslik.querySelector('.message-time');
    if (zaman) { zaman.textContent = 'Gönderiliyor…'; zaman.classList.remove('hidden'); }
    const icerik = document.createElement('div');
    icerik.className = 'message-content';
    icerik.style.whiteSpace = 'pre-wrap';
    icerik.textContent = metin;
    kullanici.appendChild(baslik);
    kullanici.appendChild(icerik);
    balon.appendChild(kullanici);
    sarmal.appendChild(balon);
    return sarmal;
  }

  // Kendi kaldırmamız gözlemcide "kap temizlendi" sayılmasın diye önce bağ koparılır.
  function balonuKaldir(kayit) {
    const el = kayit.el;
    kayit.el = null;
    if (el && el.parentNode) el.parentNode.removeChild(el);
  }

  function solmayiKapat(dugum) {
    const asil = dugum && dugum.querySelector ? dugum.querySelector('.message-bubble') : null;
    if (asil) { asil.classList.remove('animate-fadeIn'); asil.style.animation = 'none'; }
  }

  // Listede alanı verilen değere eşit ilk kaydın sırası (yoksa -1).
  function alanlaBul(liste, alan, deger) {
    for (let i = 0; i < liste.length; i++) if (liste[i][alan] && liste[i][alan] === deger) return i;
    return -1;
  }

  function listedenCikar(liste, kayit) {
    const i = liste.indexOf(kayit);
    if (i >= 0) liste.splice(i, 1);
  }

  function girisAlani() {
    return typeof window.getMergenChatInputElement === 'function' ? window.getMergenChatInputElement() : null;
  }

  function girisiYenile(giris) {
    if (typeof window.adjustTextareaHeight === 'function') window.adjustTextareaHeight(giris);
    if (typeof window.updateCharCounter === 'function') window.updateCharCounter();
  }

  // Geri yükleme bölümleri: kurtarmanın girdiye GERÇEKTEN eklediği metin, istek
  // kimliğiyle ve girdideki ARALIĞIYLA ([bas, son)) tutulur. Metin eşitliği
  // sahiplik kanıtı değildir: aralık, her girdi değişikliğinde düzenlenen
  // bölgeye göre kaydırılır (imleç konumu düzenlemenin yerini belirler; aynı
  // metinli iki bölümden hangisinin silindiği metinden çıkarılmaz).
  //   - Bölüm tamamen silinirse kaydı düşer (yeniden yazılan metin sahiplenilmez).
  //   - Bölüm düzenlenirse kaydı DÜZENLENDİ olarak kalır: geç kabul onu silmez
  //     (kullanıcının düzenlemesi korunur).
  //   - Bölümün dışındaki düzenleme (ayrı satırda taslak) sahipliği etkilemez.
  // Kayıtlar kullanıcı tüketene (gönderim), silene ya da sahip sıfırlanana dek
  // tutulur; sayı sınırı yoktur (her kayıt girdideki gerçek metne karşılık gelir).
  const geriYuklemeler = [];
  // Kullanıcı düzenleme yığını (tarayıcının Geri Al geçmişinin aynası): her
  // değer değiştiren kullanıcı düzenlemesi, düzenlemeden ÖNCEKİ tam değer ve o
  // andaki bölüm sahipliğinin kopyasıyla eklenir. Geri Al hedef aralık bildirmez;
  // geri alınan düzenleme, yığının tepesinden itibaren önceki değeri yeni değere
  // BİREBİR eşit olan ilk kayıttır ve sahiplik o düzenlemeden önceki hâline döner.
  // Böylece yalnızca silmenin kendisi geri alındığında sahiplik geri gelir;
  // silmeden sonra bağımsız yapıştırılan aynı metin, daha sonraki bir düzenlemenin
  // geri alınmasıyla sahiplenilmez. Programatik değişiklik (geri yükleme, kaldırma,
  // gönderim) ya da eşleşmeyen Geri Al yığını siler. Sınır aşılırsa en eski kayıt
  // düşer (yalnızca o kadar geriye sahiplik dönmez; sahip sıfırlaması tüm girdiyi temizler).
  const duzenlemeYigini = [];
  const DUZENLEME_YIGINI_SINIRI = 100;
  // Geç kabul edilmiş istek kimlikleri: Geri Al ile özgün hâliyle dönen bölümleri
  // hemen kaldırılır (onaylanmış istem yeniden gönderilmez).
  let kabulEdilenler = {};
  // Sahip değişiminden sonra girdinin yerel Geri Al/Yinele geçmişi önceki kimliğin
  // metnini taşıyabilir (tarayıcı programatik atamayla geçmişi silmez): bu sayfa
  // ömrü boyunca girdide Geri Al/Yinele engellenir.
  let geriAlEngeli = false;
  let sonDeger = '';
  let oncekiSecim = null;

  function ekImzasi() {
    const ek = document.querySelector('#file_prompt_indicator_ui');
    if (!ek || !ek.children || !ek.children.length) return '';
    const dogrudan = String(ek.textContent || '').trim();
    if (dogrudan) return dogrudan;
    const parcalar = [];
    for (let i = 0; i < ek.children.length; i++) {
      parcalar.push(String((ek.children[i] && ek.children[i].textContent) || '').trim());
    }
    return parcalar.join('|').trim();
  }

  function sahipsizleriBudala() {
    const canli = {};
    for (let i = 0; i < geriYuklemeler.length; i++) canli[geriYuklemeler[i].id] = true;
    // Geri Al ile dönebilecek (düzenleme yığınındaki) bölümlerin istekleri de canlıdır.
    for (let i = 0; i < duzenlemeYigini.length; i++) {
      for (let k = 0; k < duzenlemeYigini[i].bolumler.length; k++) canli[duzenlemeYigini[i].bolumler[k].id] = true;
    }
    const sahipsizZa = [];
    for (let i = 0; i < zamanAsimlari.length; i++) {
      if (!canli[zamanAsimlari[i].id]) sahipsizZa.push(zamanAsimlari[i]);
    }
    // Budanan kaydın gizli görünüm çapası da kaptan kalkar (sınırlı DOM).
    while (sahipsizZa.length > 8) {
      const eski = sahipsizZa.shift();
      listedenCikar(zamanAsimlari, eski);
      balonuKaldir(eski);
    }
  }

  // Eski ve yeni değer arasındaki tek düzenleme bölgesi. İmleç biliniyorsa
  // imleçten sonraki metin değişmemiş sonek sayılır (silinen özdeş satırın
  // hangisi olduğu böyle bulunur); bilinmiyorsa ortak önek/sonek kullanılır.
  function duzenlemeBolgesi(eski, yeni, imlec) {
    let sonek = -1;
    if (typeof imlec === 'number' && imlec >= 0 && imlec <= yeni.length) {
      const kuyruk = yeni.slice(imlec);
      if (kuyruk.length <= eski.length && eski.endsWith(kuyruk)) sonek = kuyruk.length;
    }
    if (sonek < 0) {
      sonek = 0;
      const enFazla = Math.min(eski.length, yeni.length);
      while (sonek < enFazla && eski[eski.length - 1 - sonek] === yeni[yeni.length - 1 - sonek]) sonek++;
    }
    const eskiSon = eski.length - sonek;
    const yeniSon = yeni.length - sonek;
    let bas = 0;
    const sinir = Math.min(eskiSon, yeniSon);
    while (bas < sinir && eski[bas] === yeni[bas]) bas++;
    return { bas: bas, eskiSon: eskiSon, yeniSon: yeniSon, eklenen: yeni.slice(bas, yeniSon) };
  }

  // beforeinput'ta kaydedilen (boş olmayan) seçim, değişikliğin gerçekten o
  // aralığı değiştirdiğini doğruluyorsa düzenleme bölgesi seçimden alınır:
  // seçili metnin üzerine yapıştırılan metin, metin farkına göre değil seçime
  // göre konumlanır. Doğrulanamazsa (ör. Geri Al) null döner.
  function secimBolgesi(eski, yeni, secim) {
    if (!secim || secim.uzunluk !== eski.length) return null;
    const bas = secim.bas;
    const son = secim.son;
    if (!(bas >= 0 && son > bas && son <= eski.length)) return null;
    const eklenenUzunluk = yeni.length - (eski.length - (son - bas));
    if (eklenenUzunluk < 0) return null;
    if (yeni.slice(0, bas) !== eski.slice(0, bas)) return null;
    if (yeni.slice(bas + eklenenUzunluk) !== eski.slice(son)) return null;
    return { bas: bas, eskiSon: son, yeniSon: bas + eklenenUzunluk, eklenen: yeni.slice(bas, bas + eklenenUzunluk), secimli: true };
  }

  // Geri alınan düzenleme: yığının tepesinden itibaren önceki değeri yeni değere
  // birebir eşit olan ilk kayıt (ondan sonrakiler de geri alınmıştır). Sahiplik
  // o düzenlemeden önceki hâline döner; geç kabul edilmiş, düzenlenmemiş ve
  // çakışmamış bölüm hemen kaldırılır. Eşleşme yoksa yığın silinir (eşleşme bozuldu).
  function geriAlSahipliginiDondur(yeni) {
    for (let i = duzenlemeYigini.length - 1; i >= 0; i--) {
      if (duzenlemeYigini[i].eski !== yeni) continue;
      const kayit = duzenlemeYigini.splice(i)[0];
      geriYuklemeler.length = 0;
      const kabuller = [];
      for (let k = 0; k < kayit.bolumler.length; k++) {
        geriYuklemeler.push(Object.assign({}, kayit.bolumler[k]));
        if (kabulEdilenler[kayit.bolumler[k].id]) kabuller.push(kayit.bolumler[k].id);
      }
      for (let k = 0; k < kabuller.length; k++) geriYuklemeyiUzlastir({ id: kabuller[k] });
      return true;
    }
    duzenlemeYigini.length = 0;
    return false;
  }

  // Girdinin bilinen son değerinden bu yana yapılan değişikliği bölümlere uygular.
  // Programatik atamalar (Escape, gönderim sonrası temizleme) da buradan geçer.
  function bolumleriEsitle(imlec, girdiTuru) {
    const giris = girisAlani();
    if (!giris) return;
    const yeni = String(giris.value || '');
    const eski = sonDeger;
    const secim = oncekiSecim;
    oncekiSecim = null;
    sonDeger = yeni;
    const geriAl = girdiTuru === 'historyUndo';
    // İzlenen bölüm ve geri alınabilecek kayıt yoksa izlenecek sahiplik yoktur.
    if (!geriYuklemeler.length && !duzenlemeYigini.length) return;
    if (geriAl && geriAlSahipliginiDondur(yeni)) return;
    // Seçili metnin değiştirilmesi (aynı metnin yapıştırılması dahil) değer
    // değişmese bile işlenir: seçimin TAMAMEN kapsadığı bölümün sahipliği düşer.
    const sd = geriAl ? null : secimBolgesi(eski, yeni, secim);
    if (yeni === eski && !sd) return;
    const d = sd || duzenlemeBolgesi(eski, yeni, imlec);
    const fark = yeni.length - eski.length;
    const ekleme = d.bas === d.eskiSon;
    const oncekiBolumler = [];
    for (let k = 0; k < geriYuklemeler.length; k++) oncekiBolumler.push(Object.assign({}, geriYuklemeler[k]));
    // Her kullanıcı düzenlemesi (Geri Al değil) yığına eklenir: daha sonraki bir
    // düzenlemenin geri alınması silmenin geri alınması sanılmaz.
    if (!geriAl) {
      duzenlemeYigini.push({ eski: eski, bolumler: oncekiBolumler });
      while (duzenlemeYigini.length > DUZENLEME_YIGINI_SINIRI) duzenlemeYigini.shift();
    }
    for (let i = 0; i < geriYuklemeler.length;) {
      const b = geriYuklemeler[i];
      if (d.secimli && d.bas <= b.bas && d.eskiSon >= b.son) {
        // Seçimle tamamen değiştirilen bölüm: eklenen metin sahiplenilmez.
        geriYuklemeler.splice(i, 1);
        continue;
      }
      if (b.oncekiAyirici != null) {
        if (d.eskiSon <= b.oncekiAyirici) b.oncekiAyirici += fark;
        else if (d.bas <= b.oncekiAyirici) b.oncekiAyirici = null;
      }
      let icinde;
      if (ekleme) {
        // Sınırdaki ekleme bölüme katılır; yalnızca satır sonuyla ayrılan ekleme
        // (ayrı satırdaki taslak) bölümün dışında kalır.
        const sonSinir = d.bas === b.son && eski[b.son - 1] !== '\n' && d.eklenen[0] !== '\n';
        const basSinir = d.bas === b.bas && d.eklenen[d.eklenen.length - 1] !== '\n';
        icinde = (d.bas > b.bas && d.bas < b.son) || sonSinir || basSinir;
      } else {
        icinde = d.bas < b.son && d.eskiSon > b.bas;
        if (!icinde) {
          const sol = d.eskiSon === b.bas && eski[b.bas - 1] === '\n' && /[^\n]/.test(yeni.charAt(d.yeniSon - 1));
          const sag = d.bas === b.son && eski[b.son] === '\n' && /[^\n]/.test(yeni.charAt(d.bas));
          if (sol || sag) b.duzenlendi = true;
        }
      }
      if (!icinde) {
        if (d.eskiSon <= b.bas) { b.bas += fark; b.son += fark; }
        i++;
        continue;
      }
      const bas = Math.min(b.bas, d.bas);
      const son = Math.max(b.son + fark, d.yeniSon);
      if (son <= bas) { geriYuklemeler.splice(i, 1); continue; }
      b.bas = bas;
      b.son = son;
      // Sahipliği yalnızca gerçek Geri Al kaydı geri yükler.
      b.duzenlendi = true;
      i++;
    }
    // Her karakter en çok bir isteğe aittir: çakışan bölümler kalıcı olarak
    // "çakıştı" sayılır, geç kabul onları kaldırmaz (sahip sıfırlaması kaldırır).
    for (let a = 0; a < geriYuklemeler.length; a++) {
      for (let c = a + 1; c < geriYuklemeler.length; c++) {
        const x = geriYuklemeler[a];
        const y = geriYuklemeler[c];
        if (x.bas < y.son && y.bas < x.son) { x.cakisti = true; y.cakisti = true; }
      }
    }
    sahipsizleriBudala();
  }

  // Seçilen sahiplerin bölümleri aralıklarıyla kesilir; diğer bölümler ve
  // taslak aynen kalır. Kesilen bölümün ayırıcı satır sonu da birlikte kalkar.
  function bolumleriKaldir(secici) {
    const giris = girisAlani();
    if (!giris) return;
    bolumleriEsitle();
    const secilen = geriYuklemeler.filter(secici);
    if (!secilen.length) return;
    const deger = sonDeger;
    const secBas = typeof giris.selectionStart === 'number' ? giris.selectionStart : null;
    const secSon = typeof giris.selectionEnd === 'number' ? giris.selectionEnd : null;
    const kalanlar = geriYuklemeler.filter(function(b) { return secilen.indexOf(b) < 0; });
    const araliklar = secilen.map(function(b) {
      let bas = b.bas;
      let son = b.son;
      if (b.ayirici || deger[son - 1] !== '\n') {
        const sonrakiBolum = kalanlar.some(function(k) { return k.bas <= son && son < k.son; });
        // Önceki satır sonu yalnızca kalan hiçbir bölüme ait değilse kesilir.
        let oncekiSahipli = false;
        for (let k = 0; k < kalanlar.length; k++) if (kalanlar[k].bas <= bas - 1 && bas - 1 < kalanlar[k].son) oncekiSahipli = true;
        if (deger[son] === '\n' && !sonrakiBolum) son++;
        else if (son === deger.length && bas > 0 && b.oncekiAyirici === bas - 1 && deger[bas - 1] === '\n' && !oncekiSahipli) bas--;
      }
      return [bas, son];
    }).sort(function(x, y) { return x[0] - y[0]; });
    const birlesik = [];
    araliklar.forEach(function(r) {
      const son = birlesik[birlesik.length - 1];
      if (son && r[0] <= son[1]) son[1] = Math.max(son[1], r[1]); else birlesik.push(r.slice());
    });
    // Eski konumu kesimden sonraki konuma eşler.
    const esle = function(konum) {
      let kayma = 0;
      for (let i = 0; i < birlesik.length; i++) {
        const r = birlesik[i];
        if (konum <= r[0]) break;
        kayma += Math.min(konum, r[1]) - r[0];
      }
      return konum - kayma;
    };
    let yeni = '';
    let imlec = 0;
    birlesik.forEach(function(r) { yeni += deger.slice(imlec, r[0]); imlec = r[1]; });
    yeni += deger.slice(imlec);
    geriYuklemeler.length = 0;
    kalanlar.forEach(function(b) {
      if (b.oncekiAyirici != null) {
        const konum = esle(b.oncekiAyirici);
        b.oncekiAyirici = esle(b.oncekiAyirici + 1) > konum ? konum : null;
      }
      b.bas = esle(b.bas);
      b.son = esle(b.son);
      if (b.son > b.bas) geriYuklemeler.push(b);
    });
    giris.value = yeni;
    sonDeger = yeni;
    duzenlemeYigini.length = 0;
    if (secBas !== null && secSon !== null && typeof giris.setSelectionRange === 'function') {
      try { giris.setSelectionRange(esle(secBas), esle(secSon)); } catch (e) {}
    }
    sahipsizleriBudala();
    girisiYenile(giris);
  }

  // Ret/bağlantı kopması: metin kaybolmaz. Bekleme sırasında yazılmış bir
  // taslak varsa üzerine yazılmaz; reddedilen istem taslağın önüne eklenir.
  // Eklenen bölüm istek kimliğiyle kaydedilir: geç kabulde yalnızca o bölüm
  // kalkar, taslak ve diğer isteklerin bölümleri korunur.
  function metniGeriYukle(kayit) {
    const giris = girisAlani();
    const ham = String(kayit.hamMetin || '');
    if (!giris || !ham.trim()) return false;
    bolumleriEsitle();
    const mevcut = sonDeger;
    const secBas = typeof giris.selectionStart === 'number' ? giris.selectionStart : null;
    const secSon = typeof giris.selectionEnd === 'number' ? giris.selectionEnd : null;
    if (!mevcut.trim()) {
      geriYuklemeler.length = 0;
      giris.value = ham;
      geriYuklemeler.unshift({ id: kayit.id, bas: 0, son: ham.length, duzenlendi: false, ayirici: false });
    } else if (mevcut === ham && !geriYuklemeler.length) {
      // BİREBİR aynı bağımsız taslak: hiçbir şey eklenmez, sahiplik de alınmaz.
      // Yalnızca boşlukta farklı olan istem geri yüklenir (biçim kaybolmaz).
      return true;
    } else {
      // Ayırıcı satır sonu istem aralığına katılmaz: sınırda yeni satır ekleme
      // ilgisiz taslağı isteme bağlamaz; kaldırmada ayırıcı ayrı temizlenir.
      const ek = ham + '\n';
      giris.value = ek + mevcut;
      for (const b of geriYuklemeler) {
        if (b.bas === 0) b.oncekiAyirici = ham.length;
        else if (b.oncekiAyirici != null) b.oncekiAyirici += ek.length;
        b.bas += ek.length;
        b.son += ek.length;
      }
      geriYuklemeler.unshift({ id: kayit.id, bas: 0, son: ham.length, duzenlendi: false, ayirici: true });
      if (secBas !== null && secSon !== null && typeof giris.setSelectionRange === 'function') {
        try { giris.setSelectionRange(secBas + ek.length, secSon + ek.length); } catch (e) {}
      }
    }
    sonDeger = String(giris.value || '');
    duzenlemeYigini.length = 0;
    girisiYenile(giris);
    return true;
  }

  // Geç kabul (asıl balon DOM'dayken): yalnızca bu isteğin DÜZENLENMEMİŞ bölümü
  // kalkar; kullanıcının düzenlediği ya da başka istekle çakışan bölüm kalır.
  function geriYuklemeyiUzlastir(kayit) {
    bolumleriKaldir(function(b) { return b.id === kayit.id && !b.duzenlendi && !b.cakisti; });
  }


  // Önceki zaman aşımlarının gizli çapaları görünür içerik sayılmaz.
  function sohbetKabiBosMu(kendiBalonu) {
    if (!sohbetKabi) return false;
    for (const dugum of sohbetKabi.children) {
      if (dugum === kendiBalonu) continue;
      if (!dugum.classList?.contains('mergen-bekleyen-istem') || dugum.style?.display !== 'none') return false;
    }
    return true;
  }

  function karsilamayiGeriGetir(kayit) {
    // Karşılama yalnızca görünüm hâlâ aynıysa (kapta başka balon yoksa) geri gelir;
    // kullanıcı bu arada bir söyleşi açtıysa etkin söyleşi gizlenmez.
    if (kayit.ayrildi || !kayit.karsilamaGizlendi) return;
    const $karsilama = $('#welcome_fullscreen_container');
    if (sohbetKabiBosMu(kayit.el) && $karsilama.children().length > 0) {
      kayit.karsilamaGeriGeldi = true;
      $karsilama.removeClass('hidden');
      $(sohbetKabi).hide();
    }
  }

  // Görünen dosya adı, seçimin öncekiyle aynı olduğunu kanıtlamaz.
  function dosyaRetBildirimi(kayit) {
    const ekVar = !!document.querySelector('#file_prompt_indicator_ui')?.children?.length;
    const adDegisti = ekVar && !!kayit.ekImzasi && ekImzasi() !== kayit.ekImzasi;
    const metin = 'Dosya istemi gönderilemedi ya da iletildiği doğrulanamadı. ';
    if (adDegisti) return metin + 'Seçili dosya eki değişmiş olabilir; göndermeden önce dosya seçimini kontrol edin.';
    if (ekVar) return metin + 'Göndermeden önce seçili dosya ekini kontrol edip tekrar deneyin.';
    return metin + 'Lütfen dosyayı yeniden ekleyip tekrar deneyin.';
  }

  function retBildirimi(kayit, bildirim, geriYuklendi) {
    let metin = bildirim || 'İstem gönderilemedi; metin giriş alanına geri yüklendi.';
    // Metin + dosya istemi: metin geri yüklenir ama ek seçimi gönderimdekiyle
    // aynı olmayabilir; yeniden gönderim isteğin anlamını sessizce değiştirmesin.
    if (geriYuklendi && kayit.ekImzasi) {
      const simdikiEk = ekImzasi();
      metin += !simdikiEk
        ? ' Gönderimdeki dosya eki artık seçili değil; göndermeden önce dosyayı yeniden ekleyin.'
        : (simdikiEk !== kayit.ekImzasi
          ? ' Seçili dosya eki değişmiş olabilir; göndermeden önce dosya seçimini kontrol edin.'
          : ' Göndermeden önce seçili dosya ekini kontrol edin.');
    }
    if (!geriYuklendi && !String(kayit.hamMetin || '').trim()) return dosyaRetBildirimi(kayit);
    return metin;
  }

  // gizliTut: sonucu belirsiz (zaman aşımı) istemin balonu kaldırılmaz, gizli
  // görünüm çapası olarak kapta kalır. Kap temizlenirse (Yeni Söyleşi/yükleme)
  // çapa da gider; geç kabul böylece görünümün değişip değişmediğini bilir.
  function reddet(kayit, bildirim, gizliTut) {
    if (gizliTut && kayit.el) {
      kayit.el.style.display = 'none';
      kayit.el.removeAttribute('aria-busy');
    } else {
      balonuKaldir(kayit);
    }
    const geriYuklendi = metniGeriYukle(kayit);
    karsilamayiGeriGetir(kayit);
    const metin = retBildirimi(kayit, bildirim, geriYuklendi);
    if (gizliTut && !geriYuklendi && typeof window.showToast === 'function') window.showToast(metin, 'warning');
    // Daha yeni bir istem hâlâ gönderiliyorsa onun durumu silinmez: bildirim
    // önceki isteme ait olduğunu belirtir ve süren gönderimi yeniden duyurur.
    canliBildir(kilitliMi() ? 'Önceki istem: ' + metin + ' Yeni istem gönderiliyor…' : metin);
  }

  function kabulBekleyeniBitir(kayit, dugum) {
    listedenCikar(kabulBekleyenler, kayit);
    if (kayit.zamanlayici) clearTimeout(kayit.zamanlayici);
    if (dugum) solmayiKapat(dugum);
    balonuKaldir(kayit);
    dugmeDurumunuGuncelle();
  }

  // Asıl balon gecikirse kabul edilmiş istem kaybolmaz: bekleyen balon
  // "gönderiliyor" durumundan çıkar, görünür kalır; asıl balon gelince kalkar.
  function kabulGorunumunuTamamla(kayit) {
    const el = kayit.el;
    if (!el) return;
    el.removeAttribute('aria-busy');
    el.style.opacity = '';
    const zaman = el.querySelector ? el.querySelector('.message-time') : null;
    if (zaman) zaman.textContent = '';
  }

  function kabulEt(kayit, mesajId) {
    // Başka bir istem hâlâ gönderiliyorsa onun durumu duyurulmaya devam eder.
    if (!kilitliMi()) canliBildir('İstem gönderildi.');
    const dugum = mesajId && typeof document.getElementById === 'function'
      ? document.getElementById('message_wrapper_' + mesajId) : null;
    if (dugum || !mesajId || !kayit.el) {
      if (dugum) solmayiKapat(dugum);
      balonuKaldir(kayit);
      return;
    }
    // Asıl balon henüz çizilmedi (ya da metin eşleşmesi başka bir balona aitti):
    // bekleyen balon görünür kalır ve o kimlikli balon gelince kalkar.
    kayit.el.style.display = '';
    kayit.mesajId = mesajId;
    kabulBekleyenler.push(kayit);
    kayit.zamanlayici = setTimeout(function() { kabulGorunumunuTamamla(kayit); }, KABUL_DUGUM_BEKLEME_MS);
  }

  const sohbetKabi = typeof document.getElementById === 'function' ? document.getElementById('chat_content_container') : null;
  function kaptaMi(dugum) {
    for (let p = dugum; p; p = p.parentNode) if (p === sohbetKabi) return true;
    return false;
  }
  if (typeof MutationObserver === 'function' && sohbetKabi) new MutationObserver(function(kayitlar) {
    if (!bekleyenIstemler.length && !kabulBekleyenler.length) return;
    let degisti = false;
    kayitlar.forEach(function(k) {
      (k.removedNodes || []).forEach(function(dugum) {
        const kayit = bekleyenIstemler[alanlaBul(bekleyenIstemler, 'el', dugum)];
        if (kayit) { kayit.el = null; kayit.ayrildi = true; degisti = true; }
        const kabul = kabulBekleyenler[alanlaBul(kabulBekleyenler, 'el', dugum)];
        if (kabul) { kabul.el = null; kabulBekleyeniBitir(kabul, null); }
      });
      (k.addedNodes || []).forEach(function(dugum) {
        if (!dugum.querySelector || (dugum.classList && dugum.classList.contains('mergen-bekleyen-istem'))) return;
        const kabul = kabulBekleyenler.find(function(b) { return dugum.id === 'message_wrapper_' + b.mesajId; });
        // Kayıtlar teslim edilmeden eklenip kaldırılan düğüm kabulü sonlandırmaz:
        // kabul, aynı kimlikli bağlı bir balon gelene dek bekler.
        if (kabul) { if (kaptaMi(dugum)) kabulBekleyeniBitir(kabul, dugum); return; }
        const icerik = dugum.querySelector('.user-message .message-content[data-copy-b64]');
        if (!icerik) return;
        const metin = (istemMetniCoz(icerik.getAttribute('data-copy-b64')) || '').trim();
        // Teslimden önce eklenip kaldırılan (kopuk) düğüm görsel eşleşme sayılmaz.
        if (!kaptaMi(dugum)) return;
        const kayit = bekleyenIstemler.find(function(b) { return !b.ayrildi && !b.sunucuDugumu && b.metin === metin; });
        if (!kayit) return;
        // Görsel ipucu: çift balon görünmesin diye bekleyen balon gizlenir; karar sunucudan gelir.
        kayit.sunucuDugumu = dugum;
        solmayiKapat(dugum);
        if (kayit.el) kayit.el.style.display = 'none';
      });
    });
    // Görsel eşleşmesi kaptan ayrılan bekleyen istem yeniden görünür olur
    // (sonuç gelene dek istem kaybolmaz; kilit sonuca kadar sürer).
    for (const b of bekleyenIstemler) {
      if (b.sunucuDugumu && !kaptaMi(b.sunucuDugumu)) {
        b.sunucuDugumu = null;
        if (b.el) b.el.style.display = '';
      }
    }
    if (degisti) dugmeDurumunuGuncelle();
  }).observe(sohbetKabi, { childList: true, subtree: true });

  if (window.Shiny && typeof Shiny.addCustomMessageHandler === 'function') {
    Shiny.addCustomMessageHandler('mergenIstemSonucu', function(veri) {
      // Ses penceresi kapandı. Yazılı taslağı ezmeden dökümü geri koy.
      if (veri && veri.durum === 'ret' && typeof veri.sesli_metin === 'string') {
        metniGeriYukle({ id: 'ses_' + (++istemSirasi), hamMetin: veri.sesli_metin });
        dugmeDurumunuGuncelle();
        return;
      }
      const kayit = bekleyenIstemler[alanlaBul(bekleyenIstemler, 'id', veri && veri.client_id)];
      if (!kayit) { gecSonucuIsle(veri); return; }
      listedenCikar(bekleyenIstemler, kayit);
      if (kayit.sonucZamanlayici) clearTimeout(kayit.sonucZamanlayici);
      if (veri.durum === 'kabul') kabulEt(kayit, String(veri.mesaj_id || '')); else reddet(kayit);
      dugmeDurumunuGuncelle();
    });
  }

  function sahipDegisti(veri) {
    // Aynı kullanıcının yetki kapsamı değişti (sahip aynı): eski kapsamla
    // yola çıkan istem sunucuda işlenmez; metni ret gibi geri yüklenir ve
    // açıkça bildirilir. Önceki geri yüklemeler ve taslak kullanıcının kalır.
    if (veri && veri.neden === 'yetki_degisti') {
      const yetkiBekleyenleri = bekleyenIstemler.splice(0);
      for (let i = 0; i < yetkiBekleyenleri.length; i++) {
        if (yetkiBekleyenleri[i].sonucZamanlayici) clearTimeout(yetkiBekleyenleri[i].sonucZamanlayici);
        reddet(yetkiBekleyenleri[i], 'Oturum yetkileri güncellendi; istem gönderilmedi, metin giriş alanına geri yüklendi.');
      }
      dugmeDurumunuGuncelle();
      return;
    }
    bekleyenIstemler.splice(0).concat(kabulBekleyenler.splice(0), zamanAsimlari.splice(0)).forEach(function(kayit) {
      if (kayit.sonucZamanlayici) clearTimeout(kayit.sonucZamanlayici);
      if (kayit.zamanlayici) clearTimeout(kayit.zamanlayici);
      balonuKaldir(kayit);
    });
    geriYuklemeler.length = 0;
    duzenlemeYigini.length = 0;
    kabulEdilenler = {};
    geriAlEngeli = true;
    const giris = girisAlani();
    if (giris) {
      // Boş alanda bile önceki sahibin yerel düzenleme geçmişini sıfırla.
      giris.value = ' ';
      giris.value = '';
      sonDeger = '';
      girisiYenile(giris);
    }
    canliBildir('');
    dugmeDurumunuGuncelle();
  }

  // Zaman aşımından sonra gelen sonuç: "ret" için metin zaten geri yüklendi.
  // "Kabul" istemci kimliğiyle eşlenir: istem sunucuda kayıtlıdır, bu yüzden
  // DÜZENLENMEMİŞ geri yükleme bölümü girdiden hemen kalkar (taslak ve
  // düzenlenmiş bölüm kalır; onaylanmış metin yeni istek kimliğiyle yeniden
  // gönderilemez). Görünüm değişmediyse (gizli çapa hâlâ kaptaysa) istem,
  // asıl balon gelene dek kabul edilmiş balon olarak görünür kalır.
  function gecSonucuIsle(veri) {
    const i = alanlaBul(zamanAsimlari, 'id', veri && veri.client_id);
    if (i < 0) return;
    const kayit = zamanAsimlari.splice(i, 1)[0];
    if (veri.durum !== 'kabul') { balonuKaldir(kayit); return; }
    if (!kilitliMi()) canliBildir('Gecikmeli istem iletildi.');
    // Kabul edilen istek hatırlanır: silinmiş bölümü Geri Al ile özgün hâliyle
    // dönerse hemen kaldırılır, yeniden gönderilmez.
    kabulEdilenler[kayit.id] = true;
    geriYuklemeyiUzlastir(kayit);
    const mesajId = String(veri.mesaj_id || '');
    const dugum = mesajId && typeof document.getElementById === 'function'
      ? document.getElementById('message_wrapper_' + mesajId) : null;
    const ayniGorunum = !!(kayit.el && sohbetKabi && kayit.el.parentNode === sohbetKabi);
    // Zaman aşımı karşılamayı geri getirdiyse ve görünüm değişmediyse söyleşi
    // kabı yeniden gösterilir (asıl balon zaten kaptaysa da kabul görünür olur).
    if (ayniGorunum && kayit.karsilamaGeriGeldi) {
      $('#welcome_fullscreen_container').addClass('hidden');
      $(sohbetKabi).show();
    }
    if (dugum || !mesajId || !ayniGorunum) {
      if (dugum) solmayiKapat(dugum);
      balonuKaldir(kayit);
      return;
    }
    kayit.el.style.display = '';
    kabulGorunumunuTamamla(kayit);
    kayit.mesajId = mesajId;
    kabulBekleyenler.push(kayit);
  }

  function sonucZamanAsimi(kayit) {
    if (bekleyenIstemler.indexOf(kayit) < 0) return;
    listedenCikar(bekleyenIstemler, kayit);
    zamanAsimlari.push(kayit);
    reddet(kayit, 'İstemin iletilip iletilmediği doğrulanamadı; metin giriş alanına geri yüklendi. Göndermeden önce söyleşiyi kontrol edin.', true);
    sahipsizleriBudala();
    dugmeDurumunuGuncelle();
  }

  // Bağlantı koptu: sonucu gelmemiş istemin kabul edilip edilmediği bilinemez.
  // Aynı metinli bir balon kabul kanıtı sayılmaz; istem kaybolmasın diye metin
  // girdiye geri yüklenir ve belirsizlik açıkça bildirilir (otomatik yeniden
  // gönderim yok; kabul edilmişse yeniden yüklemede kayıtlı söyleşide görünür).
  $(document).on('shiny:disconnected', function() {
    // Tüm istemler önce listeden çıkar: hepsi aynı anda düştüğü için bildirim
    // "yeni istem gönderiliyor" demez.
    bekleyenIstemler.splice(0).forEach(function(kayit) {
      if (kayit.sonucZamanlayici) clearTimeout(kayit.sonucZamanlayici);
      reddet(kayit, 'Bağlantı koptu; istemin iletilip iletilmediği doğrulanamadı. Metin giriş alanına geri yüklendi.');
    });
    dugmeDurumunuGuncelle();
  });

  // Bekleyen istem tekrar gönderilmez. Kabul ikinci tıklamadan önce gelse
  // bile aynı çift tıklama yeni yanıtı durdurmaz; bağımsız tıklama çalışır.
  if (typeof document.addEventListener === 'function') document.addEventListener('click', function(e) {
    const btn = e.target && e.target.closest ? e.target.closest('#send_stop_btn') : null;
    if (btn && (e.detail > 1 || btn.classList.contains('mergen-istem-bekliyor'))) {
      e.preventDefault();
      e.stopPropagation();
    }
  }, true);

  // Kullanıcı düzenlemesi öncesi seçimi kaydet: tüm girdinin değiştirilmesi
  // (Ctrl+A + yapıştır/yaz) eski geri yükleme sahipliğini düşürür. Sahip
  // değişiminden sonra girdide Geri Al/Yinele engellenir.
  if (typeof document.addEventListener === 'function') document.addEventListener('beforeinput', function(e) {
    if (!e.target || e.target !== girisAlani()) return;
    if (geriAlEngeli && (e.inputType === 'historyUndo' || e.inputType === 'historyRedo')) {
      if (typeof e.preventDefault === 'function') e.preventDefault();
      return;
    }
    oncekiSecim = {
      bas: typeof e.target.selectionStart === 'number' ? e.target.selectionStart : -1,
      son: typeof e.target.selectionEnd === 'number' ? e.target.selectionEnd : -1,
      uzunluk: String(e.target.value || '').length
    };
  }, true);

  // Kullanıcı düzenlemesi bölüm aralıklarına imleç konumuyla uygulanır: silinen
  // bölümün sahipliği düşer, aynı metin sonradan yeniden yazılsa da geç kabul
  // onu silmez; düzenlenen bölüm sahip sıfırlamasına dek izlenir.
  if (typeof document.addEventListener === 'function') document.addEventListener('input', function(e) {
    if (!e.target || e.target !== girisAlani()) return;
    if (e.isTrusted && e.inputType && !e.inputType.startsWith('history')) geriAlEngeli = false;
    const imlec = typeof e.target.selectionEnd === 'number' ? e.target.selectionEnd : undefined;
    bolumleriEsitle(imlec, e.inputType);
    dugmeDurumunuGuncelle();
  }, true);

  window.MergenBekleyenIstem = {
    varMi: kilitliMi,
    // Girdi programatik olarak değiştiğinde (Escape ile temizleme gibi; 'input'
    // olayı yayılmaz) bölüm sahipliği ve düğme kilidi hemen uzlaştırılır.
    girdiDegisti: function() { bolumleriEsitle(); dugmeDurumunuGuncelle(); },
    sahipDegisti: sahipDegisti,
    ekle: function(hamMetin) {
      // Gönderim girdiyi tüketir: önceki geri yüklemelerin sahipliği biter.
      geriYuklemeler.length = 0;
      duzenlemeYigini.length = 0;
      kabulEdilenler = {};
      sahipsizleriBudala();
      // Sayaç aynı zaman dilimindeki gönderimleri, sayfa zamanı yeniden yüklemeleri ayırır.
      const sayfaZamani = Math.floor(window.performance?.timeOrigin || Date.now());
      const istemKimligi = 'istem_' + sayfaZamani.toString(36) + '_' + (++istemSirasi).toString(36);
      const gosterilecek = hamMetin.trim() || 'Seçili dosyaların özeti istendi.';
      const kayit = { id: istemKimligi, metin: gosterilecek, hamMetin: hamMetin, el: null,
                      karsilamaGizlendi: false, ayrildi: false, sunucuDugumu: null, ekImzasi: ekImzasi() };
      const kap = sohbetKabi;
      if (kap && typeof document.createElement === 'function') {
        const $karsilama = $('#welcome_fullscreen_container');
        if ($karsilama.length && !$karsilama.hasClass('hidden') && $karsilama.children().length > 0) {
          $karsilama.addClass('hidden');
          $(kap).show();
          kayit.karsilamaGizlendi = true;
        }
        kayit.el = bekleyenBalonOlustur(istemKimligi, gosterilecek);
        kap.appendChild(kayit.el);
      }
      bekleyenIstemler.push(kayit);
      kayit.sonucZamanlayici = setTimeout(function() { sonucZamanAsimi(kayit); }, ISTEM_SONUC_BEKLEME_MS);
      dugmeDurumunuGuncelle();
      canliBildir('İstem gönderiliyor…');
      return istemKimligi;
    }
  };
});
