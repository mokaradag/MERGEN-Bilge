# Dosya Yolu: R/helpers_messaging.R
# Açıklama: Mesaj içeriklerini güvenli HTML'e dönüştüren, kod bloklarını
#            CodeMirror uyumlu bileşenler halinde hazırlayan ve kullanıcı/AI/
#            sistem mesaj balonlarını render eden yardımcı fonksiyonlar.

# Düşünen modellerin akıl yürütme metnini, yanıtın üstünde kapalı duran bir
# "Düşünce Akışı" satırı olarak çizer. Canlı akış aynı işaretlemeyi üretir
# (www/js/premium_reasoning.js); akış bitince ve geçmişten açılınca görünüm aynıdır.
build_reasoning_details_block <- function(reasoning_text,
                                          title = "Düşünce Akışı") {
  if (is.null(reasoning_text) || !nzchar(trimws(as.character(reasoning_text)[1]))) {
    return("")
  }

  text_utf8 <- trimws(enc2utf8(as.character(reasoning_text)[1]))
  escaped <- gsub("&", "&amp;", text_utf8, fixed = TRUE)
  escaped <- gsub("<", "&lt;", escaped, fixed = TRUE)
  escaped <- gsub(">", "&gt;", escaped, fixed = TRUE)

  paste0(
    '<details class="reasoning-block">',
      '<summary class="reasoning-summary">',
        '<span class="reasoning-summary-text">', title, '</span>',
        '<span class="reasoning-summary-caret" aria-hidden="true"></span>',
      '</summary>',
      '<div class="reasoning-archive-body">',
        '<div class="reasoning-archive-text">', escaped, '</div>',
      '</div>',
    '</details>'
  )
}

#' Yapay zekâ yanıtının başlığı: avatar, yazar adı ve ek bilgi
#'
#' Yanıt beklenirken de aynı başlık çizilir; yanıt gelince hiçbir şey kaymaz.
#'
#' @param detail Yazar adının yanında duran içerik (saat).
build_ai_message_header <- function(character_data, detail = NULL) {
  div(
    class = "message-header",
    # Karakter görseli; yoksa ya da yüklenemezse statik marka işareti.
    div(
      class = "ai-avatar",
      `aria-hidden` = "true",
      if (nzchar(character_data$avatar %||% "")) {
        tags$img(src = character_data$avatar, alt = "", onerror = "this.remove();")
      },
      if (exists("mb_brand_mark_svg", mode = "function")) {
        span(class = "ai-avatar-mark", mb_brand_mark_svg())
      }
    ),
    div(
      class = "message-info",
      div(
        class = "message-author",
        if (!is.null(character_data)) {
          span(character_data$display_name, class = "message-author-name")
        } else {
          tagList(span("MERGEN", class = "brand-text-primary"), span("Bilge"))
        }
      ),
      detail
    )
  )
}

#' Kod Bloğu İçin HTML Oluştur
#'
#' Sözdizimi vurgulamalı bir kod bloğu için; dil adı, kopyalama düğmesi
#' ve satır numaralarını içeren tam HTML yapısını üretir.
#'
#' @param code Biçimlendirilecek ham kod metni.
#' @param language Programlama dili anahtarı (örn. "r", "python").
#'                 "auto" ise dil otomatik olarak algılanır.
#' @return `htmltools::HTML` ile oluşturulmuş bir HTML nesnesi.

# --- Güvenli yedek: detect_code_content ---
# Fonksiyonun var olduğundan ve her zaman tek bir TRUE/FALSE döndürdüğünden emin olur
if (!exists("detect_code_content") || !is.function(detect_code_content)) {
  detect_code_content <- function(text) {
    if (is.null(text) || length(text) == 0) return(FALSE)
    # Çok hafif sezgisel kontrol; her zaman uzunluğu 1 olan mantıksal değer döndürür
    # (başka yerde gerçek bir algılayıcınız varsa ihtiyacınıza göre uyarlayın)
    any(grepl("```|^\\s*def\\s+|^\\s*function\\s*\\(|<-\\s*function\\s*\\(",
              paste(text, collapse = "\n")))
  }
}

