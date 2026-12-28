# ==============================================================================
# Dosya Yolu: R/helpers_claude_code_session_persistence.R
# Açıklama: Bilge Yolaç çalışma alanı runtime'ı ile kalıcı oturum DB katmanı
#           (R/helpers_db_claude_code_sessions.R) arasındaki köprü.
#
# DB hataları canlı akışı kesmez. Yalnız redakte edilmiş araç verisi saklanır.
# Oturum bağını kesmek geçmişi silmez.

.cc_persist_log_warn <- function(...) {
  msg <- paste(..., collapse = " ")
  if (exists("log_warn", mode = "function", inherits = TRUE)) {
    log_warn(gsub("[{}]", "", msg))
  } else {
    warning(msg, call. = FALSE)
  }
  invisible(NULL)
}

# Sessiz güvenli değerlendirme: hata durumunda fallback döner; uyarı metni
# verilmişse loglar. Anonim tryCatch handler sayısını tek noktada toplar.
.cc_persist_try <- function(expr, fallback = NULL, uyari = NULL) {
  tryCatch(expr, error = function(e) {
    if (!is.null(uyari)) {
      .cc_persist_log_warn(uyari, conditionMessage(e))
    }
    fallback
  })
}

# Skaler karakter güvenli okuma: NULL/NA/uzunluk-0 girişlerde "" döner.
.cc_persist_chr <- function(x) {
  deger <- .cc_persist_try(as.character(x %||% "")[1], fallback = "")
  if (length(deger) != 1L || is.na(deger)) "" else deger
}


