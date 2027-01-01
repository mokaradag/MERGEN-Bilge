# ==============================================================================
# Dosya Yolu: R/helpers_pk_query_selection_ai.R
# Açıklama: Faz 5 (§5.2) — iki geçişli LLM sorgu seçiminin ORKESTRASYONU.
#
#           Geçiş A (recall)    : TÜM kütüphane -> N aday KARARLI kimlik
#           Geçiş B (precision) : yalnızca o adaylar -> tek seçim + gerekçe +
#                                 HER adayın güveni + requirements
#
# D14 (zaman aşımı ve anlamsız yeniden deneme) BU DOSYADA KAPATILIR:
#   * her iki geçiş de `request_timeout_sec` ile çağrılır — v1'de HİÇ zaman
#     aşımı yoktu ve asılı bir uç nokta olay döngüsünü bloke ediyordu;
#   * yeniden deneme YALNIZCA bozuk çıktı içindir ve AYNI istemi tekrarlamaz:
#     doğrulama hatası ayrı bir VERİ mesajı olarak eklenir (onarım denemesi).
#     Zaman aşımı TEKRARLANMAZ: asılı bir uç noktayı ikinci kez beklemek olay
#     döngüsünü iki katı süre bloke eder ve hiçbir şeyi düzeltmez.
#
# LLM çağrısı `llm_fn` üzerinden ENJEKTE EDİLEBİLİR; bu sayede tüm seçim hattı
# gerçek uç nokta olmadan, çevrimdışı ve deterministik biçimde test edilebilir.
# ==============================================================================

# Geçiş B çıktı bütçesi aday sayısıyla ÖLÇEKLENİR: `alternates` artık
# SEÇİLMEYEN HER adayı taşımak zorundadır ve 20 adaylık bir yapılandırmada
# sözleşmeye UYAN bir cevap sabit 400 belirteci aşıp kırpılabilirdi (onarım
# denemesi de aynı tavanı kullandığı için kurtaramazdı).
.PK_SELECT_PASS_A_TOKENS <- 400L
.PK_SELECT_PASS_B_BASE_TOKENS <- 320L
.PK_SELECT_PASS_B_PER_CANDIDATE <- 60L
.PK_SELECT_PASS_B_MAX_TOKENS <- 2000L

.pk_select_pass_b_tokens <- function(candidate_n, follow_up = FALSE) {
  n <- suppressWarnings(as.integer(candidate_n)[1])
  if (!length(n) || is.na(n) || n < 1L) n <- 1L
  min(
    .PK_SELECT_PASS_B_MAX_TOKENS,
    .PK_SELECT_PASS_B_BASE_TOKENS + .PK_SELECT_PASS_B_PER_CANDIDATE * n
  ) + if (isTRUE(follow_up)) .PK_SELECT_FOLLOW_UP_TOKENS else 0L
}

#' Seçim için etkin API anahtarını çöz
#'
#' Anahtar DEĞERİ hiçbir yerde loglanmaz/dönmez; yalnızca çağrıya verilir.
#'
#' `session$userData$ai_api_key` DOĞRUDAN OKUNMAZ: o yuva, kimlik değiştiğinde
#' başka bir uygulama kullanıcısının kişisel kimlik bilgisini taşıyor olabilir.
#' Sahiplik denetimi ve uyuşmazlık temizliği merkezî yardımcıdadır (§1F).
.pk_select_api_key <- function(session, creds) {
  if (exists("mb_api_key_get_feature_key_value", mode = "function", inherits = TRUE)) {
    anahtar <- tryCatch(
      mb_api_key_get_feature_key_value(
        session = session,
        fallback_key = creds$default_api_key %||% ""
      ),
      error = function(e) NULL
    )
    if (!is.null(anahtar) && length(anahtar) && !is.na(anahtar[1]) &&
        nzchar(as.character(anahtar)[1])) {
      return(as.character(anahtar)[1])
    }
  }

  varsayilan <- creds$default_api_key %||% ""
  if (nzchar(varsayilan)) as.character(varsayilan)[1] else NULL
}

