# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_apply.R
# Açıklama: Faz 5 (§5.2) — iki geçişli seçim hattının çalışma zamanına bağlanması.
#
# MOTOR SINIRI: v2 yolu yalnızca MERGEN_PK_ENGINE=v2 iken çalışır; iç hata v1'e
# sessizce düşmez. Derin-analiz çoklu seçim ve recall tohumu odaklı helper'lara
# ayrılmıştır; bu dosya seçim kararını uygulama/telemetri sınırında tutar.
# ==============================================================================

# V1 SEÇİCİSİ MANİFEST TARAFINDAN YÜKLENİR; BURADA DİNAMİK `source()` YOKTUR.
#
# Bu dosya eskiden `R/helpers_pk_analysis_ai_selector.R` dosyasını çalışma
# zamanında, ÇALIŞMA DİZİNİNE göreli adaylarla (`R/...`, `../../R/...`) arayıp
# `source(..., local = globalenv())` ile yüklüyordu. Üç sorun:
#   1) Kaynak manifesti sözleşmesi ihlal ediliyor; dosya zaten manifestte ve bu
#      dosyadan ÖNCE yükleniyor (bağımlılık sırası atlanabilirdi).
#   2) İşçi önyüklemesi sembolleri YALITILMIŞ bir sahne ortamında hazırlayıp
#      atomik olarak commit eder; `local = globalenv()` sahne DIŞINA yazdığı
#      için başarısız bir commit sonrası işçi KARMA sürümü "temiz" raporlardı.
#   3) Süreç CWD'si repo kökü değilse `file.path("R", ...)` ALAKASIZ bir dizine
#      çözülebilirdi.
# İzole testler zinciri `tests/testthat/helper_pk_selection.R` üzerinden yükler.

#' Karardan v1 uyumlu all_scores tablosu kur
pk_select_scores_table <- function(library, decision) {
  tablo <- if (exists("pk_init_query_score_table", mode = "function", inherits = TRUE)) {
    pk_init_query_score_table(library)
  } else {
    data.frame(
      query_id = character(0), query_name = character(0),
      ai_score = numeric(0), heuristic_score = numeric(0),
      final_score = numeric(0), stringsAsFactors = FALSE
    )
  }

  if (!nrow(tablo)) return(tablo)

  puanla <- function(kimlik, ham, etkin = NULL) {
    # `||` OPERANDI TAM UZUNLUK 1 OLMALIDIR: sıfır/çok değerli bir alan `is.na()` üzerinden `||` içine girdiğinde R hata fırlatır ve bu hata seçim sınırındaki `tryCatch()` KAPANDIKTAN sonra çalıştığı için tipli reddetme yerine dışarı kaçardı.
    if (length(kimlik) != 1L || is.na(kimlik) ||
        length(ham) != 1L || is.na(ham)) {
      return(invisible(NULL))
    }
    satir <- which(tablo$query_id == kimlik)
    if (!length(satir)) return(invisible(NULL))
    tablo$ai_score[satir] <<- as.numeric(ham)
    tablo$final_score[satir] <<- as.numeric(etkin %||% ham)
    invisible(NULL)
  }

  for (cip in decision$chips %||% list()) {
    if (is.list(cip) && !is.null(cip$confidence)) puanla(cip$id, cip$confidence)
  }
  for (kimlik in names(decision$alternate_scores %||% list())) {
    puanla(kimlik, decision$alternate_scores[[kimlik]])
  }
  puanla(decision$query_id, decision$confidence, decision$effective_confidence)
  tablo
}