# Kalıcılaştırılan araç metinlerinde yaygın gizli değer desenlerini maskeleyerek
# transient tool çıktılarındaki anahtar/token/parola değerlerinin DB'ye çıplak
# yazılmasını engeller. Bu, en iyi çaba redaksiyonudur; raw stream ayrıca hiç
# saklanmaz.
.cc_persist_redact_secrets <- function(x) {
  metin <- .cc_persist_chr(x)
  if (!nzchar(metin)) {
    return(metin)
  }

  # `Authorization: Bearer <token>` biçiminde anahtar/değer deseni yalnızca
  # "Bearer" sözcüğünü maskeliyor, kimlik bilgisi olduğu gibi kalıyordu.
  # Şema deseni anahtar/değer deseninden ÖNCE uygulanır; sonra uygulanırsa
  # "Bearer" zaten maskelenmiş olur ve token hiç eşleşmez.
  # `{8,}` alt sınırı `Basic YTpi` gibi GEÇERLİ ama kısa kimlik bilgilerini
  # kaçırıyordu; genel anahtar/değer deseni yalnızca "Basic" sözcüğünü
  # maskeleyip token'ı olduğu gibi bırakıyordu. Artık KISA token da eşleşir:
  # ya 8+ karakter, ya da büyük harf/rakam/sembol içeren (base64 benzeri) bir
  # değer. Tamamen küçük harfli kısa sözcükler ("bearer yok") eşleşmez; aksi
  # hâlde sıradan düzyazı da maskelenip tanı değeri kayboluyordu.
  # ŞEMA yalnızca AÇIK yetkilendirme bağlamında maskelenir: satır başında,
  # `Authorization:` başlığından sonra ya da bir anahtar/değer ayracının
  # ardında. Serbest düzyazıdaki "basic function" gibi ifadeler sekiz karakter
  # kuralına takılıp `basic [[MERGEN-REDACTED]]` olarak kalıcılaşıyor ve geri
  # yüklenen oturum geçmişi geçerli içerik kaybediyordu.
  # AÇIK `Authorization:` başlığında token KOŞULSUZ maskelenir: bu bağlamda
  # düzyazı yanlış-pozitifi oluşamaz. Uzunluk/karakter-sınıfı sezgisi
  # `Authorization: Bearer abcdefg` (7 karakter, tamamı küçük harf) değerini
  # kaçırıyor ve kimlik bilgisi açık metin olarak DB'ye yazılıyordu.
  # BAŞLIK DEĞERİ AYNI SATIRIN SONUNA KADAR maskelenir. Tek bir ayraçla sınırlı
  # (`[^\\s,;]+`) desen yalnızca ŞEMADAN SONRAKİ İLK parçayı maskeliyordu:
  # `Authorization: Digest username="u", response="secret"` girdisinde
  # `response="secret"` AÇIK METİN olarak `cc_db_save_run()` üzerinden DB'ye
  # yazılıyordu (AWS imza parametreleri ve `Signature keyId=...,signature=...`
  # aynı biçimde sızıyordu). Kapanış TIRNAĞI tüketilmez: `-H "Authorization:
  # Bearer abc"` girdisinde kapanış tırnağı da yenildiğinde kalıcılaşan istem
  # kapanmamış tırnaklı bir argümana dönüşüyordu. Bu yüzden değer, BOŞLUK ya da
  # satır sonuyla biten bir tırnağın ÖNÜNDE durur (lookahead; tırnak tüketilmez).
  .cc_persist_baslik_degeri <- "[^\\r\\n]*?(?=([\"'])(?:[ \\t]|$)|[\\r\\n]|$)"

  # ŞEMA `bearer|basic` ile SINIRLI DEĞİLDİR: `Authorization: Token abc123`
  # gibi geçerli bir şemada genel anahtar/değer deseni `Token` sözcüğünü değer
  # sanıp maskeliyor ve `abc123` AÇIK METİN kalıyordu. RFC 7235 `token`
  # karakter kümesi kullanılır.
  .cc_persist_semasi <- "([!#$%&'*+.^_`|~A-Za-z0-9-]+)"

  # BAŞLIKSIZ `Bearer <token>` biçimi düzyazıyla karışabilir. Bu yüzden yalnızca
  # DESTEKLENEN TOKEN BİÇİMİ eşleşir: token karakterlerinden oluşur ve en az bir
  # büyük harf/rakam/sembol içerir. Gerçek taşıyıcı tokenlar (JWT, base64url,
  # onaltılık, `sk-`/`ghp_` önekli) bu koşulu her zaman sağlar; `Bearer
  # instrument` gibi tamamen küçük harfli düz sözcükler maskelenmez (aksi hâlde
  # geri yüklenen oturum geçmişi geçerli içerik kaybediyordu). AÇIK
  # `Authorization:` başlığında ise bu sezgi UYGULANMAZ, token koşulsuz
  # maskelenir.
  .cc_persist_kimlik_degeri <-
    "([A-Za-z0-9._~+/=-]*(?-i:[A-Z0-9._~+/=-])[A-Za-z0-9._~+/=-]*)"

  # AYIRICILAR AYNI SATIRLA SINIRLIDIR. PCRE'de `\s` SATIR SONUNU da eşler:
  # `"Authorization: required\nSonraki satır"` metninde şema grubu `required`
  # değerini, `\s+` satır sonunu, değer grubu ise SONRAKİ SATIRIN ilk sözcüğünü
  # yakalıyordu. Kalıcılaşan istem `Authorization: required [[MERGEN-REDACTED]]
  # satır` olup geri yüklenen oturum geçmişi geçerli içerik kaybediyordu.
  # `(?m)`: değer deseni `$` ile SATIR SONUNA kadar uzanır (çok satırlı metinde
  # yalnızca ilgili satır maskelenir).
  metin <- gsub(
    paste0("(?im)(authorization[ \\t]*[:=][ \\t]*)", .cc_persist_semasi, "[ \\t]+",
           "(?!\\[\\[MERGEN-REDACTED)", .cc_persist_baslik_degeri),
    "\\1\\2 [[MERGEN-REDACTED]]",
    metin,
    perl = TRUE
  )

  # BAŞLIK BAĞLAMINDAKİ `Bearer <token>` TAMAMEN KÜÇÜK HARFLİ olsa da maskelenir.
  # `.cc_persist_kimlik_degeri` en az bir büyük harf/rakam/sembol arar; bu yüzden
  # `Bearer abcdefghijkl` gibi geçerli ama tümüyle küçük harfli opak bir token
  # maskelenmiyor ve `cc_db_save_run()` onu AÇIK METİN olarak saklıyordu. Düzyazı
  # yanlış pozitifini önlemek için bağlam ZORUNLUDUR: token bir tırnak içinde ya
  # da `-H` seçeneğinden sonra gelmelidir. Düzyazıda "a Bearer instrument" bu
  # bağlamı sağlamaz ve etkilenmez.
  metin <- gsub(
    paste0("(?i)((?:-H[ \\t]+|[\"'])[ \\t]*)(bearer)[ \\t]+",
           "(?!\\[\\[MERGEN-REDACTED)([A-Za-z0-9._~+/=-]{8,})"),
    "\\1\\2 [[MERGEN-REDACTED]]",
    metin,
    perl = TRUE
  )

  # `Bearer` şeması tek başına da tek anlamlıdır; başlıksız token maskelenir.
  # Ayırıcı burada da aynı satırla sınırlıdır (bkz. yukarıdaki satır sonu notu).
  metin <- gsub(
    paste0("(?i)\\b(bearer)[ \\t]+", .cc_persist_kimlik_degeri),
    "\\1 [[MERGEN-REDACTED]]",
    metin,
    perl = TRUE
  )

  # Genel anahtar/değer deseni ZATEN maskelenmiş değeri yeniden işlemez. Aksi
  # hâlde `Authorization: Bearer [[MERGEN-REDACTED]]` metnindeki `Bearer`
  # sözcüğü de maskeleniyor ve sonuç `Authorization: [[MERGEN-REDACTED]] ...`
  # oluyordu (şema bilgisi kaybı + raporlanan bozuk çıktı).
  # GENEL DESENDE DE AYIRICI AYNI SATIRLA SINIRLIDIR. PCRE'de `\s` satır sonunu
  # eşlediği için `(\\s*[:=]\\s*)` bir satırı `token:` ile bitiren metinde SONRAKİ
  # SATIRIN ilk sözcüğünü değer sanıp maskeliyordu; kalıcılaşan `Prompt` /
  # `FinalOutput` değeri `token:\n[[MERGEN-REDACTED]] ...` olup geri yüklenen
  # oturum geçmişi geçerli içerik kaybediyordu (satır 102'deki başlık deseninde
  # bu sınır zaten uygulanmıştı).
  .cc_persist_anahtarlari <-
    "(api[_-]?key|token|secret|password|passwd|pwd|authorization|bearer)"

  # TIRNAK İÇİNDEKİ değer TAMAMEN maskelenir ve TIRNAKLAR KORUNUR. Genel desenin
  # `[^\\s,;]+` değer sınıfı boşlukta durduğu için
  # `password=<tırnak içinde boşluklu parola>` girdisinde yalnızca ilk parça
  # maskeleniyor, kimlik bilgisinin GERİ KALANI açık metin olarak
  # `cc_db_save_run()` üzerinden DB'ye yazılıyordu. Bu kural GENEL kuraldan ÖNCE
  # uygulanır; aksi hâlde genel desen ilk parçayı maskeleyip tırnak yapısını
  # bozuyordu.
  metin <- gsub(
    paste0("(?i)", .cc_persist_anahtarlari, "([ \\t]*[:=][ \\t]*)([\"'])",
           "(?!\\[\\[MERGEN-REDACTED)[^\\r\\n\"']*([\"'])"),
    "\\1\\2\\3[[MERGEN-REDACTED]]\\4",
    metin,
    perl = TRUE
  )

  desenler <- c(
    paste0(
      "(?i)", .cc_persist_anahtarlari,
      "([ \\t]*[:=][ \\t]*)",
      paste0("(?!", .cc_persist_semasi, "[ \\t]+\\[\\[MERGEN-REDACTED\\]\\])"),
      # Tırnaklı kural TARAFINDAN maskelenmiş değer yeniden işlenmez; aksi hâlde
      # tırnaklı maskelenmiş değerin açılış tırnağı değer sanılıp
      # tırnak yapısı bozuluyordu.
      "(?![\"']?\\[\\[MERGEN-REDACTED)",
      "([^\\s,;]+)"
    ),
    "(?i)(sk-[A-Za-z0-9_-]{12,})",
    "(?i)(gh[pousr]_[A-Za-z0-9_]{12,})",
    "(?i)(xox[baprs]-[A-Za-z0-9-]{12,})"
  )

  metin <- gsub(desenler[1], "\\1\\2[[MERGEN-REDACTED]]", metin, perl = TRUE)
  for (desen in desenler[-1]) {
    metin <- gsub(desen, "[[MERGEN-REDACTED]]", metin, perl = TRUE)
  }

  metin
}