create_code_block_html <- function(code, language = "auto") {
  block_id <- paste0("code_", floor(as.numeric(Sys.time()) * 1000), sample(100, 1))
  detected_lang <- if (language == "auto") detect_language(code) else tolower(language)
  
  raw_display_language <- LANG_MAP[[detected_lang]] %||% detected_lang
  display_language <- stringr::str_to_upper(raw_display_language, locale = "en")
  
  # Yeni yapı, CodeMirror tarafından zenginleştirilecek sade bir <textarea> kullanır.
  # 'data-lang' özniteliği JavaScript tarafında doğru dil modunu ayarlamak için kullanılır.
  HTML(sprintf(
    '<div class="code-container" id="%s">
       <div class="code-header">
         <span class="code-language">%s</span>
         <div class="code-header-actions">
           <button type="button" class="code-collapse-btn" onclick="toggleCodeCollapse(this)" title="Kodu daralt veya genişlet" aria-label="Kodu daralt veya genişlet">
             <i class="fas fa-chevron-up" aria-hidden="true"></i>
           </button>
           <button type="button" class="code-copy-btn" onclick="copyCodeFromCM(this)" title="Kodu kopyala">
             <i class="fas fa-copy" aria-hidden="true"></i><span class="code-btn-label">Kopyala</span>
           </button>
         </div>
       </div>
       <div class="code-collapse-info" onclick="expandCodeFromInfo(this)" style="display:none;">
         <span class="code-collapse-line-count"></span>
         <i class="code-collapse-icon fas fa-chevron-down"></i>
       </div>
       <textarea class="codemirror-textarea" data-lang="%s">%s</textarea>
     </div>',
    block_id,
    display_language,
    detected_lang,
    htmltools::htmlEscape(if (startsWith(code, "\n")) paste0("\n", code) else code)
  ))
}

# Geçmişteki tek satırlı gösterimde ayraçlar da ters bölü+n idi.
# Sınırları CommonMark belirler. Gerçek satırlı kodun içine dokunulmaz.
mb_mesaj_satirlari <- function(metin) {
  if (!grepl("\\n", metin, fixed = TRUE) || grepl("[\r\n]", metin)) return(metin)
  ayir <- r"((?<!\\)\\n)"
  if (!grepl("`|~~~|    |\t", metin)) return(gsub(ayir, "\n", metin, perl = TRUE))
  metin <- enc2utf8(metin)
  satir <- stringi::stri_split_regex(metin, ayir)[[1]]
  if (length(satir) == 1L) return(metin)
  koru <- rep(FALSE, length(satir) - 1L)
  birlestir <- function(tut) paste0(satir, c(ifelse(tut, "\\n", "\n"), ""), collapse = "")
  belge <- function(x) xml2::read_xml(commonmark::markdown_xml(x, sourcepos = TRUE), options = "NONET")
  # CommonMark sütunları UTF-8 baytlarıdır. Eski çitler tek satırda
  # satır içi kod gibi görünebilir. Onları açılmış belgede değerlendir.
  if (grepl("`", metin, fixed = TRUE)) {
    agac <- tryCatch(belge(metin), error = function(e) NULL)
    if (is.null(agac)) return(metin)
    kod <- xml2::xml_find_all(agac, "//*[local-name()='code']")
    konum <- stringi::stri_match_first_regex(xml2::xml_attr(kod, "sourcepos"), "^1:([0-9]+)-1:([0-9]+)$")
    bas <- as.integer(konum[, 2])
    bit <- as.integer(konum[, 3])
    acilis <- gregexpr("(?m)^ {0,3}\x60{3,}", gsub(ayir, " \n", metin, perl = TRUE),
                        perl = TRUE, useBytes = TRUE)[[1]]
    cit <- which(bas %in% (acilis + attr(acilis, "match.length")))
    ic <- setdiff(which(!is.na(bas)), cit)
    if (length(ic)) {
      yer <- head(cumsum(nchar(satir, type = "bytes") + 2L), -1L) - 1L
      koru <- findInterval(yer, bas[ic]) > findInterval(yer, bit[ic] + 1L)
    }
  }
  if (!grepl("```|~~~|    |\t", metin)) return(birlestir(koru))
  # Dize içindeki kaçış açılırsa girintili kodun devamı düzyazı sanılır.
  # Önce olası dizeleri koru, sonra yalnız CommonMark kod bloklarında tut.
  alinti <- r"{("(?:[^"\\\r]++|\\.)*+"|(?<![\p{L}\p{N}])(?:[a-zA-Z]{1,2})?'(?!\s)(?:[^'\\\r]++|\\.)*+')(*SKIP)(*F)|\n}"
  yer <- head(cumsum(nchar(satir) + 1L), -1L)
  # Bir alıntı iki ayrı kod bloğunu veya izleyen düzyazıyı birleştiremez.
  aday_metin <- paste(satir, collapse = "\n")
  citler <- grepl("^ {0,3}(\x60{3,}|~{3,})", satir)
  sinir <- which(head(citler, -1L) | tail(citler, -1L))
  if (length(sinir)) stringi::stri_sub_all(aday_metin, yer[sinir], length = 1L) <- "\r"
  dize <- !yer %in% gregexpr(alinti, aday_metin, perl = TRUE)[[1]]
  dize[sinir] <- FALSE
  if (!any(dize)) return(birlestir(koru))
  aday <- koru | dize
  agac <- tryCatch(belge(birlestir(aday)), error = function(e) NULL)
  if (is.null(agac)) return(metin)
  kod <- xml2::xml_find_all(agac, "//*[local-name()='code_block']")
  konum <- stringi::stri_match_first_regex(xml2::xml_attr(kod, "sourcepos"), "^([0-9]+):[0-9]+-([0-9]+):")
  bas <- as.integer(konum[, 2])
  bit <- as.integer(konum[, 3])
  satir_no <- 1L + cumsum(!aday)
  blokta <- findInterval(satir_no, bas) > findInterval(satir_no, bit + 1L)
  birlestir(koru | (dize & blokta))
}

