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

#' Yalnızca günlüğe giden seçim açıklaması
pk_select_operator_note <- function(text) {
  metin <- as.character(text %||% character(0))
  stats::setNames(metin, rep(.PK_SELECT_OPERATOR_TAG, length(metin)))
}

#' Doğrulanamayan ölçü/kırılım: ayrıntı günlüğe, sade not cevaba
pk_select_unverified_note <- function(detail, missing = character(), requirements = list()) {
  # Yalnız doğrulayıcının eksik bulduğu alan türlerini göster. Kimlikler iç tanıdır.
  turler <- c(measures = "ölçü", dimensions = "boyut", dates = "tarih", group_by = "kırılım")
  eksik <- turler[vapply(names(turler), function(ad) {
    any(requirements[[ad]] %in% missing)
  }, logical(1))]
  if (any(startsWith(missing, "entity:"), na.rm = TRUE)) eksik <- c(eksik, "varlık")
  c(pk_select_operator_note(detail), PK_SELECT_UNVERIFIED_NOTE,
    if (length(eksik)) paste("Doğrulanamayan alan türleri:", paste(eksik, collapse = ", ")))
}

#' Kullanıcıya gösterilecek açıklamalar
pk_select_user_notes <- function(disclosures) {
  metin <- as.character(disclosures %||% character(0))
  etiket <- names(disclosures) %||% rep("", length(metin))
  tut <- !is.na(metin) & nzchar(trimws(metin)) & !(etiket %in% .PK_SELECT_OPERATOR_TAG)
  unique(metin[tut])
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

# Kayıt defterinde olmayan kimlik sorgu hakkında kanıt değildir. Kalan iddialar
# kapıdan yine geçer. Doğrulanabilir iddia kalmıyorsa hiçbir şey düşürülmez;
# `keep_last = FALSE` tanımsız kimliği o durumda da düşürür.
.pk_select_known_claims <- function(pass_b, library_index, capability_ids = NULL, keep_last = TRUE) {
  ayni <- list(requirements = pass_b$requirements, unknown = character(0))
  kimlik <- as.character(pass_b$id %||% "")[1]
  if (!length(capability_ids %||% pk_select_capability_ids(NULL)) || !kimlik %in% names(library_index)) return(ayni)
  bilinmeyen <- tryCatch(pk_select_validate_requirements(library_index[[kimlik]], pass_b$requirements,
                                                         capability_ids)$unknown, error = function(e) NULL)
  temiz <- pk_select_drop_unknown_requirements(pass_b$requirements, bilinmeyen)
  if (is.null(temiz) || (keep_last && pk_select_requirements_empty(temiz))) return(ayni)
  list(requirements = temiz, unknown = bilinmeyen)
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
  if (sorunlu && (kati || kontrol$status %in% c(PK_SELECT_STATUS_VALIDATOR_ERROR, "unknown_capability"))) {
    return(reddet(
      kontrol$status,
      paste0(
        "Seçtiğiniz analiz bu sorunun gerektirdiği bilgileri içermiyor; bu ",
        "yüzden çalıştırmadım. Soruyu farklı biçimde yazabilirsiniz."
      ),
      "Onaylanan aday yetenek kapisindan gecemedi."
    ))
  }

  list(decision = NULL, status = kontrol$status, disclosures = c(pk_select_need_notes(requirements),
    if (sorunlu) pk_select_unverified_note(paste(kontrol$missing, collapse = ", "),
                                         kontrol$missing, requirements)))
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

# Düğme yalnızca son mesajdaki ve hâlâ bekleyen teklifi onaylayabilir.
pk_teklif_gecerli <- function(session, mesajlar, kimlik, metin, sira = NULL) {
  if (!is.character(kimlik) || length(kimlik) != 1L || !length(mesajlar) ||
      !identical(as.character(mesajlar[[length(mesajlar)]]$id), kimlik)) return(FALSE)
  durum <- .pk_select_state_read(session)
  for (k in names(durum)) {
    if (identical(durum[[k]]$offer_message, kimlik)) {
      onceki <- durum[[k]]$history_signatures
      if (length(onceki)) {
        son <- length(mesajlar) - 1L
        while (son > 0L && identical(.pk_select_turn_role(mesajlar[[son]]), "assistant")) son <- son - 1L
        gecmis <- mesajlar[seq_len(son)]
        if (exists("mergen_prepare_context_messages", mode = "function"))
          gecmis <- mergen_prepare_context_messages(gecmis)
        # Gönderim yolu dosya sayısı iletisini imzalamaz, burada da sayılmaz.
        gecmis <- Filter(function(m) is.null(m$content) ||
          !any(grepl("[ Toplam Dosya Sayısı:", m$content, fixed = TRUE)), gecmis)
        pencere <- .pk_select_history_signatures(utils::tail(gecmis, length(onceki)))
        # Kimliksiz ilk soruda tek imza vardır ve pencere aynı uzunluğa kırpılmıştır.
        ilk <- length(onceki) == 1L && startsWith(onceki, "user|") && identical(onceki, pencere)
        if (!ilk && !.pk_select_history_overlap(onceki, pencere)) return(FALSE)
      }
      if (!is.character(metin) || length(metin) != 1L || is.na(metin)) return(FALSE)
      if (is.null(sira)) return(!is.na(pk_select_resolve_user_choice(session, metin, k)))
      teklif <- durum[[k]]$offer
      if (!is.character(sira) || length(sira) != 1L || !sira %in% as.character(seq_along(teklif))) return(FALSE)
      aday <- teklif[[as.integer(sira)]]
      return(identical(stringi::stri_trans_nfc(aday$name), stringi::stri_trans_nfc(metin)) && identical(pk_select_resolve_user_choice(session, sira, k), aday$id))
    }
  }
  FALSE
}