# Uzun metinleri kalıcılaştırma öncesi açık işaretle kısaltır.
.cc_persist_kisalt <- function(x, sinir) {
  metin <- .cc_persist_chr(x)
  if (nchar(metin) > sinir) {
    metin <- paste0(substr(metin, 1L, sinir), "\n[[MERGEN-TRUNCATED]]")
  }
  metin
}

#' Kalıcılaştırma kullanılabilir mi? Sonucu rv üzerinde önbelleğe alır ve
#' kullanılamıyorsa oturum başına yalnızca bir kez uyarı loglar.
cc_persist_enabled <- function(rv) {
  mevcut <- .cc_persist_try(rv$claude_session_persistence_available)
  if (!is.null(mevcut)) {
    return(isTRUE(mevcut))
  }

  ok <- .cc_persist_try(
    exists("cc_db_claude_tables_available", mode = "function", inherits = TRUE) &&
      cc_db_claude_tables_available(),
    fallback = FALSE
  )

  rv$claude_session_persistence_available <- isTRUE(ok)

  if (!isTRUE(ok)) {
    .cc_persist_log_warn(
      "MB_ClaudeCode_Sessions/MB_ClaudeCode_Runs tabloları erişilebilir değil;",
      "Bilge Yolaç oturumları bu oturumda bellek-içi modda çalışacak.",
      "Kurulum: docs/sql/2026-07-bilge-yolac-sessions.sql"
    )
  }

  isTRUE(ok)
}