#' Reddetme/netleştirme mesajını kullanıcıya gösterilecek Türkçe metne çevir
pk_select_refusal_message <- function(decision) {
  ana <- decision$message_tr
  if (is.null(ana) || !length(ana) || is.na(ana[1]) || !nzchar(trimws(ana[1]))) {
    ana <- "Bu soruyu hangi analizin cevaplayacağını güvenle belirleyemedim."
  }
  cipler <- decision$chips %||% list()
  ana <- as.character(ana)[1]
  eksik <- decision$missing_info %||% NA_character_
  if (!is.na(eksik) && nzchar(trimws(eksik)) && !grepl(eksik, ana, fixed = TRUE))
    ana <- paste(ana, eksik, sep = "\n")
  if (!length(cipler)) return(ana)

  # Liste METİNDE DE durur: tıklanabilir seçenekler söyleşi yeniden açıldığında
  # yoktur. Canlı mesajda ikisi birden görünmez (bkz. `secenek-listesi`).
  adlar <- vapply(cipler, function(cip) as.character(cip$name %||% cip$id)[1], character(1))
  paste(c(
    ana, "",
    "Şunlardan biriyle devam edebilirim; seçin ya da numarasını yazın:", "",
    sprintf("%d. %s", seq_along(adlar), adlar)
  ), collapse = "\n")
}

#' Satır tabanlı günlüğe girecek metni temizle — REDAKSİYON DÂHİL
#'
#' Bu yardımcı yalnızca denetim karakterlerini siliyor ve kırpıyordu; yakalanan sürücü/DSN ayrıntısı ya da modelin ürettiği (kullanıcı metnini yankılayan) gerekçe doğrudan stdout'a yazılabiliyordu. `config_logging.R` uygulama günlüklerini
#' `redact_sensitive_text()` üzerinden geçirir; bu doğrudan konsol yazımları o sınırı ATLIYORDU. Redaksiyon KAPALI BAŞARISIZDIR: redaktör yüklenmemişse ya da hata verirse metin yayımlanmaz.
.pk_select_log_safe <- function(text, max_chars = 300L) {
  if (is.null(text) || !length(text) || is.na(text[1])) return("")
  metin <- as.character(text)[1]

  # BAĞLANTI TANIMLAYICILARI DA MASKELENİR (kapalı başarısız).
  #
  # Seçim hataları sürücü/DSN metni taşıyabilir; genel `redact_sensitive_text()`
  # `DSN=`, `UID=`, `Server=`, `Database=` DEĞERLERİNİ sözleşmesi gereği KORUR.
  # Bu metin stdout'a, yani kalıcı sunucu log'una gider. Bağlantıya özgü
  # redaktör yoksa metin YAYIMLANMAZ; genel redaktöre geri düşülmez.
  if (exists("redact_connection_identifiers", mode = "function", inherits = TRUE)) {
    temiz <- tryCatch(redact_connection_identifiers(metin), error = function(e) NULL)
    if (!is.character(temiz) || length(temiz) != 1L || is.na(temiz)) {
      return("(redaksiyon uygulanamadi)")
    }
    metin <- temiz
  } else {
    return("(redaktor yuklenmedi)")
  }

  metin <- suppressWarnings(iconv(metin, "UTF-8", "UTF-8", sub = "?"))  # GEÇERSİZ UTF-8 TEMİZLENİR (PR #719 inceleme, P2): sürücü/ODBC hata metni Windows VM'de geçersiz bayt dizisi taşıyabilir; aşağıdaki `gsub(perl = TRUE)`, `trimws()`, `nchar()` ve `substr()` çağrılarının HEPSİ "invalid UTF-8"/"invalid multibyte string" ile FIRLATIYOR ve bu HATA-GÜVENLİ log yardımcısının dışına sızıyordu. `NA` sonucu da tipli yedeğe düşer (aşağıdaki denetim).
  if (!is.character(metin) || length(metin) != 1L || is.na(metin)) return("(metin cozumlenemedi)")
  metin <- gsub("[[:cntrl:]]+", " ", metin, perl = TRUE)
  metin <- gsub("[[:space:]]+", " ", trimws(metin), perl = TRUE)
  if (nchar(metin) > max_chars) metin <- paste0(substr(metin, 1L, max_chars - 1L), "…")
  metin
}

#' Seçilen sorgunun tanılama satırlarını yaz
pk_select_log_selection <- function(selected_query) {
  if (!is.list(selected_query)) return(invisible(FALSE))

  ilgililik <- selected_query$relevance_score %||% 0
  yontem <- selected_query$selection_method %||% "unknown"

  cat(sprintf(
    "[PK_ANALIZ] Secilen Sorgu: '%s' | İlgililik: %.1f%% | Yontem: %s\n",
    .pk_select_log_safe(selected_query$name, 200L), ilgililik, yontem
  ))
  invisible(TRUE)
}

