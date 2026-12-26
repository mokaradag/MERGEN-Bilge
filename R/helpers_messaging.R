# Dosya Yolu: R/helpers_messaging.R
# Açıklama: Mesaj içeriklerini güvenli HTML'e dönüştüren, kod bloklarını
#            CodeMirror uyumlu bileşenler halinde hazırlayan ve kullanıcı/AI/
#            sistem mesaj balonlarını render eden yardımcı fonksiyonlar.

# Düşünen modellerin akıl yürütme metnini, yanıt balonunun üstünde
# daraltılabilir bir "Düşünce Akışı" paneli olarak render eder.
# Mesaj DB'ye kaydedildiğinde panel de birlikte kalır; geçmişten
# açıldığında kullanıcı <details> denetimiyle açıp kapatabilir.
build_reasoning_details_block <- function(reasoning_text,
                                          title = "Düşünce Akışı") {
  if (is.null(reasoning_text) || !nzchar(trimws(as.character(reasoning_text)[1]))) {
    return("")
  }

  text_utf8 <- enc2utf8(as.character(reasoning_text)[1])
  escaped <- gsub("&", "&amp;", text_utf8, fixed = TRUE)
  escaped <- gsub("<", "&lt;", escaped, fixed = TRUE)
  escaped <- gsub(">", "&gt;", escaped, fixed = TRUE)

  char_count <- nchar(text_utf8)
  meta <- if (char_count > 0) {
    sprintf("<span class=\"reasoning-meta\">%d karakter</span>", char_count)
  } else {
    ""
  }

  paste0(
    '<details class="reasoning-block" data-role="reasoning-archive">',
      '<summary class="reasoning-summary">',
        '<span class="reasoning-summary-dot"></span>',
        '<span class="reasoning-summary-text">', title, '</span>',
        meta,
        '<span class="reasoning-summary-caret" aria-hidden="true">\u25BE</span>',
      '</summary>',
      '<div class="reasoning-archive-body">',
        '<pre class="reasoning-archive-text">', escaped, '</pre>',
      '</div>',
    '</details>'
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
    htmltools::htmlEscape(code) # Sadece ham kodu escape et
  ))
}

# Geçmişteki tek satırlı gösterimde ayraçlar da ters bölü+n idi.
# Sınırları CommonMark belirler. Gerçek satırlı kodun içine dokunulmaz.
mb_mesaj_satirlari <- function(metin) {
  if (!grepl("\\n", metin, fixed = TRUE)) return(metin)
  ayir <- r"((?<!\\)\\n)"
  if (!grepl("`|~~~", metin)) return(gsub(ayir, "\n", metin, perl = TRUE))
  desen <- paste0(ayir, "|\r\n?|\n")
  satir <- stringi::stri_split_regex(metin, desen)[[1]]
  son <- stringi::stri_extract_all_regex(metin, desen, omit_no_match = TRUE)[[1]]
  if (!length(son)) return(metin)

  belge <- commonmark::markdown_xml(paste(satir, collapse = "\n"), sourcepos = TRUE)
  agac <- tryCatch(xml2::read_xml(belge, options = "NONET"), error = function(e) NULL)
  if (is.null(agac)) return(metin)
  kod <- xml2::xml_find_all(agac, "//*[local-name()='code' or local-name()='code_block']")
  konum <- stringi::stri_match_first_regex(xml2::xml_attr(kod, "sourcepos"), "^([0-9]+):[0-9]+-([0-9]+):")
  bas <- as.integer(konum[, 2])
  bit <- as.integer(konum[, 3])
  tur <- xml2::xml_name(kod)
  ac <- son == "\\n"
  for (i in which(bit > bas)) {
    aralik <- bas[i]:(bit[i] - 1L)
    if (tur[i] == "code" || !all(ac[aralik])) {
      ac[aralik] <- FALSE
    } else {
      # Eski çitte tırnaklı metnin kaçışları saklanır. Kayıtta dil veya
      # serileştirme bilgisi yoksa diğer ayraçlar eski sözleşmeyi izler.
      govde <- paste(satir[(bas[i] + 1L):bit[i]], collapse = "\\n")
      alinti <- r"{("(?:[^"\\]++|\\.)*+"|'(?:[^'\\]++|\\.)*+')(*SKIP)(*F)|(?<!\\)\\n}"
      govde <- gsub(alinti, "\n", govde, perl = TRUE)
      satir[bas[i] + 1L] <- govde
      if (bit[i] > bas[i] + 1L) {
        kalan <- (bas[i] + 2L):bit[i]
        satir[kalan] <- son[kalan - 1L] <- ""
        ac[kalan - 1L] <- FALSE
      }
    }
  }
  son[ac] <- "\n"
  paste0(satir, c(son, ""), collapse = "")
}