#' Tek bir seçim LLM çağrısı (zaman aşımlı)
#'
#' @param llm_fn `function(messages, settings)` — enjekte edilebilir. `NULL`
#'   ise gerçek `call_local_llm()` kullanılır.
#' @return `ok`, `text`, `status` alanlı liste.
pk_select_llm_invoke <- function(messages, cfg, session = NULL, llm_fn = NULL,
                                 max_output_tokens = .PK_SELECT_PASS_A_TOKENS) {
  if (is.null(llm_fn)) {
    if (!exists("call_local_llm", mode = "function", inherits = TRUE)) {
      return(list(ok = FALSE, text = NA_character_, status = PK_SELECT_STATUS_LLM_UNAVAILABLE))
    }
    llm_fn <- function(messages, settings) call_local_llm(messages, settings)
  }

  model <- tryCatch(
    getOption("mergen.filter_model", api_config$local_models[1]),
    error = function(e) NULL
  )
  creds <- tryCatch(
    if (exists("resolve_local_llm_credentials", mode = "function", inherits = TRUE)) {
      resolve_local_llm_credentials(model)
    } else {
      list()
    },
    error = function(e) list()
  )

  # Faz 6 (§5.10): her geçiş KALAN analiz bütçesiyle de sınırlanır. Yalnızca
  # `cfg$timeout_sec` (120s'e kadar) kullanmak, kuyruk/bootstrap/RLS sonrası
  # birkaç saniye kalmış bir istekte işçiyi ve DB bağlantısını seçici zaman
  # aşımı dolana kadar meşgul ederdi.
  .select_plan <- pk_select_effective_timeout(cfg$timeout_sec)
  etkin_timeout <- .select_plan$timeout_sec
  if (!isTRUE(.select_plan$dispatch)) {
    # Bütçe TÜKENMESİ bir "LLM servisi yok" durumu DEĞİLDİR: hiç istek
    # gönderilmedi. Genel LLM-hata sınıflandırmasından geçirmek, isteği
    # yanlışlıkla "AI servisi kullanılamıyor" / clarify yoluna sokardı.
    # Tipli TIMEOUT döndürülür ve dış istek son tarih olarak sonlanır.
    return(list(ok = FALSE, text = NA_character_, status = PK_SELECT_STATUS_TIMEOUT))
  }

  ayarlar <- list(
    model_selection = model,
    temperature = 0.0,
    max_output_tokens = as.integer(max_output_tokens),
    enable_mcp_tools = FALSE,
    structured_output = TRUE,  # Düşünme kapalı, bütçe cevaba ait.
    shiny_session = session,
    api_key_override = .pk_select_api_key(session, creds),
    request_timeout_sec = etkin_timeout  # D14: v1'de bu alan HİÇ YOKTU.
  )

  # İPTAL BLOKLAYAN ÇAĞRIYA DA ULAŞIR: PK kapısı yayınlanmışken `call_local_llm()`
  # curl ilerleme geri çağrısını bağlar ve kapı ateşlendiğinde aktarım ANINDA
  # kesilir (bkz. helpers_pk_cancel_http.R). Kesilen aktarım sıradan bir HTTP
  # hatası gibi görünür; bu yüzden burada TİPLİ bir zaman aşımı/iptal sonucuna
  # dönüştürülür — aksi hâlde Durdur "AI servisi kullanılamıyor" olarak rapor
  # edilirdi.
  .select_halted <- if (exists("pk_stage_halted", mode = "function", inherits = TRUE)) pk_stage_halted else function() FALSE
  # DURDURMA TİPLİ AYRIŞTIRILIR: `pk_stage_halted()` kullanıcı Durdur'u ile son tarih aşımını TEK boole'de birleştirir. Ham `timeout` dönmek `pk_select_query_v2()` yolunda oturum durumunu SİLİYOR (bkz. `helpers_pk_query_selection_apply.R`; durum yalnızca `PK_SELECT_STATUS_CANCELLED` için korunur) ve sonraki eliptik takip sorusu bağlamını kaybediyordu; ham `cancelled` dönmek ise kullanıcının durdurmadığı bir zaman aşımını "siz iptal ettiniz" diye raporlardı.
  if (.select_halted()) {
    return(list(ok = FALSE, text = NA_character_, status = pk_select_halt_status()))
  }

  sonuc <- tryCatch(
    llm_fn(messages, ayarlar),
    error = function(e) {
      structure(list(), class = "pk_select_llm_error", message = conditionMessage(e))
    }
  )

  if (inherits(sonuc, "pk_select_llm_error")) {
    ileti <- attr(sonuc, "message")
    iptal <- .select_halted() ||
      (exists("pk_http_cancelled_error", mode = "function", inherits = TRUE) &&
         isTRUE(tryCatch(pk_http_cancelled_error(ileti), error = function(e) FALSE)))
    if (isTRUE(iptal)) {
      return(list(ok = FALSE, text = NA_character_, status = pk_select_halt_status()))
    }
    return(list(
      ok = FALSE, text = NA_character_,
      status = .pk_select_classify_error(ileti)
    ))
  }

  if (.select_halted()) {
    return(list(ok = FALSE, text = NA_character_, status = pk_select_halt_status()))
  }

  if (is.null(sonuc)) {
    return(list(ok = FALSE, text = NA_character_, status = PK_SELECT_STATUS_LLM_UNAVAILABLE))
  }

  icerik <- if (is.list(sonuc)) sonuc$content else sonuc
  if (is.null(icerik) || !length(icerik) || is.na(icerik[1]) ||
      !nzchar(trimws(as.character(icerik)[1]))) {
    return(list(ok = FALSE, text = NA_character_, status = PK_SELECT_STATUS_MALFORMED))
  }

  list(ok = TRUE, text = as.character(icerik)[1], status = "ok")
}

