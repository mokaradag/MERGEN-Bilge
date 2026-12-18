# app.R

# Bu, Shiny uygulaması için ana giriş noktasıdır.
# Gerekli dosyaları doğru sırayla yükler ve uygulamayı başlatır.

# safe_source() fonksiyonunu burada İLK olarak tanımla, herhangi bir dosya yüklenmeden önce.
# Önce mevcut ve çalışan source() yolunu dener.
# Yalnızca kaynak yükleme encoding/parse hatası verirse kontrollü bir yedek
# çözüm devreye girer ve dosya farklı kodlamalarla okunup parse edilmeye çalışılır.
required_boot_files <- c(
  "R/utils_safe_source.R",
  "R/utils_text_encoding.R",
  "R/bootstrap_log_path.R",
  "R/bootstrap_source_manifest.R",
  "R/config_source_manifest.R",
  "global.R",
  "ui.R",
  "server.R"
)

missing_boot_files <- required_boot_files[!file.exists(required_boot_files)]
if (length(missing_boot_files) > 0) {
  stop(sprintf(
    "Başlatma durduruldu. Eksik dosyalar: %s",
    paste(missing_boot_files, collapse = ", ")
  ))
}

boot_step <- function(step_name, expr) {
  tryCatch(
    force(expr),
    error = function(e) {
      stop(
        sprintf("Boot adımı başarısız [%s]: %s", step_name, conditionMessage(e)),
        call. = FALSE
      )
    }
  )
}

boot_step("utils_safe_source", {
  source("R/utils_safe_source.R", encoding = "UTF-8", local = globalenv())
})

boot_step("utils_text_encoding", {
  safe_source("R/utils_text_encoding.R", encoding = "UTF-8")
})

boot_step("bootstrap_log_path", {
  safe_source("R/bootstrap_log_path.R", encoding = "UTF-8")
})

boot_step("MERGEN_LOG_DIR", {
  normalize_mergen_log_dir_env(max_passes = 2L)
})

boot_step("bootstrap_source_manifest", {
  safe_source("R/bootstrap_source_manifest.R", encoding = "UTF-8")
})

boot_step("global.R", {
  safe_source("global.R", encoding = "UTF-8")
})

boot_step("ui.R", {
  safe_source("ui.R", encoding = "UTF-8")
})

boot_step("server.R", {
  safe_source("server.R", encoding = "UTF-8")
})

safe_add_resource_path <- function(prefix, directory) {
  if (!dir.exists(directory)) {
    warning(sprintf("Kaynak yolu atlandı; klasör bulunamadı: %s", directory))
    return(invisible(FALSE))
  }

  withCallingHandlers({
    shiny::addResourcePath(prefix, directory)
  }, warning = function(w) {
    if (grepl("already", conditionMessage(w), ignore.case = TRUE)) {
      invokeRestart("muffleWarning")
    }
  })

  invisible(TRUE)
}

# Harness www/ dışında kalır. Ağda yalnız iki açık opt-in ve koşuya özel
# 192-bit rastgele önekle sunulur; SSO ve uygulama yetkileri değişmez.
mergen_ux_smoke_prefix <- function(value = Sys.getenv("MERGEN_UX_SMOKE_PATH", "")) {
  if (!is.character(value) || length(value) != 1L || is.na(value)) return(NA_character_)
  if (identical(value, "")) return("smoke")  # yalnız loopback uyumluluğu
  if (nchar(value, type = "bytes") != 60L || !grepl("^__mergen_ux_[0-9a-f]{48}$", value)) return(NA_character_)
  value
}

mergen_ux_smoke_enabled <- function(host = Sys.getenv("MERGEN_HOST", "0.0.0.0")) {
  if (!is.character(host) || length(host) != 1L || is.na(host)) return(FALSE)
  host <- tolower(trimws(host))
  prefix <- mergen_ux_smoke_prefix()
  opt_in <- tolower(trimws(Sys.getenv("MERGEN_ENABLE_UX_SMOKE", ""))) %in% c("1", "true", "yes", "evet")
  if (!opt_in || is.na(prefix) || !nzchar(host)) return(FALSE)
  if (host %in% c("127.0.0.1", "localhost", "::1")) return(TRUE)
  identical(tolower(Sys.getenv("MERGEN_ALLOW_NETWORK_UX_SMOKE", "")), "true") &&
    !identical(prefix, "smoke")
}