#' Aktif çalışma için kalıcı oturum kaydını garanti eder.
#'
#' İlk çalıştırmada MB_ClaudeCode_Sessions satırı oluşturur ve rv üzerine
#' bağlar; sonraki çalıştırmalarda mevcut kayıt kimliğini döndürür.
#' Başarısızlık çalıştırmayı ENGELLEMEZ (NULL döner).
cc_persist_session_begin <- function(rv,
                                     user_id,
                                     prompt,
                                     workdir = NULL,
                                     source_workdir = NULL,
                                     runtime_workdir = NULL,
                                     model = NULL,
                                     runtime_model = NULL,
                                     character_id = NULL) {
  if (!cc_persist_enabled(rv)) {
    return(NULL)
  }

  mevcut_id <- .cc_persist_try(if (!is.null(rv$active_request_id))
    rv$active_persist_record_id %||% rv$claude_session_record_id else rv$claude_session_record_id)
  owner_id <- .cc_persist_try(rv$claude_session_owner_id)
  if (!is.null(owner_id) && !identical(owner_id, user_id)) {
    cc_persist_detach_session(rv)
    mevcut_id <- NULL
    rv$active_persist_record_id <- NULL
  }
  if (!is.null(mevcut_id)) {
    rv$active_persist_record_id <- mevcut_id
    return(mevcut_id)
  }

  # Başlık 80 karaktere kadar DB'ye yazılır; prompt'un başındaki bir kimlik
  # bilgisi açık metin olarak kalıcılaşıyordu. Redaksiyon önce uygulanır.
  baslik <- cc_db_generate_session_title(.cc_persist_redact_secrets(prompt))

  kayit_id <- .cc_persist_try(
    cc_db_create_session(
      user_id = user_id,
      title = baslik,
      workdir = workdir,
      source_workdir = source_workdir,
      runtime_workdir = if (!isTRUE(cc_dogrudan_dizin(runtime_workdir, source_workdir, workdir))) runtime_workdir,
      model = model,
      runtime_model = runtime_model,
      character_id = character_id,
      metadata = list(created_from = "workbench")
    ),
    fallback = NULL,
    uyari = "Bilge Yolaç kalıcı oturum kaydı açılamadı:"
  )

  if (!is.null(kayit_id)) {
    rv$claude_session_record_id <- kayit_id
    rv$claude_session_owner_id <- user_id
    rv$active_persist_record_id <- kayit_id
    rv$claude_session_title <- baslik
    rv$claude_session_loaded <- FALSE
  }

  kayit_id
}

#' Aktif oturum bağını koparır; kalıcı geçmişe DOKUNMAZ.
#'
#' Çıktıyı Temizle, model değişimi ve workdir değişimi bu yolu kullanır:
#' bir sonraki çalıştırma yeni bir kalıcı oturum kaydı açar, eski kayıt
#' Oturumlar sayfasında erişilebilir kalır.
cc_persist_detach_session <- function(rv, model_degisti = FALSE) {
  # Kayıt ve sahibi tek bağdır; kayıt koparılınca eski sahip kimliği kalmaz.
  rv$claude_session_record_id <- NULL
  rv$claude_session_title <- NULL
  # Model seçimi, doğrulanmış proje ve kullanıcı koşulunu kaldırmaz.
  if (model_degisti && isTRUE(rv$claude_session_loaded)) return(invisible(TRUE))
  rv$claude_session_owner_id <- NULL
  rv$claude_session_loaded <- FALSE
  rv$claude_session_workdir <- NULL
  invisible(TRUE)
}

# Tek bir araç kullanımını kalıcılaştırma için küçültür.
.cc_persist_slim_one_tool <- function(arac, max_input_chars, max_result_chars) {
  girdi <- arac$input %||% list()
  girdi_slim <- list()

  if (is.list(girdi) && length(girdi)) {
    for (ad in names(girdi)) {
      deger <- girdi[[ad]]
      if (is.character(deger) || is.numeric(deger) || is.logical(deger)) {
        girdi_slim[[ad]] <- .cc_persist_kisalt(.cc_persist_redact_secrets(deger), max_input_chars)
      }
    }
  }

  list(
    name = .cc_persist_chr(arac$name),
    id = .cc_persist_chr(arac$id),
    input = girdi_slim,
    result = .cc_persist_kisalt(.cc_persist_redact_secrets(arac$result %||% ""), max_result_chars)
  )
}

#' Araç kullanımı listesini kalıcılaştırma için küçültür: yalnızca ad, girdi
#' (uzun stringler kısaltılır) ve kısaltılmış sonuç metni saklanır.
cc_persist_slim_tool_uses <- function(tool_uses,
                                      max_input_chars = 2000L,
                                      max_result_chars = 4000L) {
  if (is.null(tool_uses) || !length(tool_uses)) {
    return(list())
  }

  lapply(
    tool_uses,
    .cc_persist_slim_one_tool,
    max_input_chars = max_input_chars,
    max_result_chars = max_result_chars
  )
}

# Tek bir üretilen dosya kaydını güvenli metadata alanlarına indirger.
.cc_persist_slim_one_download <- function(dosya) {
  list(
    display_name = .cc_persist_chr(dosya$display_name %||% dosya$download_name),
    download_name = .cc_persist_chr(dosya$download_name),
    download_path = .cc_persist_chr(dosya$download_path),
    url = .cc_persist_chr(dosya$url),
    size = suppressWarnings(as.numeric(dosya$size %||% NA_real_)[1]),
    size_label = .cc_persist_chr(dosya$size_label)
  )
}

#' Üretilen dosya kayıtlarını kalıcılaştırma için küçültür: yalnızca güvenli
#' metadata alanları saklanır (ikili içerik asla saklanmaz).
cc_persist_slim_downloads <- function(downloads) {
  if (is.null(downloads) || !length(downloads)) {
    return(list())
  }

  lapply(downloads, .cc_persist_slim_one_download)
}