#' Geçiş A: recall (TÜM kütüphane)
#'
#' Aday SAYISI bir ARALIKTIR: üst sınır `cfg$recall_n`, alt sınır 2'dir (marj
#' kapısı ikinci adayın güvenini ister). Eskiden EŞİTLİK aranıyordu; dar kapsamlı
#' sorularda model gerçekten ilgili 2-3 kimliği döndürdüğü için geçerli bir
#' recall `malformed` sayılıyor ve istek reddediliyordu.
pk_select_run_pass_a <- function(user_prompt, payload, context, cfg,
                                 session = NULL, llm_fn = NULL) {
  onarim <- NULL
  beklenen <- min(as.integer(cfg$recall_n), length(payload$ids))

  for (deneme in seq_len(2L)) {
    mesajlar <- pk_select_pass_a_messages(user_prompt, payload, context, cfg, repair_error = onarim)
    cagri <- pk_select_llm_invoke(mesajlar, cfg, session, llm_fn)

    if (!isTRUE(cagri$ok)) {
      if (identical(cagri$status, PK_SELECT_STATUS_MALFORMED) && deneme < 2L) {
        onarim <- "Onceki cevap bos ya da metin degildi. Yalnizca gecerli JSON dondur."
        next
      }
      return(list(ok = FALSE, ids = character(0), status = cagri$status,
                  error = NA_character_, attempts = deneme))
    }

    ayrisik <- pk_select_parse_pass_a(
      cagri$text, payload$ids,
      # TABAN KÜTÜPHANE BOYUNU AŞAMAZ: iki adaylık taban, listede tek sorgu
      # varken modelden kimlik UYDURMASINI ister ve cevap `malformed` olurdu.
      expected_n = beklenen, min_n = min(2L, beklenen, length(payload$ids))
    )
    if (isTRUE(ayrisik$ok)) {
      return(list(ok = TRUE, ids = ayrisik$ids, status = "ok",
                  unknown = ayrisik$unknown, error = NA_character_, attempts = deneme))
    }

    if (deneme < 2L) {
      onarim <- ayrisik$error %||% "Gecerli aday kimligi dondurulmedi."
      next
    }

    return(list(ok = FALSE, ids = character(0), status = PK_SELECT_STATUS_MALFORMED,
                error = ayrisik$error, attempts = deneme))
  }

  list(ok = FALSE, ids = character(0), status = PK_SELECT_STATUS_MALFORMED,
       error = NA_character_, attempts = 2L)
}