mergen_register_ux_smoke_resource <- local({
  owned <- NULL
  function(enabled = mergen_ux_smoke_enabled(), owner = NULL) {
    # Tek aktif koşu korunur; yabancı temizlik o koşunun kaydını silemez.
    if (!is.null(owned$owner) && !identical(owned$owner, owner)) {
      if (isTRUE(enabled)) stop("Smoke resource is already owned by another app run.", call. = FALSE)
      return(invisible(FALSE))
    }
    # Yalnız bu uygulamanın kaydı temizlenir; başka kaynaklar süpürülmez.
    if (!is.null(owned) && owned$prefix %in% names(shiny::resourcePaths()) &&
        identical(shiny::resourcePaths()[[owned$prefix]], owned$directory)) {
      shiny::removeResourcePath(owned$prefix)
    }
    owned <<- NULL
    prefix <- mergen_ux_smoke_prefix()
    directory <- file.path("tests", "smoke")
    if (!isTRUE(enabled) || is.na(prefix) || !dir.exists(directory)) return(invisible(FALSE))
    if (prefix %in% names(shiny::resourcePaths())) {
      existing <- normalizePath(shiny::resourcePaths()[[prefix]], winslash = "/", mustWork = TRUE)
      target <- normalizePath(directory, winslash = "/", mustWork = TRUE)
      # Yeniden source etmek sahiplik vermez; koşucu yabancı kaydı devralamaz.
      if (is.null(owner) && identical(existing, target)) return(invisible(TRUE))
      stop("Smoke resource prefix is already registered.", call. = FALSE)
    }
    if (!isTRUE(safe_add_resource_path(prefix, directory))) return(invisible(FALSE))
    owned <<- list(prefix = prefix, directory = shiny::resourcePaths()[[prefix]], owner = owner)
    invisible(TRUE)
  }
})

if (dir.exists("www")) {
  for (subdir in list.dirs("www", recursive = FALSE, full.names = FALSE)) {
    safe_add_resource_path(subdir, file.path("www", subdir))
  }
  safe_add_resource_path("img", "www")
  mergen_register_ux_smoke_resource()
} else {
  warning("www klasörü bulunamadı; statik kaynaklar kaydedilmedi.")
}

validate_boot_state <- function(app_env = globalenv()) {
  if (!requireNamespace("shiny", quietly = TRUE)) {
    stop("Boot doğrulaması başarısız: shiny paketi yüklü değil.", call. = FALSE)
  }

  if (!exists("safe_source", envir = app_env, mode = "function", inherits = FALSE)) {
    stop("Boot doğrulaması başarısız: safe_source yüklenmedi.", call. = FALSE)
  }

  if (!exists("ui", envir = app_env, inherits = FALSE)) {
    stop("Boot doğrulaması başarısız: ui nesnesi yüklenmedi.", call. = FALSE)
  }

  ui_obj <- get("ui", envir = app_env, inherits = FALSE)
  # Shiny UI'si statik bir etiket nesnesi VEYA bir function(req) olabilir.
  # Kök sayfa HTML önbelleği (R/helpers_index_page_cache.R) açıkken `ui` bir
  # fonksiyondur; bu da geçerli bir Shiny UI sözleşmesidir.
  if (!is.function(ui_obj) &&
      !inherits(ui_obj, c("shiny.tag", "shiny.tag.list", "html"))) {
 	stop("Boot doğrulaması başarısız: ui nesnesi geçerli bir Shiny UI değil.", call. = FALSE)
  }

  if (!exists("server", envir = app_env, mode = "function", inherits = FALSE)) {
 	stop("Boot doğrulaması başarısız: server fonksiyonu yüklenmedi.", call. = FALSE)
  }

  invisible(TRUE)
}

.env_flag_is_true <- function(value, default = FALSE) {
  if (is.null(value) || length(value) == 0L || is.na(value[1])) {
    return(default)
  }

  norm <- tolower(trimws(as.character(value[1])))
  if (!nzchar(norm)) {
    return(default)
  }

  if (norm %in% c("1", "true", "t", "yes", "y", "on")) {
    return(TRUE)
  }

  if (norm %in% c("0", "false", "f", "no", "n", "off")) {
    return(FALSE)
  }

  default
}