#' Akış tamamlandığında çalıştırmayı kalıcılaştırır ve oturum başlığını günceller.
#'
#' Başarılı VE başarısız çalıştırmalar kaydedilir. Persist hatası kullanıcıya
#' görünen canlı yanıtı asla etkilemez.
cc_persist_run_result <- function(rv,
                                  env,
                                  status,
                                  final_output = "",
                                  exit_code = NULL,
                                  duration = NULL,
                                  tool_uses = list(),
                                  downloads = list(),
                                  cli_session_id = NULL) {
  kayit_id <- if ((is.environment(env) && exists("persist_record_id", envir = env, inherits = FALSE)) ||
                    (!is.environment(env) && "persist_record_id" %in% names(env))) {
    .cc_persist_try(env$persist_record_id)
  } else {
    .cc_persist_try(rv$active_persist_record_id %||% rv$claude_session_record_id)
  }
  if (is.null(kayit_id) || !cc_persist_enabled(rv)) {
    return(invisible(FALSE))
  }

  sonuc <- .cc_persist_try({
    # env$tum_satirlar ham stream-json payload'ıdır ve tool-result içeriğinde
    # env/.Renviron/komut çıktısı gibi gizli değerler bulunabilir. MB_ClaudeCode
    # tablo sözleşmesi gereği bu transient ham akış DB'ye yazılmaz; yalnızca
    # redakte edilmiş/kısaltılmış tool metadata'sı saklanır.
    run_id <- cc_db_save_run(
      session_record_id = kayit_id,
      prompt = .cc_persist_redact_secrets(
        .cc_persist_try(env$prompt, fallback = "")
      ),
      final_output = .cc_persist_redact_secrets(final_output),
      status = status,
      exit_code = exit_code,
      duration_seconds = duration,
      tool_uses = cc_persist_slim_tool_uses(tool_uses),
      generated_downloads = cc_persist_slim_downloads(downloads),
      raw_stream_jsonl = NULL
    )

    kaynak_dizin <- .cc_persist_try(env$kaynak_calisma_dizini)
    runtime_dizin <- .cc_persist_try(env$calisma_dizini)

    cc_db_update_session_resume_state(
      session_record_id = kayit_id,
      cli_session_id = cli_session_id,
      workdir = kaynak_dizin %||% runtime_dizin,
      source_workdir = kaynak_dizin,
      runtime_workdir = if (!isTRUE(cc_dogrudan_dizin(runtime_dizin, kaynak_dizin, kaynak_dizin))) runtime_dizin,
      runtime_model = .cc_persist_try(rv$current_runtime_model),
      status = status,
      user_id = .cc_persist_try(env$user_id)
    )

    !is.null(run_id)
  },
  fallback = FALSE,
  uyari = "Bilge Yolaç çalıştırması kalıcılaştırılamadı:")

  invisible(isTRUE(sonuc))
}


.cc_hydrate_safe_output_html <- function(run_output, format_output_fn = NULL) {
  ham <- .cc_persist_chr(run_output)
  if (!nzchar(ham)) {
    return("")
  }

  # Ham HTML HER DURUMDA önce güvenli markdown'a kaçışlanır. cc-hydrate-session
  # -> addMessage(innerHTML) yolu depolanmış markup'ı çalıştırılabilir HTML
  # olarak yeniden canlandırmamalıdır (XSS sınırı, CLAUDE.md 1C). Kaçışlama
  # yalnızca < ve > karakterlerini dönüştürür; meşru markdown (başlık, kalın,
  # kod bloğu) korunur.
  guvenli_markdown <- if (exists("mergen_escape_raw_html_for_markdown", mode = "function", inherits = TRUE)) {
    mergen_escape_raw_html_for_markdown(ham)
  } else {
    gsub(">", "&gt;", gsub("<", "&lt;", ham, fixed = TRUE), fixed = TRUE)
  }

  # Biçimleyici verilmişse (üretimde format_claude_code_output) kaçışlanmış
  # markdown ile uygulanır. Böylece hidrasyon, canlı yanıt yolundaki aynı
  # markdown görünümünü üretir; ancak ham HTML zaten etkisizleştirilmiştir.
  # Bu, izole test/debug yüklemelerinde ve tam süitte (render_safe_markdown_html
  # yüklüyken) tutarlı davranır.
  if (is.function(format_output_fn)) {
    return(.cc_persist_try(
      format_output_fn(guvenli_markdown),
      fallback = htmltools::htmlEscape(ham)
    ))
  }

  # Biçimleyici verilmemişse güvenli markdown renderer'a düş.
  if (exists("render_safe_markdown_html", mode = "function", inherits = TRUE)) {
    return(.cc_persist_try(
      render_safe_markdown_html(ham),
      fallback = htmltools::htmlEscape(ham)
    ))
  }

  htmltools::htmlEscape(ham)
}