#' Geçiş B: precision (yalnızca çözümlenmiş adaylar)
#'
#' ANLAMSAL doğrulama onarım DÖNGÜSÜNÜN İÇİNDEDİR: eskiden ayrıştırması geçerli
#' her cevap hemen dönüyor, uydurulmuş bir yetenek kimliği ancak karar
#' aşamasında fark ediliyordu — yani ilan edilen onarım denemesi bu hata için
#' HİÇ çalışmıyordu.
pk_select_run_pass_b <- function(user_prompt, candidates, candidate_ids, context, cfg,
                                 session = NULL, llm_fn = NULL,
                                 capability_ids = character(0),
                                 library_index = list()) {
  onarim <- NULL
  bloklar <- pk_select_pass_b_blocks(candidates, cfg)

  if (isTRUE(bloklar$truncated)) {
    return(list(ok = FALSE, id = NA_character_, confidence = NA_integer_,
                alternates = list(), requirements = NULL,
                missing_info = NA_character_, reason = NA_character_,
                status = PK_SELECT_STATUS_LIBRARY_ERROR, attempts = 0L,
                error = paste0(
                  "Aday metadata'si Gecis B istem butcesini asiyor; sessiz kirpma ",
                  "yerine secim durduruldu."
                )))
  }

  onceki <- NULL
  baglam_hatasi <- FALSE
  belirtec <- .pk_select_pass_b_tokens(length(candidate_ids), length(context$turns) > 0L)
  # KIRPMA BİLGİSİ HER DÖNÜŞ YOLUNDA TAŞINIR: zaman aşımı / LLM erişilemez /
  # kimlik hatası dalları da metadata daraltılmışken oluşur ve kullanıcı
  # seyreltme açıklamasını görmelidir.
  kirpildi <- isTRUE(bloklar$clipped)
  for (deneme in seq_len(2L)) {
    mesajlar <- pk_select_pass_b_messages(
      user_prompt, candidates, context, cfg,
      capability_ids = capability_ids, repair_error = onarim, blocks = bloklar
    )
    cagri <- pk_select_llm_invoke(mesajlar, cfg, session, llm_fn, max_output_tokens = belirtec)

    if (!isTRUE(cagri$ok)) {
      if (identical(cagri$status, PK_SELECT_STATUS_MALFORMED) && deneme < 2L) {
        onarim <- "Onceki cevap bos ya da metin degildi. Yalnizca gecerli JSON dondur."
        next
      }
      return(list(ok = FALSE, id = NA_character_, confidence = NA_integer_,
                  alternates = list(), requirements = onceki$requirements,
                  excluded = onceki$excluded, intent = onceki$intent, effective_question = onceki$effective_question,
                  missing_info = onceki$missing_info %||% NA_character_, reason = NA_character_,
                  status = cagri$status, error = NA_character_, attempts = deneme,
                  invalid_reference = baglam_hatasi, blocks_clipped = kirpildi))
    }

    # Bayat tohum yerine yalnız istemdeki kimlikler kabul edilir.
    ilan_edilen <- as.character(bloklar$ids %||% candidate_ids)
    if (!length(ilan_edilen)) ilan_edilen <- candidate_ids
    ayrisik <- pk_select_parse_pass_b(cagri$text, ilan_edilen)

    if (isTRUE(ayrisik$ok)) {
      tam <- pk_select_full_question(ayrisik$standalone_question, context, user_prompt, ayrisik$context_names, ayrisik$dropped_conditions, ayrisik$period_conditions)
      if (isTRUE(is.na(tam)) || (baglam_hatasi && is.null(tam))) {
        if (deneme == 2L) return(list(ok = FALSE, id = NA_character_, status = PK_SELECT_STATUS_MALFORMED,
                                      invalid_reference = TRUE, attempts = deneme))
        baglam_hatasi <- TRUE
        onarim <- "Son cevaptan dogrulanabilen kayit adlarini, tam soruyu ve istenen diger takip alanlarini eksiksiz yaz."
        onceki <- ayrisik
        next
      }
      if (length(onceki) && !baglam_hatasi) {
        ayni <- identical(onceki$id, ayrisik$id)
        tam <- tam %||% onceki$effective_question
        if (ayni && is.na(ayrisik$missing_info)) ayrisik$missing_info <- onceki$missing_info
        if (startsWith(onarim, "Celiski:")) {
          onceki$requirements <- .pk_select_known_claims(onceki, library_index, capability_ids, keep_last = FALSE)$requirements
          for (alan in setdiff(names(onceki$requirements), if (!ayni) "unsupported")) {
            eski <- onceki$requirements[[alan]]
            if (alan == "entity") { if (!is.na(eski)) ayrisik$requirements$entity <- eski
            } else ayrisik$requirements[[alan]] <- union(eski, ayrisik$requirements[[alan]])
          }
        }
      }
      ayrisik$effective_question <- tam
      ayrisik$intent <- if (length(tam)) .pk_select_agreement_text(user_prompt, context, ayrisik$standalone_question) else user_prompt
      ayrisik$excluded <- pk_retrieval_excluded_ids(candidates, ayrisik$intent)
      ayrisik$had_alternates <- length(ayrisik$alternates) > 0L
      ayrisik$alternates <- Filter(function(x) !x$id %in% ayrisik$excluded, ayrisik$alternates)
      anlamsal <- .pk_select_repairable_semantic_error(
        ayrisik, library_index, capability_ids
      )
      ayrisik$status <- "ok"
      ayrisik$attempts <- deneme
      # Sütun payı daraltıldıysa karar bunu açıklamalarında taşır.
      ayrisik$blocks_clipped <- kirpildi
      if (is.na(anlamsal)) return(ayrisik)
      if (deneme >= 2L) {
        if (startsWith(anlamsal, "Celiski:")) {
          ayrisik$ok <- FALSE
          ayrisik$status <- PK_SELECT_STATUS_MALFORMED
          if (pk_select_requirements_empty(ayrisik$requirements)) ayrisik$requirements <- onceki$requirements
        }
        return(ayrisik)
      }
      onceki <- ayrisik
      onarim <- anlamsal
      next
    }

    if (deneme < 2L) {
      onarim <- ayrisik$error %||% "Cevap sozlesmeye uymuyor."
      next
    }

    if (length(onceki)) {
      ayrisik$requirements <- onceki$requirements
      ayrisik$missing_info <- onceki$missing_info
      ayrisik$effective_question <- onceki$effective_question
      ayrisik$intent <- onceki$intent
      ayrisik$excluded <- onceki$excluded
    }
    ayrisik$status <- PK_SELECT_STATUS_MALFORMED
    ayrisik$attempts <- deneme
    ayrisik$blocks_clipped <- kirpildi
    return(ayrisik)
  }

  list(ok = FALSE, id = NA_character_, confidence = NA_integer_, alternates = list(),
       requirements = NULL, missing_info = NA_character_, reason = NA_character_,
       status = PK_SELECT_STATUS_MALFORMED, error = NA_character_, attempts = 2L,
       blocks_clipped = kirpildi)
}