.normalize_mergen_port <- function(value, default = 8009L) {
  port <- suppressWarnings(as.integer(trimws(as.character(value[1]))))

  if (is.na(port) || port < 1L || port > 65535L) {
    return(as.integer(default))
  }

  as.integer(port)
}

# 5. Uygulamayı çalıştır.
create_mergen_app <- function() {
  validate_boot_state()

  shiny::shinyApp(
    ui = ui,
    server = server,
    # Kök sayfa yönlendiricisi (R/helpers_app_http_routes.R) `/healthz` ve
    # `/readyz` yollarını da sunabilsin diye uiPattern genişletilir. Yardımcı
    # yoksa veya sağlık uç noktası kapalıysa varsayılan "/" davranışı korunur
    # (mevcut davranışla bayt-bayt aynı; yalnız "/", "/healthz", "/readyz" eşleşir,
    # statik kaynak yolları etkilenmez).
    uiPattern = if (exists("mergen_app_route_pattern", mode = "function")) {
      mergen_app_route_pattern()
    } else {
      "/"
    },
    onStart = function() {
      validate_boot_state()
      if (exists("mb_presence_initialize", mode = "function")) mb_presence_initialize()
      # İşlem-güvenli DB bağlantı havuzunu süreç ömrü boyunca BİR KEZ başlat.
      # Havuzlama varsayılan KAPALI; MERGEN_DB_POOL_ENABLED=TRUE değilse no-op'tur
      # (bulut/test/boot-smoke davranışı değişmez). Başlatma başarısızlığı boot'u
      # kırmaz (init_db_pool_once kendi içinde güvenli tryCatch kullanır).
      #
      # İSTİSNA — fail-fast: Operatör MERGEN_DB_POOL_FAIL_FAST=TRUE ile açıkça
      # "havuz kurulamazsa boot dursun" derse, init hatası YUTULMAZ ve boot
      # düşer (init_db_pool_once o modda stop() eder). Varsayılan (fail-open)
      # modda davranış birebir eskisidir: try(..., silent = TRUE) ile yutulur ve
      # uygulama doğrudan bağlantı yoluna düşer.
      if (exists("init_db_pool_once", mode = "function", inherits = TRUE)) {
        pool_fail_fast <- exists("db_pool_config", mode = "function", inherits = TRUE) &&
          isTRUE(db_pool_config()$fail_fast)
        if (isTRUE(pool_fail_fast)) {
          init_db_pool_once("primary")
        } else {
          try(init_db_pool_once("primary"), silent = TRUE)
        }
      }
      # Uygulama durduğunda havuzu temiz biçimde kapat. shinyApp()'in onStop
      # parametresi yoktur; uygulama-seviyesi durdurma kancası onStart içinde
      # shiny::onStop() ile kaydedilir.
      if (exists("close_db_pool_once", mode = "function", inherits = TRUE)) {
        shiny::onStop(function() {
          try(close_db_pool_once(), silent = TRUE)
        })
      }
      # İlk dosya özetinin bağımlılık taraması oturumlar gelmeden yapılır;
      # başarısız tarama yeniden denenir ve günlüğe yazılır.
      if (exists("file_summary_warm_dependencies", mode = "function", inherits = TRUE)) {
        isindi <- try(file_summary_warm_dependencies(), silent = TRUE)
        if (inherits(isindi, "try-error")) {
          cat("[STARTUP] UYARI: Dosya özeti bağımlılık ısıtması hata verdi:",
              conditionMessage(attr(isindi, "condition")), "\n")
        }
      }
      # İlk istemin gerçek SSE bağımlılık taraması da oturumlar gelmeden ısıtılır.
      if (exists("mergen_true_streaming_warm_dependencies", mode = "function", inherits = TRUE)) {
        sse_isindi <- try(mergen_true_streaming_warm_dependencies(), silent = TRUE)
        if (inherits(sse_isindi, "try-error")) {
          # Tanı metni log maskeleme sınırından geçer; maskeleme yoksa ham metin yazılmaz.
          cat("[STARTUP] UYARI: SSE bağımlılık ısıtması hata verdi:",
              if (exists("redacted_condition_message", mode = "function", inherits = TRUE))
                redacted_condition_message(attr(sse_isindi, "condition")) else "(ayrıntı gizlendi)", "\n")
        } else if (!isTRUE(sse_isindi)) {
          cat("[STARTUP] UYARI: SSE bağımlılık ısıtması tamamlanmadı; ilk istem taramayı kendisi yapacak.\n")
        }
      }
      # Önceki kapanışın takibi yeni ısıtma tercihinden bağımsızdır.
      if (exists(".MERGEN_CANCELLABLE_WORKERS") && isTRUE(.MERGEN_CANCELLABLE_WORKERS$retiring))
        mergen_stream_worker_release()
      if (exists("mergen_stream_worker_prepare", mode = "function") &&
          !mergen_env_flag("MERGEN_DISABLE_FUTURES")) {
        .MERGEN_CANCELLABLE_WORKERS$warming <- TRUE
        shiny::onStop(function() {
          .MERGEN_CANCELLABLE_WORKERS$warming <- FALSE
          mergen_stream_worker_release(shutdown = TRUE)
        })
        mergen_stream_worker_prepare()
      }
      if (exists("mergen_ai_warm_dependencies", mode = "function", inherits = TRUE)) {
        mergen_ai_warm_dependencies()
      }
    }
  )
}