#' Kayıtlı bir oturumdan çalışma alanı hidrasyon planı üretir (test edilebilir).
#'
#' @param record cc_db_load_session() çıktısı: list(session=..., runs=df)
#' @param format_output_fn Asistan çıktısı HTML biçimleyici
#' @param tool_uses_html_fn Araç kullanımı HTML biçimleyici
#' @param downloads_html_fn İndirme kartı HTML biçimleyici
#' @param dir_exists_fn Dizin varlık kontrolü (test enjeksiyonu için)
#' @param file_exists_fn Dosya varlık kontrolü (test enjeksiyonu için)
#' @return list(messages, conversation_context, resume, workdir_restore,
#'              warnings, title)
cc_session_hydration_plan <- function(record,
                                      format_output_fn = NULL,
                                      tool_uses_html_fn = NULL,
                                      downloads_html_fn = NULL,
                                      dir_exists_fn = cc_session_local_exists,
                                      file_exists_fn = file.exists,
                                      user_id = NULL, verified_network = character()) {
  bos_plan <- list(
    messages = list(),
    conversation_context = list(),
    resume = list(ok = FALSE, cli_session_id = NULL, runtime_workdir = NULL,
                  source_workdir = NULL, reason = "kayit_yok"),
    workdir_restore = NULL,
    warnings = character(0),
    title = NULL
  )

  if (is.null(record$session)) return(bos_plan)

  oturum <- record$session
  runs <- record$runs

  cli_id <- .cc_persist_chr(oturum$ClaudeCliSessionID)
  runtime_dir <- .cc_persist_chr(oturum$RuntimeWorkdir)
  source_dir <- .cc_persist_chr(oturum$SourceWorkdir)
  workdir <- .cc_persist_chr(oturum$Workdir)

  uyarilar <- character(0)

  # --- Devam (resume) güvenlik kontrolü -------------------------------------
  workdir_aday <- if (nzchar(source_dir)) source_dir else workdir
  # Liste doğrulaması yalnız aynı kaydın aynı CLI ve dizinleri için geçerli.
  dogrulandi <- is.data.frame(verified_network)
  if (dogrulandi) {
    i <- match(.cc_persist_chr(oturum$ClaudeSessionRecordID), verified_network$ClaudeSessionRecordID)
    proje_var <- !is.na(i) && identical(verified_network$kaynak[i], workdir_aday) &&
      identical(.cc_persist_chr(verified_network$ClaudeCliSessionID[i]), cli_id) &&
      identical(.cc_persist_chr(verified_network$RuntimeWorkdir[i]), runtime_dir)
  } else {
    proje_var <- nzchar(workdir_aday) && (workdir_aday %in% verified_network ||
      isTRUE(.cc_persist_try(dir_exists_fn(workdir_aday), fallback = FALSE)))
  }
  if (cc_dogrudan_dizin(runtime_dir, source_dir, workdir)) runtime_dir <- ""
  workdir_restore <- if (proje_var) workdir_aday else NULL
  resume_ok <- !isTRUE(as.logical(oturum$IsDeleted)) && nzchar(trimws(cli_id)) && proje_var &&
    (!nzchar(runtime_dir) || ((if (dogrulandi) isTRUE(verified_network$devam[i]) else
      isTRUE(.cc_persist_try(dir_exists_fn(runtime_dir), FALSE))) &&
      cc_session_runtime_ready(runtime_dir, user_id)))

  resume <- list(
    ok = isTRUE(resume_ok),
    cli_session_id = if (isTRUE(resume_ok)) cli_id else NULL,
    runtime_workdir = if (isTRUE(resume_ok) && nzchar(runtime_dir)) runtime_dir else NULL,
    source_workdir = if (isTRUE(resume_ok) && nzchar(source_dir)) source_dir else NULL,
    reason = if (isTRUE(resume_ok)) {
      "uygun"
    } else if (!nzchar(cli_id)) {
      "cli_oturum_kimligi_yok"
    } else {
      "calisma_dizini_bulunamadi"
    }
  )

  if (!proje_var) {
    uyarilar <- "Proje dizini bulunamadı. Yalnızca geçmiş görüntülenebilir. Klasörü geri getirip oturumu yeniden açın veya yeni oturum başlatın."
  } else if (nzchar(cli_id) && !resume_ok) {
    uyarilar <- "Önceki çalışma alanı kullanılamıyor. Geçmiş korunur, takip soruları yeni bir CLI oturumu başlatacak."
  }

  # --- Mesaj yeniden oynatma planı -------------------------------------------
  mesajlar <- list()
  baglam <- list()

  if (is.data.frame(runs) && nrow(runs) > 0L) {
    for (i in seq_len(nrow(runs))) {
      run_prompt <- .cc_persist_chr(runs$Prompt[i])
      run_output <- .cc_persist_chr(runs$FinalOutput[i])
      run_status <- .cc_persist_chr(runs$Status[i])
      run_zaman <- .cc_persist_chr(runs$CreatedAt[i])
      run_sure <- suppressWarnings(as.numeric(runs$DurationSeconds[i]))

      zaman_etiketi <- if (nchar(run_zaman) >= 16L) {
        substr(run_zaman, 1L, 16L)
      } else {
        run_zaman
      }

      mesajlar[[length(mesajlar) + 1L]] <- list(
        type = "user",
        content = htmltools::htmlEscape(run_prompt),
        timestamp = zaman_etiketi
      )

      baglam[[length(baglam) + 1L]] <- list(role = "user", content = run_prompt)

      arac_html <- ""
      if ("ToolUsesJson" %in% names(runs)) {
        arac_html <- .cc_hydrate_tool_uses_html(
          runs$ToolUsesJson[i],
          tool_uses_html_fn = tool_uses_html_fn
        )
      }

      indirme_html <- ""
      if ("GeneratedDownloadsJson" %in% names(runs)) {
        indirme_html <- .cc_hydrate_downloads_html(
          runs$GeneratedDownloadsJson[i],
          downloads_html_fn = downloads_html_fn,
          file_exists_fn = file_exists_fn,
          user_id = user_id
        )
      }

      if (identical(run_status, "failed")) {
        mesajlar[[length(mesajlar) + 1L]] <- list(
          type = "error",
          content = paste0(htmltools::htmlEscape(run_output), indirme_html),
          toolContent = arac_html,
          timestamp = zaman_etiketi
        )
        next
      }

      icerik <- .cc_hydrate_safe_output_html(
        run_output,
        format_output_fn = format_output_fn
      )

      mesajlar[[length(mesajlar) + 1L]] <- list(
        type = "assistant",
        content = paste0(icerik, indirme_html),
        toolContent = arac_html,
        timestamp = zaman_etiketi,
        duration = if (!is.na(run_sure)) run_sure else NULL
      )

      baglam[[length(baglam) + 1L]] <- list(role = "assistant", content = run_output)
    }
  }

  list(
    messages = mesajlar,
    conversation_context = baglam,
    resume = resume,
    workdir_restore = workdir_restore,
    warnings = uyarilar,
    title = .cc_persist_chr(oturum$SessionTitle)
  )
}

