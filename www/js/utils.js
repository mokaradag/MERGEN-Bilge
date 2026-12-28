// www/js/utils.js
// Bu dosya genel yardımcı fonksiyonları ve araçları içerir.

// Global değişkenler
window.isNearBottom = true;
const charLimit = 20000;

// Debounce (gecikmeli çalıştırma) fonksiyonu
function debounce(func, wait) {
  let timeout;
  return function executedFunction(...args) {
    const later = () => {
      clearTimeout(timeout);
      func(...args);
    };
    clearTimeout(timeout);
    timeout = setTimeout(later, wait);
  };
}

// Textarea yüksekliğini içeriğe göre ayarla
// Kaydırma çubuğu yalnızca içerik 120 piksel sınırını aştığında görünür;
// tek satır içerikte 'overflow-y: hidden' durumu korunur. Bu, Windows VM
// üzerinde tek satır mesajda bile beliren kaydırma çubuğu regresyonunu
// önler.
window.adjustTextareaHeight = function(textarea) {
  if (!textarea) return;
  textarea.style.height = 'auto';
  // Dar ekranda yer tutucu satırları boş düzenleyiciyi büyütmesin.
  var naturalHeight = textarea.value ? textarea.scrollHeight : 24;
  textarea.style.height = Math.min(naturalHeight, 120) + 'px';
  textarea.style.overflowY = naturalHeight > 120 ? 'auto' : 'hidden';
};

// Sohbet penceresini en alta kaydır
window.scrollToBottom = function(smooth) {
  if (smooth === undefined) smooth = true;
  var container = $('.chat-container');
  if (container.length) {
    container[0].scrollTo({
      top: container[0].scrollHeight,
      behavior: smooth ? 'smooth' : 'auto'
    });
    
    window.isNearBottom = true;
    $('#scroll_to_bottom_container').removeClass('show');
  }
};

// Akıllı kaydırma (Smart Scroll)
window.smartScrollToBottom = function(smooth = true) {
  const chatWrapper = document.querySelector('.chat-content-wrapper');
  const chatContainer = document.querySelector('.chat-container');
  
  if (chatWrapper) {
    chatWrapper.scrollTo({
      top: chatWrapper.scrollHeight,
      behavior: smooth ? 'smooth' : 'auto'
    });
  } else if (chatContainer) {
    chatContainer.scrollTo({
      top: chatContainer.scrollHeight,
      behavior: smooth ? 'smooth' : 'auto'
    });
  }
  
  window.isNearBottom = true;
  $('#scroll_to_bottom_container').removeClass('show');
};

// Kaydırma pozisyonunu kontrol et (Kullanıcı yukarıda mı?)
window.checkScrollPosition = function() {
  var container = $('.chat-container');
  if (container.length) {
    var scrollHeight = container[0].scrollHeight;
    var scrollTop = container.scrollTop();
    var clientHeight = container.height();
    var distanceFromBottom = scrollHeight - scrollTop - clientHeight;
    
    window.isNearBottom = distanceFromBottom < 20;
    
    if (window.isNearBottom) {
      $('#scroll_to_bottom_container').removeClass('show');
    } else {
      $('#scroll_to_bottom_container').addClass('show');
    }
  }
};

// Karakter sayacını güncelle
window.updateCharCounter = function() {
  const chatInputEl = (typeof window.getMergenChatInputElement === 'function')
    ? window.getMergenChatInputElement()
    : (
      document.getElementById('user_input') ||
      document.querySelector('.chat-input') ||
      document.querySelector('textarea[name="user_input"]')
    );
  const counterEl = document.getElementById('char_counter');
  if (!counterEl) return;

  const currentLength = chatInputEl ? Array.from(chatInputEl.value || '').length : 0;
  counterEl.textContent = `${currentLength} / ${charLimit}`;

  if (currentLength > charLimit) {
    counterEl.style.color = 'var(--danger-color)';
    counterEl.classList.remove('char-limit-exceeded');
    void counterEl.offsetWidth;
    counterEl.classList.add('char-limit-exceeded');
  } else {
    counterEl.style.color = 'var(--text-muted)';
    counterEl.classList.remove('char-limit-exceeded');
  }
};

