# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_policy.R
# Açıklama: Faz 5 (§5.2) — modelin BİLDİRDİĞİ eksiklerin (ifade edilemeyen
#           ihtiyaç, eksik bilgi, beyan edilmemiş yetenek) analizi durdurup
#           durdurmayacağına karar veren politika.
#
# BEYANIN YOKLUĞU, BİLGİNİN YOKLUĞUNUN KANITI DEĞİLDİR. Yetenek kayıt defteri
# gerçek kütüphanede kısmidir; model de bu yüzden hemen her soruda bir
# "karşılanamayan ihtiyaç" ya da "eksik bilgi" bildirir. Bunları koşulsuz ret
# saymak, doğru analiz yüksek güvenle bulunduğu hâlde HİÇBİR soruyu
# cevaplamamak demektir.
#
# KURAL: güven eşiği geçildiyse eksik yanıtta AÇIKÇA bildirilir ve analiz
# çalışır; eşik geçilmediyse kullanıcıya sorulur. Metadata tam küratörlendiğinde
# `MERGEN_PK_REQUIRE_CAPABILITY_MATCH=TRUE` koşulsuz ret kipini geri getirir.
# RLS, salt-okunur SQL ve satır tavanı bu politikadan ETKİLENMEZ.
#
# Dosya SAFTIR: Shiny/DB/LLM/ağ bağımlılığı yoktur, worker güvenlidir.
# ==============================================================================

#' Katı yetenek kipi etkin mi? (okunamazsa KATI sayılır)
pk_select_strict_capability <- function() {
  isTRUE(tryCatch(pk_capability_match_required(), error = function(e) TRUE))
}

# Seçim açıklamaları iki OKURA gider: adı "operator" olan girdi yalnızca günlüğe,
# adsız girdi cevabın kaynak bölümüne. Kimlik, eşik ve istem ayrıntısı kullanıcıya
# bir şey anlatmaz; kapsamı etkileyen her durumun sade karşılığı yine gösterilir.
.PK_SELECT_OPERATOR_TAG <- "operator"
PK_SELECT_MALFORMED_NOTE <- paste0(
  "Yapay zekâ servisi yanıt verdi ancak seçim sözleşmesine uymayan bir çıktı üretti."
)

PK_SELECT_UNVERIFIED_NOTE <- "Analizin, sorunuzdaki tüm ölçü ve kırılımları içerdiği doğrulanamadı."
PK_SELECT_FIT_NOTE <- "Bu analiz sorunuzla tam örtüşmeyebilir; sonucu buna göre değerlendirin."

#' Yalnızca günlüğe giden seçim açıklaması
pk_select_operator_note <- function(text) {
  metin <- as.character(text %||% character(0))
  stats::setNames(metin, rep(.PK_SELECT_OPERATOR_TAG, length(metin)))
}

#' Doğrulanamayan ölçü/kırılım: ayrıntı günlüğe, sade not cevaba
pk_select_unverified_note <- function(detail) {
  c(pk_select_operator_note(detail), PK_SELECT_UNVERIFIED_NOTE)
}

#' Soruyla örtüşmesi zayıf görünen analiz: ayrıntı günlüğe, sade not cevaba
pk_select_fit_note <- function(detail) {
  c(pk_select_operator_note(detail), PK_SELECT_FIT_NOTE)
}

#' Kullanıcıya gösterilecek açıklamalar
pk_select_user_notes <- function(disclosures) {
  metin <- as.character(disclosures %||% character(0))
  etiket <- names(disclosures) %||% rep("", length(metin))
  tut <- !is.na(metin) & nzchar(trimws(metin)) & !(etiket %in% .PK_SELECT_OPERATOR_TAG)
  metin <- unique(metin[tut])
  # Örtüşme notu doğrulanamayan ölçü notunu da kapsar; ikisi birden yazılmaz.
  if (PK_SELECT_FIT_NOTE %in% metin) metin <- setdiff(metin, PK_SELECT_UNVERIFIED_NOTE)
  metin
}

#' Bildirilen eksik analizi durdurmalı mı?
pk_select_need_blocks <- function(confidence, min_confidence) {
  if (pk_select_strict_capability()) return(TRUE)

  guven <- suppressWarnings(as.integer(confidence)[1])
  esik <- suppressWarnings(as.integer(min_confidence)[1])
  if (length(guven) != 1L || is.na(guven) || length(esik) != 1L || is.na(esik)) return(TRUE)
  guven < esik
}