#' ONARILABİLİR anlamsal hata var mı?
#'
#' Yalnızca MODEL HATASI onarılabilir: kayıt defterinde olmayan bir yetenek
#' kimliği uydurulmuşsa ya da başka bir adaya seçilenden yüksek güven
#' verilmişse (kendiyle çelişen seçim) ikinci deneme düzeltebilir. "Sorgu bu yeteneği
#' sunmuyor" ise bir metadata gerçeğidir; aynı istemi tekrarlamak onu
#' değiştirmez ve karar politikasına bırakılır.
.pk_select_repairable_semantic_error <- function(pass_b, library_index, capability_ids) {
  secilen <- if (as.character(pass_b$id %||% "")[1] %in% names(library_index)) library_index[[pass_b$id]] else NULL  # `[[` EKSİK/ADSIZ anahtarda `NULL` DÖNDÜRMEZ, "subscript out of bounds" FIRLATIR; `bloklar$ids` boşken satır 267 `candidate_ids`e düşüyor ve kütüphanede OLMAYAN bir tohum kimliği buraya gelebiliyordu.
  if (is.null(secilen)) return(NA_character_)

  # DOĞRULAYICI İSTİSNASI ONARIM KAPISINDAN KAÇMAZ: `pk_select_run_pass_b()` yerel bir yakalayıcı içinde çalışmaz; buradan kaçan bir istisna isteği, normal karar yolunun ürettiği tipli `validator_error` reddi yerine `internal_error` yapardı. Hata durumunda onarım DENENMEZ ve karar politikasına bırakılır.
  kontrol <- tryCatch(
    pk_select_validate_requirements(secilen, pass_b$requirements, capability_ids),
    error = function(e) NULL
  )
  yetenek <- if (is.list(kontrol) && identical(kontrol$status, "unknown_capability")) sprintf(
    "requirements icinde IZINLI OLMAYAN yetenek kimligi var: %s. Yalnizca izinli listedeki kimlikleri kullan. Kullanicinin istedigi veri secilen sorguda yoksa ihtiyaci silme, unsupported alanina yaz.",
    paste(kontrol$unknown, collapse = ", ")
  )
  en_guclu <- .pk_select_sort_by_confidence(pass_b$alternates %||% list())
  if (length(en_guclu) && isTRUE(en_guclu[[1]]$confidence > pass_b$confidence)) {
    # Tanımsız kimlik de aynı onarımda bildirilir. Yoksa ikinci yanıt onu sessizce atlayabilir.
    return(paste(c(sprintf(
      "Celiski: id=%s icin confidence %d, alternates icindeki %s icin %d. En uygun adayi id alanina yaz.",
      pass_b$id, pass_b$confidence, en_guclu[[1]]$id, en_guclu[[1]]$confidence
    ), yetenek), collapse = " "))
  }
  yetenek %||% NA_character_
}

#' Kütüphaneyi kararlı kimliğe göre indeksle (D13)
pk_select_library_index <- function(library) {
  indeks <- list()
  if (!is.list(library) || !length(library)) return(indeks)

  for (kayit in library) {
    kimlik <- pk_select_query_id(kayit)
    if (is.na(kimlik)) next
    # İlk kayıt kazanır; kopya kimlik startup doğrulamasının konusudur ve
    # burada sessizce ikincisiyle DEĞİŞTİRİLMEZ.
    if (is.null(indeks[[kimlik]])) indeks[[kimlik]] <- kayit
  }

  indeks
}