# Ağ paylaşımının varlığı yalnız işçide denetlenir. Doğrulanmamış bir
# kaynak ana döngüde yeni bir dosya sistemi çağrısına yol açmaz.
cc_session_local_exists <- function(path, yalniz_yol = FALSE) {
  yol <- chartr("\\", "/", path)
  yerel <- !startsWith(yol, "//") & !(.Platform$OS.type == "windows" & startsWith(yol, "/"))
  if (yalniz_yol) return(yerel)
  .Platform$OS.type != "windows" && yerel && dir.exists(path)
}

# Eski doğrudan kayıtta üç dizin de aynıdır. Yönetilen kök bu istisnaya girmez.
cc_dogrudan_dizin <- function(rt, kaynak, dizin) {
  !is.na(rt) & nzchar(rt) & !is.na(kaynak) & !is.na(dizin) & rt == kaynak & rt == dizin &
    !grepl("(^|/)user_[^/]+/run_[^/]+(/|$)", chartr("\\", "/", rt), ignore.case = TRUE)
}

cc_session_row_resumable <- function(row, user_id = NULL, dir_exists_fn = cc_session_local_exists) {
  if (is.null(row) || isTRUE(as.logical(row$IsDeleted)) ||
      !nzchar(trimws(.cc_persist_chr(row$ClaudeCliSessionID)))) return(FALSE)
  kaynak <- .cc_persist_chr(row$SourceWorkdir)
  if (!nzchar(kaynak)) kaynak <- .cc_persist_chr(row$Workdir)
  if (!nzchar(kaynak) || !isTRUE(.cc_persist_try(dir_exists_fn(kaynak), FALSE))) return(FALSE)
  rt <- .cc_persist_chr(row$RuntimeWorkdir)
  !nzchar(rt) || cc_dogrudan_dizin(rt, .cc_persist_chr(row$SourceWorkdir), .cc_persist_chr(row$Workdir)) ||
    (!is.null(user_id) && isTRUE(.cc_persist_try(dir_exists_fn(rt) &&
    cc_session_runtime_ready(rt, user_id), FALSE)))
}

cc_session_runtime_ready <- function(yol, uid) {
  if (is.null(uid) || !cc_session_local_exists(yol, TRUE)) return(FALSE)
  if (.Platform$OS.type == "windows") yol <- chartr("\\", "/", yol)
  yol <- sub("/+$", "", yol)
  isTRUE(try(cc_runtime_handoff_eligible(yol, uid) &&
    !cc_runtime_has_foreign_lease(yol, ""), silent = TRUE))
}

# Aynı proje ve çalışma alanı bir yenilemede yalnız bir kez doğrulanır.
cc_session_eligible_ids <- function(aday, uid, kok) {
  kaynak <- aday$SourceWorkdir
  bos <- is.na(kaynak) | kaynak == ""
  kaynak[bos] <- aday$Workdir[bos]
  projeler <- unique(kaynak[!is.na(kaynak) & nzchar(kaynak)])
  rt <- aday$RuntimeWorkdir
  rt[cc_dogrudan_dizin(rt, aday$SourceWorkdir, aday$Workdir)] <- ""
  alanlar <- unique(rt[!is.na(rt) & nzchar(rt)])
  if (is.null(kok)) {
    # Windows sürücü harfleri ağ paylaşımı olabilir.
    if (.Platform$OS.type == "windows" || length(alanlar) || length(projeler) > 2L || any(!cc_session_local_exists(projeler, TRUE))) return(NULL)
  } else {
    eski <- options(stats::setNames(list(kok), CC_RUNTIME_OWNER_BASE_OPTION))
    on.exit(options(eski), add = TRUE)
  }
  mevcut <- projeler[dir.exists(projeler)]
  uygun <- vapply(alanlar, cc_session_runtime_ready, logical(1), uid = uid)
  aday$kaynak <- kaynak
  aday$devam <- is.na(rt) | !nzchar(rt) | rt %in% alanlar[uygun]
  cli <- aday$ClaudeCliSessionID
  gecmis <- if (is.null(cli)) TRUE else is.na(cli) | !nzchar(trimws(cli))
  list(ids = aday$ClaudeSessionRecordID[kaynak %in% mevcut & aday$devam & !gecmis],
       ag = aday[kaynak %in% mevcut, , drop = FALSE])
}