#' Durdurmayan eksiklerin yanıtta gösterilecek açıklamaları
pk_select_need_notes <- function(requirements, missing_info = NA_character_) {
  notlar <- character(0)

  karsilanamayan <- pk_select_unsupported_needs(requirements)
  if (length(karsilanamayan)) {
    metin <- trimws(paste(karsilanamayan, collapse = ", "))
    if (endsWith(metin, ".")) metin <- substr(metin, 1L, nchar(metin) - 1L)
    notlar <- c(notlar, sprintf("Bu analizde yer almayabilir: %s.", metin))
  }

  eksik <- as.character(missing_info %||% NA_character_)[1]
  if (!is.na(eksik) && nzchar(trimws(eksik))) {
    notlar <- c(notlar, sprintf(
      "Sonucu daraltmak için şunu belirtebilirsiniz: %s", trimws(eksik)
    ))
  }
  notlar
}

#' Geçiş B kararının eksik politikası: durdur ya da açıkla
#'
#' @return `blocks` (mantıksal) ve durdurmuyorsa `notes`.
pk_select_need_policy <- function(pass_b, min_confidence) {
  engel <- pk_select_need_blocks(pass_b$confidence, min_confidence)
  list(
    blocks = engel,
    notes = if (engel) character(0) else {
      pk_select_need_notes(pass_b$requirements, pass_b$missing_info)
    }
  )
}

#' Kullanıcının AÇIKÇA seçtiği analiz için yetenek kapısı
#'
#' Teklifle saklanan gereksinimler yeniden doğrulanır. Kullanıcının kendi
#' seçimi yalnızca katı kipte ya da doğrulayıcı çalışamadığında reddedilir;
#' aksi hâlde ret, seçenek sunup seçileni geri çeviren bir çıkmaz olurdu.
#'
#' @return `decision` (ret kararı ya da `NULL`) ve `disclosures`.
pk_select_confirmed_gate <- function(query, query_id, requirements) {
  if (is.null(requirements)) return(list(decision = NULL, disclosures = character(0)))

  reddet <- function(status, mesaj, gerekce, aciklama = character(0)) {
    list(decision = .pk_select_decision(
      status, message_tr = mesaj, query_id = query_id, capability_status = status,
      selection_method = "user_confirmed", reason = gerekce, disclosures = aciklama
    ), disclosures = character(0))
  }

  # KAPALI BAŞARISIZLIK: doğrulayıcının yokluğu ya da çökmesi onay sayılmaz.
  dogrulanamadi <- list(asserted = TRUE, status = PK_SELECT_STATUS_VALIDATOR_ERROR)
  kontrol <- if (exists("pk_select_validate_requirements", mode = "function", inherits = TRUE)) {
    tryCatch(
      pk_select_validate_requirements(query, requirements),
      error = function(e) dogrulanamadi
    )
  } else {
    dogrulanamadi
  }

  kati <- pk_select_strict_capability()
  karsilanamayan <- pk_select_unsupported_needs(requirements)
  if (kati && length(karsilanamayan)) {
    return(reddet(
      PK_SELECT_STATUS_UNSUPPORTED_REQ,
      paste0(
        "Sorduğunuz bilgilerin bir kısmı mevcut analizlerde yok; yanlış bir ",
        "sonuç vermemek için analizi çalıştırmadım."
      ),
      "Onaylanan aday ifade edilemeyen ihtiyac kapisindan gecemedi.",
      sprintf("Karşılanamayan ihtiyaç: %s", paste(karsilanamayan, collapse = ", "))
    ))
  }

  sorunlu <- is.list(kontrol) && isTRUE(kontrol$asserted) && !identical(kontrol$status, "ok")
  if (sorunlu && (kati || identical(kontrol$status, PK_SELECT_STATUS_VALIDATOR_ERROR))) {
    return(reddet(
      kontrol$status,
      paste0(
        "Seçtiğiniz analiz bu sorunun gerektirdiği bilgileri içermiyor; bu ",
        "yüzden çalıştırmadım. Soruyu farklı biçimde yazabilirsiniz."
      ),
      "Onaylanan aday yetenek kapisindan gecemedi."
    ))
  }

  list(decision = NULL, disclosures = pk_select_need_notes(requirements))
}

#' Seçimden sonraki adımların cevaplayacağı soru
#'
#' Kullanıcı sunulan seçeneğe tıkladığında mesaj yalnızca analizin adıdır; takip
#' sorusunda ise önceki cevaba dayanır ("bunların bütçesi"). Filtre, özet ve cevap
#' adımları her iki durumda da kullanıcının ASIL, tam sorusuyla çalışır.
pk_select_effective_question <- function(selected_query, user_prompt) {
  if (!is.list(selected_query)) return(user_prompt)
  soru <- as.character(selected_query$pk_effective_question %||% "")[1]
  if (is.na(soru) || !nzchar(trimws(soru))) user_prompt else soru
}
