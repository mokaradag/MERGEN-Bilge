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
.LLM_THINKING_BOUNDARIES <- 8L  # denenecek en çok kapanış etiketi
.LLM_FINISH_REASONS <- c("stop", "length", "tool_calls", "content_filter")
.LLM_FINISH_NO_ANSWER <- c("content_filter", "tool_calls", "function_call")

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

# Eklenen pay işletmenin genel çıktı sınırını aşmaz. Çağıranın kendi bütçesi kısılmaz.
.llm_genel_sinirla <- function(pay) {
  ust <- suppressWarnings(as.integer(Sys.getenv("MERGEN_MAX_OUTPUT_TOKENS", "")))
  if (isTRUE(ust >= 256L)) min(pay, ust) else pay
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
    body$max_tokens <- max(cevap_payi, .llm_genel_sinirla(.LLM_STRUCTURED_THINKING_RESERVE))
  }
  body
}

#' Reddedilen istekten sonra gönderilecek gövde (anahtar yoksa `NULL`)
#'
#' @param answer_tokens Çağıranın istediği cevap bütçesi. Anahtar kalkınca model
#'   düşünür; cevap bütçesi büyükse düşünme payı üstüne eklenir.
llm_structured_body_without_switch <- function(body, answer_tokens = NULL) {
  sablon <- body$chat_template_kwargs
  if (!is.list(sablon) || is.null(sablon$enable_thinking)) return(NULL)

  sablon$enable_thinking <- NULL
  body$chat_template_kwargs <- if (length(sablon)) sablon else NULL
  cevap_payi <- suppressWarnings(as.integer(answer_tokens %||% NA)[1])
  if (isTRUE(cevap_payi > .LLM_STRUCTURED_THINKING_RESERVE %/% 2L) && length(body$max_tokens)) {
    body$max_tokens <- max(body$max_tokens, .llm_genel_sinirla(cevap_payi + .LLM_STRUCTURED_THINKING_RESERVE))
  }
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
  if (.llm_structured_complete(metin) || (startsWith(metin, "\"") && jsonlite::validate(metin))) return(metin)
  acilis <- .LLM_THINKING_TAGS[startsWith(metin, paste0("<", .LLM_THINKING_TAGS, ">"))]
  son <- paste0("</", if (length(acilis)) acilis[1] else .LLM_THINKING_TAGS, ">")
  yer <- do.call(rbind, stringi::stri_locate_all_fixed(metin, son))[, 2L]
  bitisler <- utils::head(sort(yer) + 1L, .LLM_THINKING_BOUNDARIES)
  if (!length(bitisler)) return(if (length(acilis)) "" else metin)
  # Düşünme metni kapanış etiketi örneği içerebilir. Devamı tam JSON olan ilk sınır seçilir.
  for (i in bitisler) {
    kalan <- trimws(substring(metin, i))
    if (.llm_structured_complete(kalan)) return(kalan)
  }
  trimws(substring(metin, bitisler[1]))
}

# Tek parça JSON nesnesi/dizisi ya da onu saran kod bloğu mu?
.llm_structured_complete <- function(x) {
  .llm_structured_json(x) || !is.null(.llm_structured_fence_body(x))
}

# Düşünme düğümlerini her düzeyde eler; geriye metin kalmazsa `NULL` döner.
.llm_without_thinking <- function(node) {
  if (!is.list(node)) return(node)
  if (is.null(names(node))) {
    kalan <- Filter(Negate(is.null), lapply(node, .llm_without_thinking))
    return(if (length(kalan)) kalan)
  }
  if (isTRUE(node$type %in% c("reasoning", "thinking", "reasoning_content"))) return(NULL)
  .llm_without_thinking(node[["text"]]) %||% .llm_without_thinking(node[["content"]])
}

#' Yapılandırılmış yanıtın GERÇEK cevap metni
#'
#' @return Cevap metni; cevap yoksa boş dize.
llm_structured_answer_text <- function(response_content, allow_reasoning_fallback = TRUE) {
  parcalar <- extract_llm_text_bundle(response_content)
  if (!is.list(response_content)) return(llm_structured_strip_thinking(parcalar$content))
  secim <- if (length(response_content$choices)) response_content$choices[[1]]
  if (!is.list(secim)) secim <- NULL
  bitis <- as.character(secim$finish_reason %||% response_content$finish_reason %||% "stop")[1]
  bitis <- stringi::stri_trans_tolower(if (is.na(bitis)) "stop" else bitis, locale = "en")
  # Yalnız cevap taşımayan nedenler reddedilir. Uç noktaya özgü diğer adlarda
  # karar, içeriğin tam JSON olmasına bağlıdır.
  if (bitis %in% .LLM_FINISH_NO_ANSWER) return("")
  cevap <- ""
  dolu <- FALSE
  for (dugum in list(secim$message$content, secim$delta$content, secim$delta$text, secim$text,
                     response_content$text, response_content$content, response_content$message$content)) {
    # Yalnız düşünme taşıyan alan, sonraki alandaki gerçek cevabı gizlemez.
    icerik <- normalize_llm_text_node(.llm_without_thinking(dugum))
    dolu <- dolu || nzchar(trimws(icerik))
    cevap <- llm_structured_strip_thinking(icerik)
    if (nzchar(cevap)) break
  }
  if (nzchar(cevap)) {
    tam <- .llm_structured_complete(cevap)
    if (bitis != "stop" && !tam) return("")
    # Çağıranlar yalnız ters tırnaklı çiti tanır; doğrulanan tildeli çit burada kalkar.
    return(if (tam && startsWith(cevap, "~~~")) .llm_structured_fence_body(cevap) else cevap)
  }
  if (dolu || !isTRUE(allow_reasoning_fallback)) return("")

  dusunme <- llm_structured_strip_thinking(parcalar$reasoning)
  dusunme <- .llm_structured_fence_body(dusunme) %||% dusunme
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

# Uç nokta gönderdiğimiz anahtarı hata iletisinde anıyorsa istek anahtarsız BİR kez
# yinelenir. İletinin sözcükleri yorumlanmaz: uç noktalar aynı reddi farklı yazar,
# gereksiz yineleme ise yalnızca aynı hatayı döndürür.
llm_structured_switch_rejected <- function(error) {
  is.character(error) && length(error) == 1L && !is.na(error) &&
    any(stringi::stri_detect_fixed(error, c("chat_template_kwargs", "enable_thinking"), case_insensitive = TRUE))
}

# Tek kod çitine sarılmış geçerli JSON'un içi; öyle değilse `NULL`.
.llm_structured_fence_body <- function(x) {
  cit <- substr(x, 1L, 3L)
  if (!cit %in% c("~~~", "```") || nchar(x) < 7L || !endsWith(x, cit)) return(NULL)
  ic <- trimws(substr(x, 4L, nchar(x) - 3L))
  if (startsWith(ic, "json")) ic <- trimws(substring(ic, 5L))
  if (.llm_structured_json(ic)) ic
}

.llm_structured_json <- function(x) {
  (startsWith(x, "{") || startsWith(x, "[")) && isTRUE(jsonlite::validate(x))
}