# Bu oturumda sunulmayan analiz dosyası bağlantılarını açıklamayla değiştirir.
mb_suresi_dolan_ekler <- function(html, oturum_kodu, hazir_mi) {
  parcalar <- strsplit(html, "<a ", fixed = TRUE)[[1]]
  sonuc <- c(parcalar[1], paste0("<a ", parcalar[-1], recycle0 = TRUE))
  for (i in seq_along(parcalar)[-1]) {
    son <- regexpr("</a>", parcalar[i], fixed = TRUE)[1]
    acilis <- strsplit(parcalar[i], ">", fixed = TRUE)[[1]][1]
    adres <- strsplit(acilis, 'href="session/', fixed = TRUE)[[1]]
    if (son < 1L || length(adres) < 2L) next
    # Adres: session/<oturum>/dataobj/<anahtar>?...
    yol <- strsplit(strsplit(adres[2], "\"", fixed = TRUE)[[1]][1], "/", fixed = TRUE)[[1]]
    if (length(yol) < 3L || yol[2] != "dataobj" || !startsWith(yol[3], "pk_export_")) next
    anahtar <- strsplit(yol[3], "?", fixed = TRUE)[[1]][1]
    if (!identical(yol[1], oturum_kodu) || !hazir_mi(anahtar)) sonuc[i] <- paste0(
      "<em>Ek dosyanın süresi doldu. İndirmek için analizi yeniden çalıştırın.</em>", substring(parcalar[i], son + 4L))
  }
  paste(sonuc, collapse = "")
}

# R'nin cevabın SONUNA eklediği analiz künyesini gövdeden ayırır. Sınır, alt bilgi
# kurucusunun yazdığı sabit metindir; gövde aynı metni alıntılarsa SON geçiş alınır.
mb_analiz_kunyesi_ayir <- function(content) {
  parcalar <- strsplit(content, "\n\n---\n**Analiz Kaynağı", fixed = TRUE)[[1]]
  if (length(parcalar) < 2L) return(NULL)
  son <- length(parcalar)
  # Başlık satırı kurucunun yazdığı biçimdedir. Künye kod çiti, tek analizde boş satır taşımaz.
  satirlar <- strsplit(parcalar[son], "\n", fixed = TRUE)[[1]]
  derin <- identical(satirlar[1], " (Derin Analiz)**")
  if (length(satirlar) < 2L || !(derin || identical(satirlar[1], "**"))) return(NULL)
  sade <- trimws(satirlar[-1])
  if (!nzchar(sade[1]) || !startsWith(satirlar[2], sade[1]) || any(startsWith(sade, "```") | startsWith(sade, "~~~")) ||
      (!derin && !all(nzchar(sade)))) return(NULL)
  govde <- paste(parcalar[-son], collapse = "\n\n---\n**Analiz Kaynağı")
  if (exists("pk_compose_close_markdown", mode = "function") &&
      !identical(pk_compose_close_markdown(govde), govde)) return(NULL)
  list(
    govde = govde,
    kunye = paste0("**Analiz Kaynağı", parcalar[son])
  )
}