#' Kullanıcı SUNULAN seçeneklerden birini açıkça seçti mi?
#'
#' Bozulma kipinde "hangisini istersiniz?" diye sorup, cevabı yeniden aynı
#' erişilemeyen seçiciye götürmek kapalı bir döngüdür. Bu yol seçimi LLM'siz
#' ve DETERMİNİSTİK olarak tamamlar; aşağı akış güvenlik denetimleri (RLS,
#' salt-okunur SQL, satır tavanı) DEĞİŞMEDEN uygulanır.
pk_select_confirmed_decision <- function(session, prompt, library_index, chat_key) {
  kimlik <- pk_select_resolve_user_choice(session, prompt, chat_key)
  if (is.na(kimlik)) return(NULL)

  secilen <- if (kimlik %in% names(library_index)) library_index[[kimlik]] else NULL  # `[[` EKSİK anahtarda "subscript out of bounds" FIRLATIR: kaldırılmış bir sorguyu adlandıran BAYAT bir teklif, taze seçime düşmek yerine TÜM isteği `internal_error` yapıyordu.
  if (is.null(secilen)) return(NULL)

  # ONAYLANAN ÇİP YETENEK KAPISINI ATLAYAMAZ: teklifle saklanan gereksinimler
  # yeniden doğrulanır (bkz. `pk_select_confirmed_gate()`).
  gerekler <- pk_select_offer_requirements(session, chat_key)
  for (alan in c("offer_original", "offer_intent")) {
    soru <- pk_select_offer_requirements(session, chat_key, alan)
    if (length(soru) && kimlik %in% pk_retrieval_excluded_ids(list(secilen), soru))
      return(.pk_select_decision(PK_SELECT_STATUS_MISSING_INFO, "Bu seçim soruyla uyuşmuyor. Sorunuzu yeniden belirtin."))
  }
  kapi <- pk_select_confirmed_gate(secilen, kimlik, gerekler)
  if (!is.null(kapi$decision)) return(kapi$decision)
  eksik <- pk_select_offer_requirements(session, chat_key, "offer_missing")
  if (length(eksik) && !is.na(eksik) && nzchar(trimws(eksik)) && pk_select_strict_capability()) {
    return(.pk_select_decision(PK_SELECT_STATUS_MISSING_INFO,
      message_tr = "Analiz için eksik bilgiyi de belirtin.", query_id = kimlik,
      selection_method = "user_confirmed", requirements = gerekler, missing_info = eksik))
  }

  karar <- .pk_select_decision(
    PK_SELECT_STATUS_AUTO,
    message_tr = NA_character_,
    query_id = kimlik,
    confidence = 100L,
    effective_confidence = 100L,
    reason = "Kullanıcı sunulan seçenekler arasından bu analizi açıkça seçti.",
    capability_status = kapi$status %||% "not_asserted", requirements = gerekler,
    selection_method = "user_confirmed",
    disclosures = kapi$disclosures
  )
  karar$intent <- pk_select_offer_requirements(session, chat_key, "offer_intent")
  karar$original_question <- pk_select_offer_requirements(session, chat_key, "offer_original")
  if (length(eksik)) karar$disclosures <- c(karar$disclosures, pk_select_need_notes(NULL, eksik))
  karar$effective_question <- tryCatch(
    pk_select_offer_requirements(session, chat_key, field = "offer_question"),
    error = function(e) NULL
  )
  karar
}