#' v2 iç hatası için tipli ret kararı
.pk_select_internal_failure <- function(library, message) {
  karar <- .pk_select_decision(
    PK_SELECT_STATUS_INTERNAL_ERROR,
    message_tr = paste0(
      "Analiz seçilirken beklenmeyen bir sorun oluştu; yanlış bir sonuç ",
      "vermemek için durdum. Sorun sürerse sistem yöneticinize bildirin."
    ),
    disclosures = pk_select_operator_note(.pk_select_log_safe(message))
  )

  list(
    all_scores = pk_select_scores_table(library, karar),
    refusal_message = pk_select_refusal_message(karar),
    pk_selection = karar
  )
}

#' v2 seçim giriş noktası — select_smart_query() bunu çağırır
pk_select_query_v2 <- function(prompt, library, chat_history = NULL,
                               session = NULL, llm_fn = NULL, cfg = NULL,
                               stop_check = NULL) {
  if (!is.list(library) || !length(library)) return(NULL)

  # OTURUM ÖNCE ÇÖZÜLÜR: `.pk_select_decide_for_request()` `session = NULL`
  # geldiğinde `shiny::getDefaultReactiveDomain()` yedeğine düşer. Anahtar bu
  # çözümlemeden ÖNCE hesaplandığında oturum kapsamlı durum yerine HAM imza
  # anahtarı üretiliyor ve devam bağlamı kayboluyordu.
  etkin_oturum <- session %||% tryCatch(shiny::getDefaultReactiveDomain(),
                                        error = function(e) NULL)
  sohbet <- pk_select_chat_key(chat_history, session = etkin_oturum)
  karar <- tryCatch(
    .pk_select_decide_for_request(
      prompt, library, chat_history, session, llm_fn, cfg, stop_check, sohbet
    ),
    error = function(e) {
      cat(sprintf("[PK_SELECT] v2 secim hatti hata verdi: %s\n",
                  .pk_select_log_safe(conditionMessage(e))))
      structure(list(message = conditionMessage(e)), class = "pk_select_failure")
    }
  )

  if (inherits(karar, "pk_select_failure")) {
    return(.pk_select_internal_failure(library, karar$message))
  }

  tablo <- pk_select_scores_table(library, karar)
  # TANILAMA: `yetenek=unknown_capability` tek başına operatöre HANGİ kimliğin
  # reddedildiğini söylemiyordu; doğrulayıcı bunu zaten biliyor. Yetenek
  # kimlikleri operatör tanımlı ANLAMSAL belirteçlerdir (iş verisi, satır
  # değeri ya da kullanıcı metni DEĞİLDİR), bu yüzden güvenle yazılabilirler.
  tanilar <- karar$disclosures[names(karar$disclosures) %in% .PK_SELECT_OPERATOR_TAG]
  ek <- if (length(tanilar)) paste0(" | tanı=", .pk_select_log_safe(paste(tanilar, collapse = " "))) else ""
  bilinmeyen <- as.character(karar$capability_unknown %||% character(0))
  if (length(bilinmeyen)) {
    ek <- paste0(ek, sprintf(" | unknown=%s",
                             .pk_select_log_safe(paste(bilinmeyen, collapse = ","), 200L)))
  }
  kanonik <- karar$capability_canonicalized %||% character(0)
  if (length(kanonik) && !is.null(names(kanonik))) {
    ek <- paste0(ek, sprintf(" | kanonik=%s", .pk_select_log_safe(
      paste(sprintf("%s>%s", names(kanonik), unname(kanonik)), collapse = ","), 200L
    )))
  }

  cat(sprintf(
    "[PK_SELECT] v2 karar=%s | sorgu=%s | guven=%s | etkin=%s | marj=%s | yetenek=%s%s\n",
    karar$status,
    karar$query_id %||% "-",
    karar$confidence %||% "-",
    karar$effective_confidence %||% "-",
    karar$margin %||% "-",
    karar$capability_status %||% "-",
    ek
  ))
  if (!identical(karar$status, PK_SELECT_STATUS_AUTO)) {
    # İPTAL OTURUM DURUMUNU BOZMAZ.
    #
    # `cancelled`, kullanıcının Durdur'a basmasıdır: seçim hakkında hiçbir şey
    # ÖĞRENİLMEMİŞTİR. Önceki başarılı sorgu tohumunu silmek ve bayat teklifi
    # yeniden yazmak, sonraki eliptik takip sorusunun bağlamını kaybettirirdi.
    if (!identical(karar$status, PK_SELECT_STATUS_CANCELLED)) {
      # `etkin_oturum` KULLANILIR, `session` DEĞİL (PR #705, P2): `session = NULL`
      # iken `etkin_oturum` reaktif alana düşer ve `sohbet` ZATEN oradan gelir;
      # `session` verilince iki yardımcı da yazmadan dönüyor, teklif saklanmıyor
      # ve önceki sorgu kimliği temizlenmiyordu.
      pk_select_forget_query_id(etkin_oturum, sohbet)
      # BAYAT TEKLİF HER REDDETMEDE TEMİZLENİR: `pk_select_remember_offer()` çip listesi boşken HİÇBİR ŞEY yapmaz; `no_candidates` / `config_error` / `library_error` gibi çipsiz retlerden sonra ÖNCEKİ turun teklifi oturumda kalıyor, kullanıcının `1` cevabı ALAKASIZ bir sorguyu onaylayıp çalıştırıyordu.
      pk_select_forget_offer(etkin_oturum, sohbet)
      pk_select_remember_offer(etkin_oturum, karar$chips, sohbet,
                               requirements = karar$requirements,
                               question = karar$effective_question %||% prompt,
                               original = prompt, missing = karar$missing_info, intent = karar$intent %||% prompt)
      if (length(karar$chips)) attr(karar$chips, "sohbet") <- sohbet
    }
    return(list(
      all_scores = tablo,
      # İPTAL BİR NETLEŞTİRME İSTEĞİ DEĞİLDİR: Durdur'a basan kullanıcıya seçim
      # yapması gerektiği söylenmez.
      refusal_message = if (identical(karar$status, PK_SELECT_STATUS_CANCELLED)) {
        # VARSAYILAN METİN ZORUNLUDUR (PR #705 inceleme, P3): durum bir yardımcı
        # üzerinden (`.pk_select_pass_failure_decision()` /
        # `pk_select_degraded_decision()`) geldiğinde `message_tr` BOŞ olabilir
        # ve kullanıcı sohbette düz `NA` metnini okuyordu.
        .iptal_metni <- as.character(karar$message_tr %||% NA_character_)[1]
        if (is.na(.iptal_metni) || !nzchar(trimws(.iptal_metni))) {
          "Analiz kullanıcı tarafından iptal edildi."
        } else {
          .iptal_metni
        }
      } else {
        pk_select_refusal_message(karar)
      },
      pk_selection = karar,
      pk_chips = karar$chips %||% list()
    ))
  }

  indeks <- pk_select_library_index(library)
  secilen <- if (as.character(karar$query_id %||% "")[1] %in% names(indeks)) indeks[[karar$query_id]] else NULL  # `[[` EKSİK anahtarda "subscript out of bounds" FIRLATIR; bu satır 170'teki `tryCatch` DIŞINDA çalıştığı için hata `pk_select_query_v2()` dışına kaçıyor ve aşağıdaki `.pk_select_internal_failure()` HİÇ çalışmıyordu.
  if (is.null(secilen)) {
    return(.pk_select_internal_failure(
      library, sprintf("Secilen kimlik kutuphanede cozulemedi: %s", karar$query_id)
    ))
  }

  secilen$relevance_score <- as.numeric(karar$effective_confidence %||% karar$confidence)
  secilen$selection_method <- as.character(karar$selection_method %||% "ai_two_pass")[1]
  secilen$selection_reason <- {
    # MODEL KAYNAKLI `reason` ÇOK DEĞERLİ GELEBİLİR: `is.na()` sıfır/çok uzunlukta bir değerle `||` operandı olduğunda R hata fırlatır ve bu satır seçim sınırındaki yakalayıcı kapandıktan SONRA çalışır.
    gerekce <- karar$reason
    if (length(gerekce) != 1L || is.na(gerekce)) {
      sprintf("İki geçişli seçim (marj: %s)", karar$margin %||% "-")
    } else {
      as.character(gerekce)[1]
    }
  }
  secilen$all_scores <- tablo
  secilen$pk_selection <- karar
  secilen$pk_original_question <- karar$original_question %||% prompt
  secilen$pk_pending_chat_key <- sohbet; secilen$pk_effective_question <- karar$effective_question
  secilen
}

