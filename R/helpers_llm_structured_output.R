# ==============================================================================
# Dosya Yolu: R/helpers_llm_structured_output.R
# Açıklama: Yapılandırılmış (yalnızca JSON) çıktı bekleyen non-streaming LLM
#           çağrılarının istek ve yanıt ilkeleri.
#
# NEDEN: Düşünen modeller `max_tokens` bütçesini ÖNCE düşünme metnine harcar.
# 200-500 belirteçlik bir JSON bütçesi düşünme sırasında tükenir, yanıt
# `finish_reason = length` ile kesilir ve içerik ya boş kalır ya da yarım
# düşünme metni olur. Çağıran bunu "sözleşmeye uymayan çıktı" sayar; bu yüzden
# her soru aynı ret cevabını alırdı.
#
# İLKELER:
#   * düşünme bu çağrılarda KAPATILIR; anahtarı tanımayan uç nokta 400/422
#     dönerse istek anahtarsız BİR kez yinelenir (bkz. `call_local_llm()`),
#   * anahtarı yok sayan modeller için cevap bütçesine düşünme payı EKLENİR,
#   * düşünme metni hiçbir zaman cevap yerine geçmez; tek istisna, uç noktanın
#     cevabın tamamını yanlış alana yazdığı tek parça JSON nesnesidir.
#
# Dosya SAFTIR: Shiny/DB/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

# Anahtarı yok sayan bir modelin düşünmesi için yanıt dahil ayrılan bütçe.
.LLM_STRUCTURED_THINKING_RESERVE <- 4096L

# Sohbet şablonlarının düşünme etiketi ve günlüğe yazılabilen bitiş nedenleri
# (protokol sabitleri; eşleşme birebirdir).
.LLM_THINKING_TAGS <- c("think", "thinking")
.LLM_FINISH_REASONS <- c("stop", "length", "tool_calls", "content_filter")

#' Model bu çağrıda düşünebilir mi?
#'
#' Yetenek tablosunda OLMAYAN model de düşünebilir sayılır: `FILTER_MODEL`
#' ortam değişkeni tabloya eklenmemiş bir modeli gösterebilir.
llm_structured_may_think <- function(model_id, config = api_config) {
  kimlik <- as.character(model_id %||% "")[1]
  if (is.na(kimlik) || !nzchar(kimlik)) return(FALSE)
  if (!kimlik %in% names(config$local_model_capabilities)) return(TRUE)
  is_thinking_model(kimlik, config)
}

#' İstek gövdesini yapılandırılmış çıktıya uyarla
#'
#' Düşünmeyen modelin gövdesi DEĞİŞMEZ.
llm_structured_request_body <- function(body, thinking = FALSE) {
  if (!isTRUE(thinking)) return(body)

  sablon <- body$chat_template_kwargs
  if (!is.list(sablon)) sablon <- list()
  sablon$enable_thinking <- FALSE
  body$chat_template_kwargs <- sablon

  cevap_payi <- suppressWarnings(as.integer(body$max_tokens)[1])
  if (length(cevap_payi) == 1L && !is.na(cevap_payi)) {
    # Düşünme payı küçük istekleri mevcut 4096 sınırının üzerine çıkarmasın.
    body$max_tokens <- max(cevap_payi, .LLM_STRUCTURED_THINKING_RESERVE)
  }
  body
}

#' Reddedilen istekten sonra gönderilecek gövde (anahtar yoksa `NULL`)
llm_structured_body_without_switch <- function(body) {
  sablon <- body$chat_template_kwargs
  if (!is.list(sablon) || is.null(sablon$enable_thinking)) return(NULL)

  sablon$enable_thinking <- NULL
  body$chat_template_kwargs <- if (length(sablon)) sablon else NULL
  body
}

#' Metindeki düşünme bloğunu soy
#'
#' Bazı sohbet şablonları açılış etiketini isteme koyar; yanıt o durumda
#' yalnızca kapanış etiketi taşır. Kapanmamış blok bütçe düşünürken bitti
#' demektir: ortada cevap yoktur.
llm_structured_strip_thinking <- function(text) {
  metin <- as.character(text %||% "")[1]
  if (is.na(metin)) return("")
  metin <- trimws(metin)
  # İlk gerçek kapanıştan sonraki JSON içindeki etiketler veridir.
  if (.llm_structured_fenced(metin) || (grepl('^[{"\\[]', metin) && jsonlite::validate(metin))) return(metin)
  for (etiket in .LLM_THINKING_TAGS) {
    if (!startsWith(metin, paste0("<", etiket, ">"))) next
    son <- paste0("</", etiket, ">")
    i <- regexpr(son, metin, fixed = TRUE)[1]
    if (i < 0L) return("")
    return(trimws(substring(metin, i + nchar(son))))
  }
  trimws(sub("(?s)^.*?</think(?:ing)?>", "", metin, perl = TRUE))
}