#' İKİ GEÇİŞLİ seçim — tam orkestrasyon (§5.2)
#'
#' @param prior_query_id Bu SÖYLEŞİDE en son BAŞARIYLA seçilmiş kararlı sorgu
#'   kimliği (eksiltili takip soruları için tohum).
#' @param stop_check İptal yüklemi; Geçiş B başlatılmadan ÖNCE denetlenir.
#' @param llm_fn Enjekte edilebilir LLM çağrısı (testler için).
#' @return `pk_select_decide()` karar nesnesi; ek olarak `candidate_ids`,
#'   `pass_a_status` ve `pass_b_status` alanları taşır.
pk_select_run <- function(user_prompt, library, chat_history = NULL,
                          prior_query_id = NULL, session = NULL,
                          llm_fn = NULL, cfg = NULL, index = NULL,
                          stop_check = NULL) {
  # Çağıranın `valid = TRUE` iddiasına GÜVENİLMEZ: enjekte edilen bir nesne
  # aralık dışı eşiklerle kapalı-başarısız sözleşmesini atlatabilirdi.
  cfg <- pk_select_revalidate_config(cfg)
  library_index <- pk_select_library_index(library)

  # Seyreltme AÇIKÇA raporlanır: kullanıcı/operatör seçimin TAM ayrıntı yerine
  # daraltılmış metadata üzerinden yapıldığını görebilmelidir.
  seyreltme <- character(0)

  baglam <- NULL
  bitir <- function(karar, adaylar = character(0), a = NA_character_, b = NA_character_) {
    if (length(baglam$turns) && is.null(karar$effective_question) &&
        (!is.null(session) || length(baglam$source_filter) || !is.na(baglam$prior_query_id) || isTRUE(karar$invalid_reference) ||
         identical(karar$status, PK_SELECT_STATUS_MALFORMED)) &&
        karar$status %in% c(PK_SELECT_STATUS_TIMEOUT, PK_SELECT_STATUS_AUTH_ERROR,
                            PK_SELECT_STATUS_LLM_UNAVAILABLE, PK_SELECT_STATUS_MALFORMED)) {
      # Kapsam doğrulanmadıysa oturumda onaylanabilecek bir teklif bırakma.
      karar$chips <- list()
      if (!identical(karar$status, PK_SELECT_STATUS_AUTH_ERROR))
          karar$message_tr <- paste(karar$message_tr, "Önceki yanıtla bağlantıyı doğrulayamadım. İlgili kayıtları ve koşulları soruda belirtir misiniz?")
    }
    karar$candidate_ids <- adaylar
    karar$pass_a_status <- a
    karar$pass_b_status <- b
    if (length(seyreltme)) {
      karar$disclosures <- c(pk_select_operator_note(seyreltme),
                             karar$disclosures %||% character(0))
    }
    karar
  }

  if (!isTRUE(cfg$valid)) {
    return(bitir(pk_select_decide(NULL, character(0), library_index, cfg)))
  }

  payload <- pk_select_pass_a_payload(library, cfg)
  seyreltme <- pk_select_compaction_disclosure(
    payload$compaction, payload$chars, payload$budget
  )
  # Eksik katalog yanlış seçime yol açabileceğinden boş aday denetiminden önce reddedilir.
  if (length(payload$skipped)) {
    return(bitir(.pk_select_decision(
      PK_SELECT_STATUS_LIBRARY_ERROR,
      message_tr = paste0(
        "Analiz kütüphanesindeki bir yapılandırma sorunu yüzünden analiz ",
        "seçimi yapılamadı. Lütfen sistem yöneticinize bildirin."
      ),
      disclosures = sprintf(
        "Geçiş A yüküne alınamayan sorgular: %s",
        paste(utils::head(payload$skipped, 10L), collapse = ", ")
      )
    )))
  }

  if (!length(payload$ids)) {
    return(bitir(pk_select_decide(NULL, character(0), library_index, cfg)))
  }

  # En dar gösterim bile sığmıyorsa hiçbir sorguyu gizleme.
  if (isTRUE(payload$truncated)) {
    return(bitir(.pk_select_decision(
      PK_SELECT_STATUS_LIBRARY_ERROR,
      message_tr = paste0(
        "Analiz kütüphanesindeki bir yapılandırma sorunu yüzünden analiz ",
        "seçimi yapılamadı. Lütfen sistem yöneticinize bildirin."
      ),
      disclosures = sprintf(
        "Geçiş A yükü toplam bütçeyi aştı: %d / %d karakter (%d sorgu).",
        as.integer(payload$chars), as.integer(payload$budget), length(payload$ids)
      )
    )))
  }

  if (is.null(index)) index <- pk_retrieval_build_index(library)
  baglam <- pk_select_follow_up_context(
    chat_history, prior_query_id, payload$ids, cfg, user_prompt = user_prompt
  )
  yetenekler <- pk_select_capability_ids()

  gecis_a <- pk_select_run_pass_a(user_prompt, payload, baglam, cfg, session, llm_fn)
  if (!isTRUE(gecis_a$ok)) {
    # İptal, bekleyen teklifi tüketmez.
    if (identical(gecis_a$status, PK_SELECT_STATUS_CANCELLED)) {
      return(bitir(
        .pk_select_decision(
          PK_SELECT_STATUS_CANCELLED,
          message_tr = "Analiz kullanıcı tarafından iptal edildi.",
          disclosures = "Geçiş A sırasında istek kullanıcı tarafından durduruldu."
        ),
        character(0), gecis_a$status
      ))
    }
    return(bitir(
      .pk_select_pass_failure_decision(
        gecis_a$status, index, user_prompt, library_index, baglam
      ),
      character(0), gecis_a$status
    ))
  }

  aday_kimlikler <- pk_select_seed_candidates(
    gecis_a$ids, baglam$prior_query_id, cfg, library_ids = names(library_index)
  )
  adaylar <- lapply(aday_kimlikler, function(k) library_index[[k]])

  # Geçiş A uçarken gelen bir durdurma isteği, ikinci bir LLM çağrısını
  # başlatıp bir zaman aşımı süresi daha bloke etmemelidir.
  if (is.function(stop_check) && isTRUE(tryCatch(stop_check(), error = function(e) FALSE))) {
    return(bitir(
      .pk_select_decision(
        PK_SELECT_STATUS_CANCELLED,
        message_tr = "Analiz kullanıcı tarafından iptal edildi.",
        disclosures = "Geçiş B, iptal isteği nedeniyle başlatılmadı."
      ),
      aday_kimlikler, gecis_a$status
    ))
  }

  gecis_b <- pk_select_run_pass_b(
    user_prompt, adaylar, aday_kimlikler, baglam, cfg,
    session = session, llm_fn = llm_fn, capability_ids = yetenekler,
    library_index = library_index
  )

  if (!isTRUE(gecis_b$ok) &&
      identical(gecis_b$status, PK_SELECT_STATUS_CANCELLED)) {
    return(bitir(
      .pk_select_decision(
        PK_SELECT_STATUS_CANCELLED,
        message_tr = "Analiz kullanıcı tarafından iptal edildi.",
        disclosures = "Geçiş B sırasında istek kullanıcı tarafından durduruldu."
      ),
      aday_kimlikler, gecis_a$status, gecis_b$status
    ))
  }

  if (!isTRUE(gecis_b$ok) &&
      gecis_b$status %in% c(PK_SELECT_STATUS_TIMEOUT, PK_SELECT_STATUS_LLM_UNAVAILABLE,
                            PK_SELECT_STATUS_AUTH_ERROR, PK_SELECT_STATUS_LIBRARY_ERROR)) {
    karar <- .pk_select_pass_failure_decision(
      gecis_b$status, index, user_prompt, library_index, baglam,
      restrict_ids = setdiff(aday_kimlikler, gecis_b$excluded), error = gecis_b$error
    )
    karar$requirements <- gecis_b$requirements
    karar$missing_info <- gecis_b$missing_info
    karar$effective_question <- gecis_b$effective_question
    karar$intent <- gecis_b$intent
    karar$invalid_reference <- gecis_b$invalid_reference
    karar$chips <- Filter(function(cip) cip$id %in% setdiff(aday_kimlikler, gecis_b$excluded) &&
      is.null(pk_select_confirmed_gate(library_index[[cip$id]], cip$id, gecis_b$requirements)$decision), karar$chips)
    if (pk_select_strict_capability() && isTRUE(nzchar(gecis_b$missing_info, keepNA = TRUE))) karar$chips <- list()
    return(bitir(karar, aday_kimlikler, gecis_a$status, gecis_b$status))
  }

  tam <- gecis_b$effective_question
  if (is.null(gecis_b$excluded)) gecis_b$excluded <- pk_retrieval_excluded_ids(adaylar, user_prompt)
  uyum <- pk_retrieval_agreement(
    index, gecis_b$intent %||% user_prompt, gecis_b$id, cfg$recall_n,
    library = library, exclusion_prompt = gecis_b$intent %||% user_prompt
  )

  if (isTRUE(gecis_b$id %in% gecis_b$excluded)) {
    uyum$excluded_by_not_for <- TRUE
  }
  karar <- pk_select_decide(
    gecis_b, aday_kimlikler, library_index, cfg,
    lexical = uyum, capability_ids = yetenekler
  )

  # Bozuk yanıtın tanısını yalnızca operatöre ilet.
  if (identical(gecis_b$status, PK_SELECT_STATUS_MALFORMED)) {
    karar$disclosures <- c(
      pk_select_operator_note(PK_SELECT_MALFORMED_NOTE),
      karar$disclosures %||% character(0)
    )
  }

  if (isTRUE(gecis_b$blocks_clipped)) {
    karar$disclosures <- c(
      pk_select_operator_note(paste0(
        "Aday sütun metadata'sı seçim istemine sığması için kısaltıldı; ",
        "hiçbir aday listeden düşürülmedi."
      )),
      karar$disclosures %||% character(0)
    )
  }

  karar$intent <- gecis_b$intent
  karar$effective_question <- tam
  karar$missing_info <- gecis_b$missing_info
  bitir(karar, aday_kimlikler, gecis_a$status, gecis_b$status)
}