# Çit uzunluğu ve liste girintisi CommonMark'a aittir. Yalnız güvenli
# çıktının kod bloklarını düzenleyiciye dönüştür, çevresindeki yapıyı koru.
mb_kodlu_markdown <- function(content) {
  html <- render_safe_markdown_html(content, hardbreaks = TRUE, extensions = c("strikethrough", "table"))
  desen <- r"{<pre><code(?: class="language-[^"]*")?>[^<]*</code></pre>}"
  yer <- gregexpr(desen, html, perl = TRUE)
  bloklar <- regmatches(html, yer)[[1]]
  if (!length(bloklar)) return(list(html = html, has_code = FALSE))
  donustur <- function(blok) {
    agac <- tryCatch(xml2::read_xml(blok, options = "NONET"), error = function(e) NULL)
    if (is.null(agac)) return(blok)
    kod <- xml2::xml_find_first(agac, "//code")
    dil <- sub("^language-", "", xml2::xml_attr(kod, "class", default = "auto"))
    if (!grepl("^[A-Za-z][A-Za-z0-9+#._-]{0,19}$", dil)) dil <- "auto"
    as.character(create_code_block_html(sub("\n$", "", xml2::xml_text(kod)), dil))
  }
  regmatches(html, yer) <- list(vapply(bloklar, donustur, character(1), USE.NAMES = FALSE))
  list(html = html, has_code = TRUE)
}

parse_ai_response_robustly <- function(content) {
  mb_kodlu_markdown(mb_mesaj_satirlari(content))
}