#' Yapılandırılmış yanıtın GERÇEK cevap metni
#'
#' @return Cevap metni; cevap yoksa boş dize.
llm_structured_answer_text <- function(response_content, allow_reasoning_fallback = TRUE) {
  parcalar <- extract_llm_text_bundle(response_content)
  if (!is.list(response_content)) return(llm_structured_strip_thinking(parcalar$content))
  secim <- if (length(response_content$choices)) response_content$choices[[1]]
  if (!is.list(secim)) secim <- NULL
  bitis <- secim$finish_reason %||% response_content$finish_reason
  if (!is.null(bitis) && !identical(bitis, "stop") && !identical(bitis, "length")) return("")
  icerik <- ""
  for (dugum in list(secim$message$content, secim$delta$content, secim$delta$text, secim$text,
                     response_content$text, response_content$content, response_content$message$content)) {
    if (is.list(dugum)) {
      parca <- if (is.null(names(dugum))) dugum else list(dugum)
      dugum <- Filter(function(x) !is.list(x) ||
        (!isTRUE(x$type %in% c("reasoning", "thinking", "reasoning_content")) &&
         (!is.null(x$text) || !is.null(x$content))), parca)
    }
    icerik <- normalize_llm_text_node(dugum)
    if (nzchar(trimws(icerik))) break
  }
  cevap <- llm_structured_strip_thinking(icerik)
  if (nzchar(cevap)) {
    if (!identical(bitis, "length") || .llm_structured_fenced(cevap) ||
        (grepl("^[{\\[]", cevap) && jsonlite::validate(cevap))) return(cevap)
    return("")
  }
  if (!isTRUE(allow_reasoning_fallback)) return("")

  if (nzchar(trimws(icerik))) return("")
  dusunme <- llm_structured_strip_thinking(parcalar$reasoning)
  if (!startsWith(dusunme, "{") || !endsWith(dusunme, "}")) return("")
  if (isTRUE(jsonlite::validate(dusunme))) dusunme else ""
}

#' Tanılama satırı: içerik YAZILMAZ, yalnızca uzunluklar ve bitiş nedeni
llm_structured_log_line <- function(response_content, answer, switch_dropped = FALSE) {
  secim <- if (is.list(response_content) && length(response_content$choices)) {
    response_content$choices[[1]]
  } else {
    NULL
  }
  bitis <- if (is.list(secim)) as.character(secim$finish_reason %||% "-")[1] else "-"
  if (!bitis %in% c("-", .LLM_FINISH_REASONS)) bitis <- "other"
  parcalar <- extract_llm_text_bundle(response_content)

  sprintf(
    "[LLM STRUCTURED] finish=%s answer_chars=%d content_chars=%d reasoning_chars=%d switch_dropped=%s",
    bitis,
    nchar(answer), nchar(parcalar$content), nchar(parcalar$reasoning),
    if (isTRUE(switch_dropped)) "true" else "false"
  )
}

# Yalnızca sözleşmedeki anahtarı açıkça reddeden tanı yeniden denenebilir.
llm_structured_switch_rejected <- function(error) {
  if (!is.character(error) || length(error) != 1L || is.na(error)) return(FALSE)
  katla <- function(x) chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", x)
  tani <- tryCatch(jsonlite::parse_json(error), error = function(e) NULL)
  alanlar <- c("chat_template_kwargs", "enable_thinking")
  if (is.list(tani)) {
    if (is.list(tani$detail) && length(tani$detail)) {
      return(all(vapply(tani$detail, function(d) {
        if (!is.list(d) || !(isTRUE(d$type %in% c("extra_forbidden", "value_error.extra")) ||
            (is.null(d$type) && identical(d$msg, "Extra inputs are not permitted")))) return(FALSE)
        yol <- unlist(d$loc, use.names = FALSE)
        if (identical(yol[1], "body")) yol <- yol[-1]
        identical(yol, alanlar) || (length(yol) == 1L && yol %in% alanlar)
      }, logical(1))))
    }
    hata <- tani$error %||% tani
    if (is.list(hata) && !is.null(hata$param) &&
        !isTRUE(hata$param %in% c(alanlar, "chat_template_kwargs.enable_thinking"))) return(FALSE)
    error <- if (is.list(hata)) hata$message %||% hata$detail else hata
    if (!is.character(error) || length(error) != 1L) return(FALSE)
    if (is.list(hata) && !is.null(hata$param) &&
        grepl("^(extra_forbidden|extra inputs are not permitted|unsupported|unknown (field|parameter))\\.?$", katla(error)))
      return(TRUE)
  }
  alan <- "[\u0027\" ]*(?<!\\.)\\b(?:chat_template_kwargs(?:\\.enable_thinking)?|enable_thinking)\\b(?!\\.[[:alnum:]_])[\u0027\" ]*"
  red <- "(?:unknown|unrecognized|unsupported|unexpected|extra_forbidden|not supported|not permitted|extra inputs are not permitted)"
  grepl(paste0(red, "(?:\\s+(?:keyword|argument|field|parameter|key))*\\s*:?\\s*", alan,
               "|", alan, "\\s*(?:is\\s+)?", red), katla(error), perl = TRUE)
}

.llm_structured_fenced <- function(x) {
  if (!grepl("^(~~~|```)", x)) return(FALSE)
  m <- regmatches(x, regexec("(?s)^(~~~|```)(?:json)?\\s*([\\[{].*[\\]}])\\s*\\1$", x, perl = TRUE))[[1]]
  length(m) == 3L && isTRUE(jsonlite::validate(m[3]))
}