#' Geçiş başarısızlığını DOĞRU teşhisle karara çevir
#'
#' `malformed` bir KESİNTİ DEĞİLDİR: servis cevap verdi ama sözleşmeyi ihlal
#' etti. Bozulma kipi mesajı ("servise ulaşılamıyor") bu durumda operatörü
#' yanlış yere bakmaya iter ve istem/ayrıştırıcı gerilemesini gizler.
.pk_select_pass_failure_decision <- function(status, index, prompt, library_index,
                                             context, restrict_ids = NULL,
                                             error = NA_character_) {
  if (identical(status, PK_SELECT_STATUS_LIBRARY_ERROR)) {
    return(.pk_select_decision(
      PK_SELECT_STATUS_LIBRARY_ERROR,
      message_tr = paste0(
        "Analiz kütüphanesindeki bir yapılandırma sorunu yüzünden analiz ",
        "seçimi yapılamadı. Lütfen sistem yöneticinize bildirin."
      ),
      disclosures = if (is.na(error %||% NA_character_)) character(0) else pk_select_operator_note(error)
    ))
  }

  karar <- pk_select_degraded_decision(
    status, index, prompt, library_index,
    prior_query_id = context$prior_query_id,
    restrict_ids = restrict_ids
  )

  if (identical(status, PK_SELECT_STATUS_MALFORMED)) {
    karar$disclosures <- c(
      pk_select_operator_note(PK_SELECT_MALFORMED_NOTE),
      karar$disclosures
    )
  }

  karar
}