# Kalıcı ToolUsesJson metnini güvenli HTML'e çevirir; hata olursa boş döner.
.cc_hydrate_tool_uses_html <- function(tool_uses_json, tool_uses_html_fn = NULL) {
  json_metin <- .cc_persist_chr(tool_uses_json)
  if (!nzchar(json_metin) || identical(json_metin, "[]")) {
    return("")
  }

  arac_listesi <- .cc_persist_try(
    jsonlite::fromJSON(json_metin, simplifyVector = FALSE)
  )

  if (is.null(arac_listesi) || !length(arac_listesi)) {
    return("")
  }

  fmt <- tool_uses_html_fn
  if (!is.function(fmt) &&
      exists("format_tool_uses_html_enhanced", mode = "function", inherits = TRUE)) {
    fmt <- format_tool_uses_html_enhanced
  }

  if (!is.function(fmt)) {
    return("")
  }

  .cc_persist_try(fmt(arac_listesi), fallback = "")
}

# Geri yüklenen indirme dosyasının kullanıcıya ait indirme kökünde olduğunu doğrular.
.cc_download_path_owned_by_user <- function(yol, user_id) {
  if (is.null(user_id) || !nzchar(yol)) return(FALSE)
  uid <- as.character(user_id)[1]
  if (is.na(uid) || !nzchar(uid)) return(FALSE)

  kok_ana <- if (exists("get_claude_code_download_root", mode = "function", inherits = TRUE)) {
    .cc_persist_try(get_claude_code_download_root(), fallback = "")
  } else {
    as.character(getOption("mergen.claude_code_download_root",
                           file.path(getwd(), "bilge_yolac_downloads")) %||% "")[1]
  }
  if (!nzchar(kok_ana)) return(FALSE)
  kullanici_kok <- file.path(kok_ana, paste0("user_", uid))

  yol_norm <- gsub("\\\\", "/", normalizePath(yol, winslash = "/", mustWork = FALSE), fixed = TRUE)
  kok_norm <- sub("/+$", "", gsub("\\\\", "/", normalizePath(kullanici_kok, winslash = "/", mustWork = FALSE), fixed = TRUE))
  if (grepl("(^|/)\\.\\.(/|$)", yol_norm)) return(FALSE)

  esles <- if (.Platform$OS.type == "windows") {
    startsWith(tolower(yol_norm), paste0(tolower(kok_norm), "/"))
  } else {
    startsWith(yol_norm, paste0(kok_norm, "/"))
  }
  if (!isTRUE(esles)) return(FALSE)

  if (exists("cc_path_is_reparse_link", mode = "function", inherits = TRUE)) {
    if (isTRUE(.cc_persist_try(cc_path_is_reparse_link(yol), fallback = TRUE)) ||
        isTRUE(.cc_persist_try(cc_path_is_reparse_link(dirname(yol)), fallback = TRUE))) {
      return(FALSE)
    }
  }
  TRUE
}

# Kalıcı GeneratedDownloadsJson metnini indirme kartlarına çevirir; yalnızca
# kullanıcıya ait indirme kökünde ve fiziksel olarak hala var olan dosyalar için
# kart üretir.
.cc_hydrate_downloads_html <- function(downloads_json,
                                       downloads_html_fn = NULL,
                                       file_exists_fn = file.exists,
                                       user_id = NULL) {
  json_metin <- .cc_persist_chr(downloads_json)
  if (!nzchar(json_metin) || identical(json_metin, "[]")) {
    return("")
  }

  indirmeler <- .cc_persist_try(
    jsonlite::fromJSON(json_metin, simplifyVector = FALSE)
  )

  if (is.null(indirmeler) || !length(indirmeler)) {
    return("")
  }

  mevcutlar <- list()
  for (dosya in indirmeler) {
    yol <- .cc_persist_chr(dosya$download_path)
    if (!nzchar(yol)) next
    if (!.cc_download_path_owned_by_user(yol, user_id)) next
    if (isTRUE(.cc_persist_try(file_exists_fn(yol), fallback = FALSE))) {
      mevcutlar[[length(mevcutlar) + 1L]] <- dosya
    }
  }

  if (!length(mevcutlar)) {
    return("")
  }

  fmt <- downloads_html_fn
  if (!is.function(fmt) &&
      exists("format_claude_code_generated_downloads_html", mode = "function", inherits = TRUE)) {
    fmt <- format_claude_code_generated_downloads_html
  }

  if (!is.function(fmt)) {
    return("")
  }

  .cc_persist_try(fmt(mevcutlar), fallback = "")
}