run_mergen_app <- function(
  host = Sys.getenv("MERGEN_HOST", "0.0.0.0"),
  port = Sys.getenv("MERGEN_PORT", "8009"),
  launch.browser = interactive(),
  quiet = TRUE
) {
  validate_boot_state()
  # Ana uygulama sürecinde R JIT derleyicisi YALNIZCA bu üretim başlatma yolunda
  # kapatılır; app.R'yi kaynak olarak yükleyen test/araç süreçleri etkilenmez ve
  # runApp bitince önceki seviye geri yüklenir. Operatör R_ENABLE_JIT ile seviye
  # verdiyse ona uyulur. Binlerce uygulama kapanışı yeni süreçteki ilk oturumda
  # derleniyor ve ilk kullanıcıyı ~15 sn bekletiyordu; ölçümde sıcak etkileşimler
  # JIT kapalıyken yavaşlamadı. Kalıcı PSOCK işçileri etkilenmez.
  # Seviye her zaman BURADA uygulanır: üretim başlatıcısı depo .Renviron'unu R
  # JIT'i başlattıktan sonra okuyabilir; ortamda "0" olsa da süreç önceki
  # seviyede (çoğunlukla 3) kalıyordu. Geçersiz değer ölçülen varsayılana (0) düşer.
  jit_metni <- trimws(Sys.getenv("R_ENABLE_JIT", ""))
  jit_seviyesi <- if (jit_metni %in% c("0", "1", "2", "3")) as.integer(jit_metni) else 0L
  onceki_jit <- compiler::enableJIT(jit_seviyesi)
  on.exit(compiler::enableJIT(onceki_jit), add = TRUE)
  # Her söz geri çağrısında tüm çağrı yığınını biçimleyip özetlemek gönderimi
  # geciktiriyor. Açık hata ayıklama tercihini koru, çıkışta varsayılanı geri al.
  if (is.null(getOption("shiny.deepstacktrace"))) {
    onceki_iz <- options(shiny.deepstacktrace = FALSE)
    on.exit(options(onceki_iz), add = TRUE)
  }
  # Smoke kararı gerçek dinleme adresiyle yeniden verilir; runApp bitince kapanır.
  register_smoke <- mergen_register_ux_smoke_resource
  smoke_owner <- new.env(parent = emptyenv())
  register_smoke(enabled = mergen_ux_smoke_enabled(host), owner = smoke_owner)
  on.exit(register_smoke(enabled = FALSE, owner = smoke_owner), add = TRUE)

  port <- .normalize_mergen_port(port)

  shiny::runApp(
    create_mergen_app(),
    host = host,
    port = port,
    launch.browser = launch.browser,
    quiet = quiet
  )
}

auto_run <- .env_flag_is_true(
  Sys.getenv("MERGEN_RUN_APP", if (interactive()) "true" else "false"),
  default = interactive()
)

if (isTRUE(auto_run)) {
  run_mergen_app()
}
