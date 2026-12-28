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

# Anahtarı yok sayan bir modelin düşünmesi için cevap bütçesine eklenen pay.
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
    body$max_tokens <- cevap_payi + .LLM_STRUCTURED_THINKING_RESERVE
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
  if (startsWith(metin, '"') || grepl("^(\\{|\\[|~~~|```)", metin)) return(metin)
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
llm_structured_answer_text <- function(response_content) {
  parcalar <- extract_llm_text_bundle(response_content)
  secim <- if (length(response_content$choices)) response_content$choices[[1]]
  bitis <- secim$finish_reason %||% response_content$finish_reason
  if (!is.null(bitis) && !identical(bitis, "stop")) return("")
  icerik <- parcalar$content
  if (!nzchar(trimws(icerik)) && is.character(response_content$text)) icerik <- response_content$text
  cevap <- llm_structured_strip_thinking(icerik)
  if (nzchar(cevap)) return(cevap)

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
  alan <- "(?:enable_thinking|chat_template_kwargs)"
  red <- "(?:extra_forbidden|extra inputs are not permitted|unknown|unrecognized|unsupported|not supported|unexpected|not permitted)"
  grepl(paste0("(?i)", alan, ".{0,100}", red, "|", red, ".{0,100}", alan), error, perl = TRUE)
}