#' AI Yanıtını Tek Kod Bloğuyla Dayanıklı Biçimde Ayrıştır
#'
#' Açıklayıcı metinle çevrelenmiş tek bir ana kod bloğu içermesi beklenen
#' AI yanıtları için özelleştirilmiş ayrıştırıcıdır.
#'
#' @param content AI yanıtından gelen ham metin içeriği.
#' @return Nihai HTML'i (`html`) ve kod varlığı bilgisini (`has_code`) içeren bir liste.
parse_ai_response_robustly <- function(content) {
  content <- mb_mesaj_satirlari(content)

  # İçeriğin altında gerçek kaynak URL'leri varsa bunları tıklanabilir hale getir
  content <- gsub("\\[1\\]:\\s*(https?://[^\\s]+)", '[1]: <a href="\\1" target="_blank">\\1</a>', content)
  content <- gsub("\\[2\\]:\\s*(https?://[^\\s]+)", '[2]: <a href="\\1" target="_blank">\\1</a>', content)
  content <- gsub("\\[3\\]:\\s*(https?://[^\\s]+)", '[3]: <a href="\\1" target="_blank">\\1</a>', content)
  content <- gsub("\\[4\\]:\\s*(https?://[^\\s]+)", '[4]: <a href="\\1" target="_blank">\\1</a>', content)
  content <- gsub("\\[5\\]:\\s*(https?://[^\\s]+)", '[5]: <a href="\\1" target="_blank">\\1</a>', content)
  content <- gsub("\\[6\\]:\\s*(https?://[^\\s]+)", '[6]: <a href="\\1" target="_blank">\\1</a>', content)

  # YENİ: Koruma - kod çitleri yoksa yalnızca markdown döndür
  fences <- stringr::str_locate_all(content, "```")[[1]]
  if (is.null(fences) || NROW(fences) < 2) {
    html_content <- render_safe_markdown_html(
      content,
      hardbreaks = TRUE,
      extensions = c("strikethrough", "table")
    )
    return(list(html = html_content, has_code = FALSE))
  }

  first_fence <- fences[1, ]
  last_fence  <- fences[NROW(fences), ]
  
  text_before <- substr(content, 1, first_fence[1] - 1)
  full_code_block <- substr(content, first_fence[1], last_fence[2])
  text_after <- substr(content, last_fence[2] + 1, nchar(content))
  
  lang_match <- stringr::str_match(full_code_block, "```(\\w*\\b)?\\n?")
  language <- if (!is.na(lang_match[1, 2]) && nchar(lang_match[1, 2]) > 0) lang_match[1, 2] else "auto"
  
  # `language` etiketsiz blokta "auto" olur; bu bir DİL ADI DEĞİLDİR. "```auto"
  # deseni eşleşmediği için açılış çiti kod içeriğinde kalıyor, kod bloğunun ilk
  # satırında ``` görünüyor ve kopyalanan kod bozuk oluyordu.
  cit_dili <- if (identical(language, "auto")) "" else language
  code_content <- stringr::str_remove(full_code_block, paste0("```", cit_dili, "\\n?"))
  code_content <- stringr::str_remove(code_content, "```$")
  
  html_parts <- list()
  if (nchar(trimws(text_before)) > 0) {
    html_parts <- append(html_parts, render_safe_markdown_html(
      text_before,
      hardbreaks = TRUE,
      extensions = c("strikethrough", "table")
    ))
  }
  html_parts <- append(html_parts, create_code_block_html(trimws(code_content), language))
  if (nchar(trimws(text_after)) > 0) {
    html_parts <- append(html_parts, render_safe_markdown_html(
      text_after,
      hardbreaks = TRUE,
      extensions = c("strikethrough", "table")
    ))
  }
  
  return(list(html = paste(html_parts, collapse = ""), has_code = TRUE))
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
  content <- trimws(content)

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
  
  # Üç ters tırnaklı kod bloklarını kontrol et
  if (!grepl("```", content, fixed = TRUE)) {
    # Kod bloğu yoksa ham HTML'i kaçırarak markdown'a dönüştür.
    html_content <- render_safe_markdown_html(
      content,
      hardbreaks = TRUE,
      extensions = c("strikethrough", "table")
    )
    return(list(html = html_content, has_code = FALSE))
  }
  
  # İçeriği kod bloklarına göre böl
  # Satır ortasındaki ters tırnaklar kodun parçasıdır.
  parts <- strsplit(content, "(?m)^ {0,3}```(?!`)", perl = TRUE)[[1]]
  html_parts <- list()
  has_code <- FALSE
  
  for (i in seq_along(parts)) {
    if (i %% 2 == 1) {
      # Metin bölümü (tek sayılı indeksler)
      if (nchar(trimws(parts[i])) > 0) {
        html_parts <- append(html_parts, render_safe_markdown_html(
          parts[i],
          hardbreaks = TRUE,
          extensions = c("strikethrough", "table")
        ))
      }
    } else {
      # Kod bölümü (çift sayılı indeksler)
      has_code <- TRUE
      # İlk satırdan dili çıkar
      lines <- strsplit(parts[i], "\n", fixed = TRUE)[[1]]
      # İlk satır yalnızca DİL ETİKETİ biçimindeyse dil sayılır. Eskiden boşluk
      # içermeyen her satır etiket kabul ediliyor ve etiketsiz kod bloğunun
      # ilk kod satırı (ör. "foo()") sessizce siliniyordu.
      language <- if (length(lines) > 1 &&
                      grepl("^[A-Za-z][A-Za-z0-9+#._-]{0,19}$", trimws(lines[1]), perl = TRUE)) {
        trimws(lines[1])
      } else {
        "auto"
      }
      
      # Kod içeriğini al (varsa dil satırını atla)
      code_content <- if (language != "auto" && length(lines) > 1) {
        paste(lines[-1], collapse = "\n")
      } else {
        parts[i]
      }
      
      if (nchar(trimws(code_content)) > 0) {
        html_parts <- append(html_parts, create_code_block_html(trimws(code_content), language))
      }
    }
  }
  
  return(list(html = paste(html_parts, collapse = ""), has_code = has_code))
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

      # Akış bitmişse ve akıl yürütme metni saklanmışsa, geçmişten açıldığında
      # veya kayıtlı sohbet cache'inden yeniden render edildiğinde yanıtın
      # başına daraltılabilir <details class="reasoning-block"> arşivi eklenir.
      # Aynı html_content içinde zaten mevcutsa çifte eklenmez.
      reasoning_archive_html <- ""
      reasoning_text_for_archive <- msg$reasoning_content %||% msg$reasoning_trace %||% NULL
      if (!is_streaming &&
          !is.null(reasoning_text_for_archive) &&
          length(reasoning_text_for_archive) == 1 &&
          !is.na(reasoning_text_for_archive) &&
          nzchar(trimws(as.character(reasoning_text_for_archive)))) {
        already_has_archive <- grepl(
          "class=\"reasoning-block\"",
          msg$html_content %||% "",
          fixed = TRUE
        )
        if (!already_has_archive && exists("build_reasoning_details_block", mode = "function")) {
          reasoning_archive_html <- build_reasoning_details_block(reasoning_text_for_archive)
        }
      }
	  
      div(
        class = "message-bubble animate-fadeIn",
        div(
          class = if(is_streaming) "ai-message streaming-message" else "ai-message",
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
              div(class = paste("message-time", if (isTRUE(settings$enable_timestamps)) "" else "hidden"), msg$timestamp)
            )
          ),
          div(
            class = "message-content",
            id = msg$id,
            `data-copy-b64` = jsonlite::base64_enc(
              charToRaw(enc2utf8(as.character(msg$content %||% "")[1]))
            ),
            `data-streaming` = if(is_streaming) "true" else "false",
            HTML(paste0(reasoning_archive_html, msg$html_content))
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