// Metni panoya kopyala
// Base64 kopya yükünü çöz
window.decodeCopyBase64 = function(payload) {
  if (!payload) return '';

  try {
    return decodeURIComponent(escape(atob(payload)));
  } catch (e) {
    try {
      return atob(payload);
    } catch (e2) {
      return '';
    }
  }
};

// Son çare textarea kopyalama
window.copyWithHiddenTextarea = function(text) {
  return new Promise(function(resolve, reject) {
    var textarea = document.createElement('textarea');
    textarea.value = text == null ? '' : String(text);
    textarea.setAttribute('readonly', '');
    textarea.style.position = 'fixed';
    textarea.style.left = '10px';
    textarea.style.top = '10px';
    textarea.style.width = '1px';
    textarea.style.height = '1px';
    textarea.style.padding = '0';
    textarea.style.border = '0';
    textarea.style.opacity = '0';
    textarea.style.zIndex = '-1';
    textarea.style.whiteSpace = 'pre';

    document.body.appendChild(textarea);

    var oncekıSecim = document.getSelection();
    var oncekıAraliklar = [];
    if (oncekıSecim) {
      for (var i = 0; i < oncekıSecim.rangeCount; i++) {
        oncekıAraliklar.push(oncekıSecim.getRangeAt(i));
      }
    }

    textarea.focus();
    textarea.select();
    textarea.setSelectionRange(0, textarea.value.length);

    try {
      var basarili = document.execCommand('copy');

      setTimeout(function() {
        document.body.removeChild(textarea);

        if (oncekıSecim) {
          oncekıSecim.removeAllRanges();
          oncekıAraliklar.forEach(function(r) {
            oncekıSecim.addRange(r);
          });
        }

        if (basarili) {
          resolve();
        } else {
          reject(new Error('Textarea copy basarisiz'));
        }
      }, 0);
    } catch (err) {
      document.body.removeChild(textarea);

      if (oncekıSecim) {
        oncekıSecim.removeAllRanges();
        oncekıAraliklar.forEach(function(r) {
          oncekıSecim.addRange(r);
        });
      }

      reject(err);
    }
  });
};

// Metni panoya güvenli biçimde kopyala
window.writeTextToClipboard = function(text) {
  var icerik = text == null ? '' : String(text);

  if (navigator.clipboard && window.isSecureContext) {
    return navigator.clipboard.writeText(icerik);
  }

  return new Promise(function(resolve, reject) {
    var tamamlandi = false;

    function temizle() {
      document.removeEventListener('copy', onCopy, true);
    }

    function onCopy(e) {
      try {
        if (e.clipboardData) {
          e.clipboardData.setData('text/plain', icerik);
          e.preventDefault();
          tamamlandi = true;
          temizle();
          resolve();
        }
      } catch (err) {
        temizle();
        reject(err);
      }
    }

    document.addEventListener('copy', onCopy, true);

    try {
      var basarili = document.execCommand('copy');

      if (tamamlandi) {
        return;
      }

      temizle();

      if (basarili) {
        window.copyWithHiddenTextarea(icerik).then(resolve).catch(reject);
      } else {
        window.copyWithHiddenTextarea(icerik).then(resolve).catch(reject);
      }
    } catch (err) {
      temizle();
      window.copyWithHiddenTextarea(icerik).then(resolve).catch(reject);
    }
  });
};