#' Mesaj İçeriğini HTML'e Dönüştür
#'
#' Ana mesaj işleyicisidir.
#'
#' @param content Mesajın ham metin içeriği.
#' @param type "user" veya "ai" değerlerinden biri olan karakter dizisi.
#' @return Nihai HTML'i (`html`) ve kod varlığı bilgisini (`has_code`) içeren bir liste.
process_message_content <- function(content, type = "user") {
  # --- HATA AYIKLAMA KORUMASI + LOG ---
  if (!is.character(content) || length(content) == 0) {
    cat("[MSG_RENDER] content is length-0; substituting empty string. type=", type, "\n", sep = "")
    content <- ""
  } else if (length(content) > 1) {
    if (getOption("mergen.debug.verbose", FALSE)) {
      cat("[MSG_RENDER] content has length>", length(content), " taking first element.\n")
    }
    content <- content[1]
  } else {
    # length == 1
    if (getOption("mergen.debug.verbose", FALSE)) {
      cat("[MSG_RENDER] content len=1 ok. preview=\"", substr(as.character(content), 1, 120), "\"\n", sep = "")
    }
  }
  # --------------------------

  # Kod içindeki kaçış dizileri satır sonu değildir.
  content <- mb_mesaj_satirlari(content)

  # Yapay zekâ mesajının SONUNDAKİ Kaynakça işaretleyici bloğu ("[KAYNAK n] ...")
  # güvenli tıklanabilir kaynak HTML'ine yükseltilir. Blok markdown kaçışından
  # ÖNCE ayrılır; HTML yalnızca kaçışlı kanonik kurucudan üretilir, düzyazı ise
  # normal güvenli markdown yolundan geçer. Yardımcılar yüklü değilse (izole
  # test) blok düz metin olarak kalır. Kullanıcı mesajları asla yükseltilmez.
  if (type %in% c("ai", "assistant") &&
      exists("mergen_kaynakca_marker_split", mode = "function", inherits = TRUE) &&
      exists("mergen_kaynakca_marker_html", mode = "function", inherits = TRUE)) {
    kaynak_split <- tryCatch(mergen_kaynakca_marker_split(content), error = function(e) NULL)
    if (!is.null(kaynak_split) && length(kaynak_split$entries) > 0) {
      base_processed <- process_message_content(kaynak_split$prose, type)
      kaynak_html <- tryCatch(
        mergen_kaynakca_marker_html(kaynak_split$entries),
        error = function(e) ""
      )
      return(list(
        html = paste0(base_processed$html, kaynak_html),
        has_code = base_processed$has_code
      ))
    }
  }

  # Analiz kaynağı künyesi gövdeden ayrı, sessiz bir blokta gösterilir.
  if (type %in% c("ai", "assistant")) {
    kunye <- mb_analiz_kunyesi_ayir(content)
    if (!is.null(kunye)) {
      govde <- mb_kodlu_markdown(kunye$govde)
      return(list(
        html = paste0(govde$html, "<div class=\"analiz-kaynagi\">",
                      render_safe_markdown_html(kunye$kunye), "</div>"),
        has_code = govde$has_code
      ))
    }
  }

  # Kod algılanan kullanıcı mesajları için güvenli işleme
  has_user_code <- FALSE
	if (identical(type, "user")) {
	  dc <- try(detect_code_content(content), silent = TRUE)
	  if (!inherits(dc, "try-error") && length(dc) >= 1) {
		has_user_code <- isTRUE(dc[[1]])
	  }
	}
	if (has_user_code) {
	  # Metin ve kod kısımlarını ayırmayı dene (karma mesajlar için)
	  split_result <- tryCatch(split_text_and_code(content), error = function(e) NULL)
	  if (!is.null(split_result)) {
	    html_parts <- list()
		if (nchar(trimws(split_result$text_before)) > 0) {
		  html_parts <- append(html_parts,
			render_safe_markdown_html(split_result$text_before, hardbreaks = TRUE))
		}
		html_parts <- append(html_parts,
		  as.character(create_code_block_html(split_result$code)))
		if (nchar(trimws(split_result$text_after)) > 0) {
		  html_parts <- append(html_parts,
			render_safe_markdown_html(split_result$text_after, hardbreaks = TRUE))
		}
	    return(list(html = paste(html_parts, collapse = ""), has_code = TRUE))
	  }
	  # Tamamen kod ise mevcut davranışı koru
	  return(list(html = as.character(create_code_block_html(content)), has_code = TRUE))
	}
  
  mb_kodlu_markdown(content)
}

build_followup_container <- function(message_id, followups = NULL, pending = FALSE) {
  if (is.null(followups) || length(followups) == 0) {
    return(NULL)
  }

  classes <- c("followup-suggestions-box")
  if (isTRUE(pending)) {
    classes <- c(classes, "pending")
  }

  buttons <- lapply(seq_along(followups), function(idx) {
    question <- followups[[idx]] %||% ""
    if (!nzchar(question)) return(NULL)

    tags$button(
      type = "button",
      class = "followup-option",
      `data-question` = question,
      span(htmltools::htmlEscape(question)),
      tags$i(class = "fas fa-arrow-up-right-from-square")
    )
  })

  buttons <- Filter(Negate(is.null), buttons)
  if (!length(buttons)) {
    return(NULL)
  }

  div(
    id = paste0("followup_container_", message_id),
    class = paste(classes, collapse = " "),
    `data-has-items` = "true",
    div(
      class = "followup-suggestions-title",
      tags$i(class = "fas fa-lightbulb"),
      span("Önerilen Takip Soruları")
    ),
    div(class = "followup-suggestions-list", buttons)
  )
}