#' Karar üretimi (hata sarmalayıcının içinde çalışır)
.pk_select_decide_for_request <- function(prompt, library, chat_history, session,
                                          llm_fn, cfg, stop_check, chat_key) {
  if (is.null(session)) {
    session <- tryCatch(shiny::getDefaultReactiveDomain(), error = function(e) NULL)
  }

  indeks <- pk_select_library_index(library)
  pk_select_reopen_offer(session, chat_key, chat_history, prompt)
  onay <- pk_select_confirmed_decision(session, prompt, indeks, chat_key)
  if (!is.null(onay)) {
    onay$candidate_ids <- onay$query_id
    onay$pass_a_status <- NA_character_
    onay$pass_b_status <- NA_character_
    return(onay)
  }

  if (length(chat_history)) attr(chat_history, "pk_scope") <- .pk_select_state_read(session)[[chat_key]]$scope
  pk_select_run(
    user_prompt = prompt,
    library = library,
    chat_history = chat_history,
    prior_query_id = pk_select_prior_query_id(session, chat_key),
    session = session,
    llm_fn = llm_fn,
    cfg = cfg,
    stop_check = stop_check
  )
}

#' Seçimi kalıcılaştır — çağıran iptal kapısını geçtikten sonra çağrılır
pk_select_commit_selection <- function(selected_query, session) {
  if (!is.list(selected_query) || is.null(selected_query$id)) return(invisible(FALSE))

  sohbet <- selected_query$pk_pending_chat_key
  if (is.null(sohbet) || !length(sohbet) || is.na(sohbet[1])) return(invisible(FALSE))

  # OTURUM SEÇİM YOLUYLA AYNI ŞEKİLDE ÇÖZÜLÜR: analiz yolu `session = NULL` verdiğinde seçim varsayılan reaktif alana düşer ama bu iki yardımcı HAM `NULL` alıp yazmadan dönerdi; teklif etkin kalır ve takip sorusunun tohumu saklanmazdı.
  etkin_oturum <- session %||% tryCatch(shiny::getDefaultReactiveDomain(),
                                        error = function(e) NULL)

  pk_select_forget_offer(etkin_oturum, sohbet)
  if (!pk_select_remember_query_id(etkin_oturum, selected_query$id, sohbet)) return(invisible(FALSE))
  durum <- .pk_select_state_read(etkin_oturum)
  durum[[sohbet]]$pending_scope <- list(
    request = if (exists("pk_provenance_current_request_id", mode = "function"))
      pk_provenance_current_request_id(etkin_oturum),
    question = selected_query$pk_original_question, roles = .pk_scope_roles(selected_query$meta$column_meta),
    topic = attr(selected_query$pk_effective_question, "konu", exact = TRUE)
  )
  .pk_select_state_write(etkin_oturum, durum, touched = sohbet)
}

#' Seçim kararından yanıta/telemetriye taşınacak bozulma açıklamaları
pk_select_disclosures <- function(selected_query) {
  if (!is.list(selected_query)) return(character(0))
  karar <- selected_query$pk_selection
  if (!is.list(karar)) return(character(0))

  pk_select_user_notes(karar$disclosures)
}

# Recall tohumu ve Derin Düşünme köprüsü manifestte bu dosyadan ÖNCE yüklenir;
# runtime bağlama katmanı çalışma dizinine göre ek kaynak yüklemez.