// Mesaj düğümünden okunabilir metni çıkar
window.extractMessageTextFromNode = function(node) {
  if (!node) return '';

  // Yalnız görünür kod içeren, kaynak/bağlantı ve gizli bölüm taşımayan
  // tamamlanmış mesajın özgün metnini kullan.
  const blok = node.hasAttribute?.('data-copy-b64') && node.querySelector('pre');
  if (blok && node.dataset?.streaming !== 'true' &&
      !node.querySelector('a, img, [hidden], .reasoning-block, .reasoning-panel-wrapper, .rp-live')) {
    const ham = window.decodeCopyBase64(node.getAttribute?.('data-copy-b64'));
    const kod = /^(`{3,}|~{3,})[\w.+-]*\r?\n([\s\S]*?)\r?\n\1\s*$/.exec(ham);
    if (kod && kod[2].replace(/\r\n/g, '\n') === blok.textContent.replace(/\n$/, '') &&
        !/session\/[^/]+\/dataobj\/|https?:|data:|javascript:/i.test(ham)) return ham;
  }

  var clone = node.cloneNode(true);

  clone.querySelectorAll(
    '.message-actions, .followup-suggestions-box, .tts-audio-player, .tts-audio-container, .image-actions, .image-watermark, .cc-generated-files, .cc-tool-warning, .reasoning-block, .reasoning-panel-wrapper, .rp-live'
  ).forEach(function(el) {
    el.remove();
  });


  clone.querySelectorAll('.code-container').forEach(function(codeContainer) {
    var codeText = '';
    var cmNode = codeContainer.querySelector('.CodeMirror');
    var textAreaNode = codeContainer.querySelector('textarea.codemirror-textarea');
    var plainCodeNode = codeContainer.querySelector('code');

    if (cmNode && cmNode.CodeMirror) {
      codeText = cmNode.CodeMirror.getValue();
    } else if (textAreaNode) {
      codeText = textAreaNode.value || textAreaNode.textContent || '';
    } else if (plainCodeNode) {
      codeText = plainCodeNode.textContent || '';
    } else {
      codeText = codeContainer.textContent || '';
    }

    var pre = document.createElement('pre');
    pre.textContent = codeText;
    codeContainer.parentNode.replaceChild(pre, codeContainer);
  });

  clone.querySelectorAll('input[type="checkbox"]').forEach(function(el) {
    el.replaceWith(document.createTextNode(el.checked ? '[x] ' : '[ ] '));
  });
  clone.querySelectorAll('del, s, strike').forEach(function(el) {
    el.prepend('~~');
    el.append('~~');
  });
  const ozelGorsel = /(?:^|\/)session\/[^/?#]+\/dataobj\//i;
  clone.querySelectorAll('img').forEach(function(img) {
    var alt = (img.getAttribute('alt') || '').trim();
    var src = (img.getAttribute('src') || '').trim();
    var guvenliSrc = src && !ozelGorsel.test(src) && !/[\r\n]/.test(src) && (
      /^https?:\/\//i.test(src) || /^(?:[\p{L}\p{N}_.-]|%(?:20|[89a-f][0-9a-f]))+\.[a-z0-9]+(?:[?#][^\s\\]*)?$/iu.test(src) ||
      (/^(\/|\.\.?\/|[A-Za-z0-9._-]+\/)/.test(src) && !/^\/\//.test(src) && !/^[a-z][a-z0-9+.-]*:/i.test(src))
    );
    var etiket = alt.replace(/[\\[\]]/g, '\\$&');
    var hedef = src.replace(/[()\\\s<>]/g, function(c) { return c === '(' ? '%28' : c === ')' ? '%29' : encodeURIComponent(c); });
    var metin = alt && guvenliSrc ? '![' + etiket + '](' + hedef + ')' : (alt || (guvenliSrc ? src : ''));
    img.replaceWith(document.createTextNode(metin));
  });
  clone.querySelectorAll('a[href]:not([aria-disabled="true"])').forEach(function(el) {
    var adres = (el.getAttribute('href') || '').trim();
    if (!adres || ozelGorsel.test(adres) || /[\r\n]/.test(adres)) return;
    var httpMi = /^https?:\/\//i.test(adres) && !!el.hostname;
    var mailtoMi = /^mailto:[^\s]+$/i.test(adres);
    var goreliMi = !/^[a-z][a-z0-9+.-]*:|^\/\/|[\\\x00-\x1f]/i.test(adres) &&
      /^(?:[/?#.]|[^:/?#\s]+(?:[/?#]|$))/.test(adres);
    if (!httpMi && !mailtoMi && !goreliMi) return;
    var etiket = el.textContent.trim();
    if (etiket === adres || (mailtoMi && etiket.toLowerCase() === adres.slice(7).toLowerCase())) return;
    if (httpMi) {
      try {
        if (new URL(etiket).href === el.href) return;
      } catch (e) { /* Bağlantı metni adres olmayabilir. */ }
    }
    el.append(' (' + adres + ')');
  });
  // Tarayıcının liste sayaçları ve iç içe girintiler textContent içinde yer almaz.
  clone.querySelectorAll('ol, ul').forEach(function(liste) {
    // Dış liste önce işlenir. Alt madde üst işaretin içerik sütununda başlar.
    var girinti = liste.parentElement?.closest('li')?._altGirinti || '';
    var satirlar = Array.from(liste.children).filter(function(el) { return el.tagName === 'LI'; });
    satirlar.forEach(function(satir) {
      while (satir.firstChild?.nodeType === 3 && !satir.firstChild.data.trim()) satir.firstChild.remove();
    });
    if (liste.tagName === 'OL') {
      var sira = liste.reversed && !liste.hasAttribute('start') ? satirlar.length : liste.start;
      satirlar.forEach(function(satir) {
        if (satir.hasAttribute('value')) sira = satir.value;
        var isaret = girinti + sira + '. ';
        satir._altGirinti = ' '.repeat(isaret.length);
        satir.prepend(isaret);
        sira += liste.reversed ? -1 : 1;
      });
    } else {
      satirlar.forEach(function(satir) {
        satir._altGirinti = girinti + '  ';
        satir.prepend(girinti + '- ');
      });
    }
    if (liste.parentElement && liste.parentElement.closest('li')) liste.prepend('\n');
  });
  clone.querySelectorAll('br').forEach(function(br) {
    const sonraki = br.nextSibling;
    if (sonraki?.nodeType === 3) sonraki.data = sonraki.data.replace(/^\r?\n/, '');
    br.replaceWith('\n' + (br.closest('li')?._altGirinti || ''));
  });
  clone.querySelectorAll('p, div, li, h1, h2, h3, h4, h5, h6').forEach(function(el) {
    // Alt listeler kendi girintisini taşır. Yalnız aynı maddenin devam paragrafını hizala.
    if (el.tagName === 'P' && el.previousElementSibling && el.parentElement._altGirinti) {
      el.before('\n' + el.parentElement._altGirinti);
    }
    el.appendChild(document.createTextNode('\n'));
  });
  clone.querySelectorAll('li pre, blockquote pre').forEach(function(kod) {
    const girinti = kod.closest('blockquote') ? '' : kod.closest('li')._altGirinti;
    kod.textContent = kod.textContent.replace(/^/gm, girinti + '    ');
    kod.before('\n');
    kod.after('\n');
  });
  clone.querySelectorAll('table').forEach(function(table) {
    table.textContent = Array.from(table.rows, function(row) {
      return Array.from(row.cells, function(cell) {
        if (cell.firstChild?.nodeType === 3) cell.firstChild.data = cell.firstChild.data.trimStart();
        if (cell.lastChild?.nodeType === 3) cell.lastChild.data = cell.lastChild.data.trimEnd();
        let metin = cell.textContent;
        // Yalnız tablo metninde formül başlangıcını etkisizleştir. İşaretli sayılar korunur.
        if (/^[\s\u0000-\u001f\u200b]*[=+@-]/.test(metin) &&
            !/^([+-]|-\d{1,3}(?:\.\d{3})+(?:,\d+)?|[+-](?:\d+(?:[.,]\d*)?|[.,]\d+)(?:[eE][+-]?\d+)?)$/.test(metin)) {
          metin = "'" + metin;
        }
        return /[\t\r\n"]/.test(metin) ? '"' + metin.replace(/"/g, '""') + '"' : metin;
       }).join('\t');
    }).join('\n');
    table.after('\n');
  });
  Array.from(clone.querySelectorAll('blockquote')).reverse().forEach(function(alinti) {
    const girinti = alinti.parentElement.closest('blockquote') ? '' : alinti.closest('li')?._altGirinti || '';
    const alintiMetni = alinti.textContent.replace(/^\n+|\n+$/g, '');
    alinti.replaceWith(document.createTextNode('\n' + alintiMetni.replace(/^/gm, girinti + '> ') + '\n'));
  });
  // Yalnız düzyazının paragraf aralarını daralt, kodun girintisine dokunma.
  var parcalar = [''];
  function oku(dugum) {
    if (dugum.nodeName === 'PRE' || dugum.nodeName === 'TABLE') {
      parcalar.push(dugum.textContent, dugum.nodeName === 'PRE' ? '\n' : '');
    } else if (dugum.nodeType === 3) {
      parcalar[parcalar.length - 1] += dugum.data;
    } else {
      dugum.childNodes.forEach(oku);
    }
  }
  oku(clone);
  parcalar[0] = parcalar[0].replace(/^[ \n]+/, '');
  var son = parcalar.length - 1;
  parcalar[son] = parcalar[son].replace(/[ \n]+$/, '');
  return parcalar.map(function(metin, i) {
    return i % 2 ? metin : metin.replace(/\r\n/g, '\n').replace(/\n{3,}/g, '\n\n');
  }).join('');
};

// Mesajı mesaj kimliğine göre kopyala
window.copyRenderedMessageById = function(messageId, btn) {
  var wrapper = document.getElementById('message_wrapper_' + messageId);
  var contentNode = wrapper ? wrapper.querySelector('.message-content') : document.getElementById(messageId);
  window.copyMessageContent(btn, window.extractMessageTextFromNode(contentNode));
};

// Mesaj içeriğini panoya kopyala
window.copyMessageContent = function(btn, content) {
  if (!content || !content.trim()) {
    if (window.showToast) showToast('Kopyalanacak içerik bulunamadı.', 'warning');
    return;
  }
  window.writeTextToClipboard(content).then(function() {
    if (window.showToast) showToast('İçerik panoya kopyalandı.', 'success');
    var icon = btn && btn.querySelector('i');
    if (!icon) return;
    if (!icon._kopyaZamani) icon._kopyaSinifi = icon.className;
    clearTimeout(icon._kopyaZamani);
    icon.className = 'fas fa-check';
    icon._kopyaZamani = setTimeout(function() {
      icon.className = icon._kopyaSinifi;
      icon._kopyaZamani = null;
    }, 2000);
  }).catch(function(err) {
    console.error('[COPY_MESSAGE] Kopyalama hatası:', err);
    if (window.showToast) showToast('Kopyalama başarısız oldu.', 'error');
  });
};

// Kod bloğunu panoya kopyala
window.copyCodeBlock = function(button) {
  const codeContainer = button.closest('.code-container');
  const codeContent = codeContainer.querySelector('.code-content code');
  
  if (codeContent) {
    const text = codeContent.textContent;
    window.writeTextToClipboard(text).then(function() {
      const icon = button.querySelector('i');
      icon.className = 'fas fa-check';
      if (window.showToast) showToast('Kod kopyalandı!', 'success');
      setTimeout(function() {
        icon.className = 'fas fa-copy';
      }, 2000);
    }).catch(function(err) {
      if (window.showToast) showToast('Kopyalama başarısız oldu.', 'error');
    });
  }
};