#' Mesaj balonları için saf UI oluşturucu; values$ erişimi yoktur.
#' liked_ids / disliked_ids değerlerini açıkça iletin.
render_message_bubble_ui <- function(msg, settings, is_last_user_message = FALSE,
                                     character_data = NULL,
                                     liked_ids = character(0), disliked_ids = character(0)) {

  is_streaming <- isTRUE(msg$is_streaming)

  # Oturum-yerel user_config varsa onu kullan, yoksa global'e düş (çoklu kullanıcı güvenliği)
  uc <- settings$user_config %||% user_config

  div(id = paste0("message_wrapper_", msg$id),
      class = if (identical(msg$type, "user")) {
        if (isTRUE(is_last_user_message)) "mergen-kullanici-istemi mergen-son-istem" else "mergen-kullanici-istemi"
      }, {

    if (msg$type == "user") {
      div(
        class = "message-bubble animate-fadeIn",
        div(
          class = "user-message",
          div(
            class = "message-header",
            # Küçük kullanıcı fotoğrafı; adres yoksa ya da görsel yüklenemezse
            # baş harfler görünür (boş src ile istek üretilmez).
            local({
              avatar_url <- if (exists("mb_sidebar_user_avatar_url", mode = "function")) {
                mb_sidebar_user_avatar_url(uc$userId)
              } else {
                ""
              }
              bas_harf <- if (exists("mb_sidebar_user_initials", mode = "function")) {
                mb_sidebar_user_initials(full_name = uc$name)
              } else {
                ""
              }
              div(
                class = "user-avatar",
                `aria-hidden` = "true",
                if (nzchar(avatar_url %||% "")) {
                  tags$img(src = avatar_url, alt = "", onerror = "this.remove();")
                },
                span(class = "user-avatar-initials", bas_harf)
              )
            }),
            div(
              class = "message-info",
              div(class = "message-author", uc$name),
              div(class = paste("message-time", if (isTRUE(settings$enable_timestamps)) "" else "hidden"), msg$timestamp)
            ),
            div(
              class = "message-actions",
              if (is_last_user_message && !is_streaming) {
                tags$button(
                  id = paste0("edit_user_", msg$id),
                  class = "btn btn-default message-action-btn", title = "Düzenle", `aria-label` = "Düzenle",
                  onclick = sprintf("Shiny.setInputValue('edit_message_request', '%s', {priority: 'event'})", msg$id),
                  tags$i(class = "far fa-pen-to-square", `aria-hidden` = "true")
                )
              },
              tags$button(
                id = paste0("copy_user_", msg$id),
                class = "btn btn-default message-action-btn", title = "Kopyala", `aria-label` = "Kopyala",
                onclick = sprintf("copyRenderedMessageById('%s', this)", msg$id),
                tags$i(class = "far fa-copy", `aria-hidden` = "true")
              )
            )
          ),
          div(
            class = "message-content",
            id = msg$id,
            `data-copy-b64` = jsonlite::base64_enc(
              charToRaw(enc2utf8(as.character(msg$content %||% "")[1]))
            ),
            HTML(msg$html_content)
          )
        )
      )

    } else if (msg$type %in% c("ai", "assistant")) {
      audio_block <- NULL
      if (!is.null(msg$audio_src) && nzchar(msg$audio_src)) {
        audio_block <- build_tts_audio_ui(msg$id, msg$audio_src, msg$audio_voice %||% NULL)
      }

      # Akış bitmişse saklanan düşünce metni yanıt gövdesinin hemen üstünde,
      # canlı akışın bıraktığı yerde ve biçimde çizilir.
      if (is.character(msg$html_content) && isTRUE(grepl("/dataobj/pk_export_", msg$html_content, fixed = TRUE))) {
        oturum <- shiny::getDefaultReactiveDomain()
        msg$html_content <- mb_suresi_dolan_ekler(msg$html_content, oturum$token, function(anahtar)
          isTRUE(tryCatch(oturum$downloads$get(anahtar)$data$available(), error = function(e) FALSE)))
      }
      reasoning_archive_html <- ""
      reasoning_text_for_archive <- msg$reasoning_content %||% msg$reasoning_trace %||% NULL
      if (!is_streaming &&
          !is.null(reasoning_text_for_archive) &&
          length(reasoning_text_for_archive) == 1 &&
          !is.na(reasoning_text_for_archive) &&
          nzchar(trimws(as.character(reasoning_text_for_archive)))) {
        reasoning_archive_html <- build_reasoning_details_block(reasoning_text_for_archive)
      }
	  
      div(
        class = "message-bubble animate-fadeIn",
        div(
          class = if(is_streaming) "ai-message streaming-message" else "ai-message",
          build_ai_message_header(
            character_data,
            div(class = paste("message-time", if (isTRUE(settings$enable_timestamps)) "" else "hidden"), msg$timestamp)
          ),
          if (nzchar(reasoning_archive_html)) HTML(reasoning_archive_html),
          div(
            class = "message-content",
            id = msg$id,
            `data-copy-b64` = jsonlite::base64_enc(
              charToRaw(enc2utf8(as.character(msg$content %||% "")[1]))
            ),
            `data-streaming` = if(is_streaming) "true" else "false",
            HTML(msg$html_content)
          ),
          if (!is.null(audio_block)) audio_block,
          build_followup_container(
            msg$id,
            msg$followups %||% NULL,
            pending = isTRUE(msg$is_streaming)
          ),
          div(
            class = "message-actions",
            # Tarayıcıdan geri yüklenen mesajın DB satırı yoktur: geri bildirim düğmesi çizilmez.
            if (!isTRUE(msg$tarayicidan_geri_yuklendi)) tags$button(
              id = paste0("like_", msg$id),
              class = paste(
                "btn btn-default message-action-btn like-btn",
                if (is_streaming) "streaming-hidden" else "",
                if (isTRUE(as.character(msg$db_id) %in% as.character(liked_ids))) "active liked" else ""
              ),
              title = "Beğen", `aria-label` = "Beğen",
              onclick = sprintf("Shiny.setInputValue('like_message', '%s', {priority: 'event'})", msg$id),
              tags$i(class = "far fa-thumbs-up", `aria-hidden` = "true")
            ),
            if (!isTRUE(msg$tarayicidan_geri_yuklendi)) tags$button(
              id = paste0("dislike_", msg$id),
              class = paste(
                "btn btn-default message-action-btn dislike-btn",
                if (is_streaming) "streaming-hidden" else "",
                if (isTRUE(as.character(msg$db_id) %in% as.character(disliked_ids))) "active disliked" else ""
              ),
              title = "Beğenme", `aria-label` = "Beğenme",
              onclick = sprintf("Shiny.setInputValue('dislike_message', '%s', {priority: 'event'})", msg$id),
              tags$i(class = "far fa-thumbs-down", `aria-hidden` = "true")
            ),
            tags$button(
              id = paste0("copy_ai_", msg$id),
              class = paste("btn btn-default message-action-btn", if(is_streaming) "streaming-hidden" else ""),
              title = "Kopyala", `aria-label` = "Kopyala",
              onclick = sprintf("copyRenderedMessageById('%s', this)", msg$id),
              tags$i(class = "far fa-copy", `aria-hidden` = "true")
            ),
            tags$button(
              id = paste0("regenerate_", msg$id),
              class = paste("btn btn-default message-action-btn mergen-alternatif-yanit",
                            if (is_streaming) "streaming-hidden" else ""),
              title = "Kayıtlı istem metninden alternatif yanıt oluştur (dosya ekleri kullanılmaz)",
              `aria-label` = "Kayıtlı istem metninden alternatif yanıt oluştur (dosya ekleri kullanılmaz)",
              onclick = sprintf("Shiny.setInputValue('regenerate_message', '%s', {priority: 'event'})", msg$id),
              tags$i(class = "fas fa-arrows-rotate", `aria-hidden` = "true")
            )
          )
        )
      )

    } else {
      # system
      div(
        class = "message-bubble animate-fadeIn",
        div(
          class = "system-message",
          div(
            style = "display: flex; align-items: center; justify-content: center; gap: 10px;",
            div(
              class = "message-content",
              id = msg$id,
              `data-copy-b64` = jsonlite::base64_enc(
                charToRaw(enc2utf8(as.character(msg$content %||% "")[1]))
              ),
              HTML(msg$html_content)
            ),
            tags$button(
              class = "message-action-btn",
              title = "Kopyala", `aria-label` = "Kopyala",
              tags$i(class = "far fa-copy", `aria-hidden` = "true"),
              onclick = sprintf("copyRenderedMessageById('%s', this)", msg$id)
            )
          ),
          div(class = paste("message-time", if (isTRUE(settings$enable_timestamps)) "" else "hidden"), msg$timestamp)
        )
      )
    }
  })
}