# ==============================================================================
# Dosya Yolu: tests/testthat/test-claude-code-run-prepare-behavior.R
# Açıklama: Bilge Yolaç bloklamayan çalıştırma hattının davranış sözleşmesi:
#           izole runtime düzeni, klasörün tamamının kopyalanmaması, yalnızca
#           gerekli girdilerin aktarılması, yalnızca değişen çıktıların geri
#           yazılması, yol kaçış korumaları, eşzamanlı doküman destek dizini
#           izolasyonu, stale hazırlık geri çağrısı koruması ve ana Shiny
#           sürecinin bloke olmaması.
#           Çevrimdışı ve deterministiktir; gerçek DB/LLM/CLI/tarayıcı yoktur.
# ==============================================================================

.cc_prepare_env <- function() {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  yukle_calisma_alani_kilidi(env)

  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$log_info <- function(...) invisible(NULL)
  env$log_warn <- function(...) invisible(NULL)
  env$log_error <- function(...) invisible(NULL)
  env$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  env$normalize_mcp_path <- function(path, must_exist = FALSE) {
    normalizePath(path, winslash = "/", mustWork = must_exist)
  }

  for (dosya in c(
    "config_claude_code.R",
    "helpers_claude_code_bounded_scan.R",
    "helpers_claude_code_input_matching.R",
    "helpers_claude_code_runtime_prepare.R",
    # Lease/temizlik kilidi manifestte output_sync'ten ÖNCE yüklenir.
    "helpers_claude_code_runtime_lease.R",
    "helpers_claude_code_output_sync.R",
    "helpers_claude_code_runtime_resolver.R",
    "helpers_claude_code_runtime_workdir.R"
  )) {
    source(file.path(repo_root, "R", dosya), encoding = "UTF-8", local = env)
  }

  # Test platformu Windows olmasa da izole runtime dalı sözleşme olarak
  # doğrulanır.
  env$is_problematic_windows_workdir <- function(path) TRUE

  env
}

.cc_prepare_source_dir <- function(dosya_sayisi = 8L) {
  kok <- withr::local_tempdir(.local_envir = parent.frame())

  for (i in seq_len(dosya_sayisi)) {
    writeLines("veri", file.path(kok, sprintf("kaynak%02d.txt", i)), useBytes = TRUE)
  }

  dir.create(file.path(kok, "alt"))
  writeLines("alt", file.path(kok, "alt", "altdosya.txt"), useBytes = TRUE)

  kok
}

.cc_read_prepare_text <- function(path) {
  repo_root <- resolve_repo_root_for_tests()
  full_path <- file.path(repo_root, path)

  size <- suppressWarnings(file.info(full_path)$size[1])
  if (is.na(size) || size <= 0) {
    # BOŞ DOSYA DA VACUOUS GEÇİRİR: bu dosyalardaki taramaların çoğu
    # `expect_false(grepl(...))` biçimindedir ve boş dize hepsini karşılar.
    stop(sprintf("Kaynak dosya BOŞ ya da okunamıyor: %s", full_path), call. = FALSE)
  }

  con <- file(full_path, open = "rb")
  on.exit(close(con), add = TRUE)

  raw_data <- readBin(con, what = "raw", n = size)
  txt <- suppressWarnings(
    iconv(list(raw_data), from = "UTF-8", to = "UTF-8", sub = "byte")[[1]]
  )

  if (is.na(txt)) txt <- ""
  enc2utf8(gsub("\\r\\n?|\\r", "\n", txt, perl = TRUE))
}

# ------------------------------------------------------------------------------
# İZOLE RUNTIME DÜZENİ VE GİRDİ SEÇİMİ
# ------------------------------------------------------------------------------

test_that("büyük klasör sınırsız özyinelemeli file.copy ile kopyalanmaz", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(30L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "buyuk-klasor",
    prompt = "kaynak03.txt dosyasını incele",
    limits = list(auto_select_max_files = 3)
  )

  aktarilan <- list.files(sonuc$layout$input, recursive = TRUE)

  expect_true(isTRUE(sonuc$mirrored))
  expect_equal(aktarilan, "kaynak03.txt")
  expect_lt(length(aktarilan), 30L)
})

test_that("yalnızca gerekli girdi dosyaları runtime input klasörüne kopyalanır", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(6L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "gerekli-girdi",
    prompt = "alt/altdosya.txt içeriğini özetle"
  )

  aktarilan <- list.files(sonuc$layout$input, recursive = TRUE)

  expect_equal(aktarilan, "alt/altdosya.txt")
  expect_equal(sonuc$selection$selection_mode, "prompt")
})

test_that("prompt hiçbir dosyaya işaret etmediğinde otomatik seçim sınırlıdır", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(20L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "otomatik",
    prompt = "bu klasörü genel olarak degerlendir",
    limits = list(auto_select_max_files = 4, max_input_files = 40)
  )

  aktarilan <- list.files(sonuc$layout$input, recursive = TRUE)

  expect_equal(sonuc$selection$selection_mode, "auto")
  expect_equal(length(aktarilan), 4L)
})

test_that("takip eden çağrı kaynak klasörü yeniden aynalamaz", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(5L)

  ilk <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "ilk",
    prompt = "kaynak01.txt incele"
  )

  # Takip eden soruda kaynak klasöre yeni dosyalar eklenir; yalnızca gerekli
  # olan tazelenmelidir.
  for (i in 1:10) {
    writeLines("yeni", file.path(kaynak, sprintf("sonradan%02d.txt", i)), useBytes = TRUE)
  }

  ikinci <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "ikinci",
    existing_runtime_workdir = ilk$runtime_workdir,
    prompt = "kaynak02.txt incele"
  )

  aktarilan <- list.files(ikinci$layout$input, recursive = TRUE)

  expect_true(isTRUE(ikinci$reused))
  expect_identical(ikinci$runtime_workdir, ilk$runtime_workdir)
  expect_true("kaynak02.txt" %in% aktarilan)
  expect_false(any(grepl("^sonradan", aktarilan)))
})

test_that("küçük yerel klasörlerde mevcut davranış korunur", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(3L)

  # Problemli olmayan (yerel, ASCII) yol: izole runtime alanı kurulmaz,
  # Claude doğrudan kaynak dizinde çalışır ve hiçbir kopyalama yapılmaz.
  env$is_problematic_windows_workdir <- function(path) FALSE

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "yerel",
    prompt = "kaynak01.txt incele"
  )

  expect_false(isTRUE(sonuc$mirrored))
  expect_null(sonuc$layout)
  expect_equal(sonuc$runtime_workdir, sonuc$source_workdir)
  expect_false(dir.exists(file.path(kaynak, "input")))
  expect_false(dir.exists(file.path(kaynak, "output")))
})

test_that("Türkçe/Unicode dosya adları girdi aktarımında korunur", {
  env <- .cc_prepare_env()
  kaynak <- withr::local_tempdir()

  turkce <- "Türkçe_çalışma_özeti_İstanbul.txt"
  writeLines("veri", file.path(kaynak, turkce), useBytes = TRUE)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "unicode",
    prompt = paste(turkce, "dosyasını incele")
  )

  aktarilan <- list.files(sonuc$layout$input, recursive = TRUE)

  expect_equal(aktarilan, turkce)
  expect_true(file.exists(file.path(sonuc$layout$input, turkce)))
})

test_that("doküman seçimi sayı ve boyut sınırlarını uygular", {
  env <- .cc_prepare_env()
  kaynak <- withr::local_tempdir()

  dokumanlar <- character(0)
  for (i in 1:6) {
    yol <- file.path(kaynak, sprintf("rapor%02d.pdf", i))
    writeLines("pdf", yol, useBytes = TRUE)
    dokumanlar <- c(dokumanlar, yol)
  }

  buyuk <- file.path(kaynak, "devasa.pdf")
  writeLines(strrep("x", 5000), buyuk, useBytes = TRUE)

  sinirli <- env$cc_select_documents_for_request(
    prompt = "klasördeki dokümanları özetle",
    documents = c(dokumanlar, buyuk),
    limits = list(max_documents = 2, max_document_bytes = 1000)
  )

  expect_length(sinirli$files, 2L)
  expect_true(isTRUE(sinirli$truncated))
  expect_false(buyuk %in% sinirli$files)

  # Promptta adı geçen doküman önceliklidir.
  adresli <- env$cc_select_documents_for_request(
    prompt = "rapor05.pdf dosyasını özetle",
    documents = dokumanlar
  )

  expect_equal(basename(adresli$files), "rapor05.pdf")
  expect_equal(adresli$selection_mode, "prompt")
})

test_that("preflight büyük klasörü sınırlı mod olarak bildirir", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(12L)

  tarama <- env$cc_scan_source_workdir(kaynak)
  karar <- env$cc_evaluate_workdir_preflight(tarama, limits = list(preflight_max_files = 3))

  expect_true(isTRUE(karar$limited))
  expect_false(isTRUE(karar$blocked))
  expect_true(grepl("güvenli çalışma sınırlarını", karar$message, fixed = TRUE))
})

test_that("yeniden kullanılan runtime bağlantılı bölgeyi reddeder", {
  env <- .cc_prepare_env()
  layout <- env$cc_runtime_dir_layout(user_id = 77L, run_token = "baglantili")
  layout <- env$cc_runtime_ensure_layout(layout)
  disari <- withr::local_tempdir()

  unlink(layout$output, recursive = TRUE, force = TRUE)

  # Windows'ta yönetici hakkı gerektirmeyen junction kullanılır. Sys.readlink()
  # Windows'ta her zaman NA döndürdüğü için bağlantı tespiti
  # cc_path_is_reparse_link() üzerinden çözülmüş yol karşılaştırmasıyla yapılır.
  baglanti_ok <- if (.Platform$OS.type == "windows") {
    isTRUE(suppressWarnings(tryCatch(
      Sys.junction(disari, layout$output),
      error = function(e) FALSE
    )))
  } else {
    isTRUE(suppressWarnings(file.symlink(disari, layout$output)))
  }

  expect_true(baglanti_ok)

  expect_error(
    env$cc_runtime_ensure_layout(layout),
    "Runtime bölgesi bağlantı olamaz: output",
    fixed = TRUE
  )
  expect_false(file.exists(file.path(disari, "yazildi.txt")))
})

test_that("preflight dizin listeleme hatasını çalışmayı engelleyerek bildirir", {
  env <- .cc_prepare_env()
  tarama <- list(
    ok = FALSE, file_count = 2L, dir_count = 1L, total_bytes = 8,
    truncated = TRUE, truncated_reason = "listing_error",
    errors = "alt: Dizin listeleyici kod 23 ile sonlandı"
  )

  karar <- env$cc_evaluate_workdir_preflight(tarama)

  expect_false(isTRUE(karar$ok))
  expect_true(isTRUE(karar$blocked))
  expect_true(isTRUE(karar$limited))
  expect_true(grepl("kod 23", karar$message, fixed = TRUE))
  expect_identical(karar$metrics$errors, tarama$errors)
})

# ------------------------------------------------------------------------------
# ÇIKTI ANLIK GÖRÜNTÜSÜ VE GERİ AKTARIM
# ------------------------------------------------------------------------------

test_that("yalnızca yeni veya değişen çıktı dosyaları geri aktarılır", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(3L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "cikti",
    prompt = "kaynak01.txt incele"
  )

  writeLines("rapor", file.path(sonuc$layout$output, "rapor.txt"), useBytes = TRUE)

  plan <- env$cc_plan_output_sync(
    changed_files = file.path(sonuc$layout$output, "rapor.txt"),
    layout = sonuc$layout,
    source_workdir = kaynak
  )

  sonuclar <- env$cc_apply_output_sync_plan(plan)

  expect_length(plan$items, 1L)
  expect_true(all(vapply(sonuclar, function(x) isTRUE(x$success), logical(1))))
  expect_true(file.exists(file.path(kaynak, "rapor.txt")))

  # Kaynak klasördeki mevcut dosyalar bozulmaz, runtime klasörünün tamamı
  # geri kopyalanmaz.
  expect_false(dir.exists(file.path(kaynak, "input")))
  expect_false(dir.exists(file.path(kaynak, "metadata")))
})

test_that("yalnızca output düzenlemeleri aktarılır, diğer runtime alanları aktarılmaz", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(2L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "izole",
    prompt = "kaynak01.txt incele"
  )

  writeLines("meta", file.path(sonuc$layout$metadata, "meta.txt"), useBytes = TRUE)
  writeLines("destek", file.path(sonuc$layout$document_support, "destek.txt"), useBytes = TRUE)

  plan <- env$cc_plan_output_sync(
    changed_files = c(
      file.path(sonuc$layout$metadata, "meta.txt"),
      file.path(sonuc$layout$document_support, "destek.txt"),
      file.path(sonuc$layout$input, "kaynak01.txt")
    ),
    layout = sonuc$layout,
    source_workdir = kaynak
  )

  expect_length(plan$items, 0L)
  expect_equal(length(plan$skipped), 3L)
})

test_that("yol kaçışı ve izinli kök dışı hedefler reddedilir", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(1L)
  disari <- withr::local_tempdir()

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "kacak",
    prompt = "kaynak01.txt incele"
  )

  writeLines("sizinti", file.path(disari, "disarida.txt"), useBytes = TRUE)

  plan <- env$cc_plan_output_sync(
    changed_files = c(
      file.path(sonuc$layout$output, "..", "..", "yukari.txt"),
      file.path(disari, "disarida.txt")
    ),
    layout = sonuc$layout,
    source_workdir = kaynak
  )

  expect_length(plan$items, 0L)
  expect_false(file.exists(file.path(kaynak, "disarida.txt")))
})

test_that("çıktı boyut sınırını aşan dosya aktarılmaz", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(1L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "boyut",
    prompt = "kaynak01.txt incele"
  )

  buyuk <- file.path(sonuc$layout$output, "buyuk.txt")
  writeLines(strrep("x", 4000), buyuk, useBytes = TRUE)

  plan <- env$cc_plan_output_sync(
    changed_files = buyuk,
    layout = sonuc$layout,
    source_workdir = kaynak,
    limits = list(max_output_file_bytes = 100)
  )

  expect_length(plan$items, 0L)
})

test_that("tek dosyanın başarısız aktarımı diğerlerini engellemez", {
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(1L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "kismi",
    prompt = "kaynak01.txt incele"
  )

  iyi <- file.path(sonuc$layout$output, "iyi.txt")
  writeLines("iyi", iyi, useBytes = TRUE)

  plan <- list(
    items = list(
      list(
        source_path = file.path(sonuc$layout$output, "olmayan.txt"),
        dest_path = file.path(kaynak, "olmayan.txt"),
        relative_path = "olmayan.txt",
        size = 0
      ),
      list(
        source_path = iyi,
        dest_path = file.path(kaynak, "iyi.txt"),
        relative_path = "iyi.txt",
        size = 4
      )
    ),
    skipped = character(0),
    total_bytes = 4
  )

  sonuclar <- env$cc_apply_output_sync_plan(plan)

  expect_length(sonuclar, 2L)
  expect_false(isTRUE(sonuclar[[1]]$success))
  expect_true(isTRUE(sonuclar[[2]]$success))
  expect_true(file.exists(file.path(kaynak, "iyi.txt")))
})

test_that("hedef kökü kanonik olmayan biçimde verilse de çıktı aktarılır", {
  # REGRESYON (Windows VM): tempdir() ve kullanıcı profili yolları 8.3 KISA ad
  # biçiminde (KULLAN~1) gelebilir. Onaylı kök normalizePath(mustWork = TRUE)
  # ile UZUN forma açılırken hedef yolu HAM biçimde karşılaştırılıyordu; önek
  # eşleşmediği için geçerli her çıktı "onaylı kökün dışında" sayılıp sessizce
  # aktarılmıyordu. Aynı sapma POSIX'te sembolik bağlantılı bir kök ile
  # birebir üretilir.
  env <- .cc_prepare_env()

  gercek <- withr::local_tempdir()
  takma_kok <- withr::local_tempdir()
  takma <- file.path(takma_kok, "takma")

  baglanti_ok <- if (.Platform$OS.type == "windows") {
    isTRUE(suppressWarnings(tryCatch(
      Sys.junction(gercek, takma),
      error = function(e) FALSE
    )))
  } else {
    isTRUE(suppressWarnings(file.symlink(gercek, takma)))
  }

  expect_true(baglanti_ok)

  runtime <- withr::local_tempdir()
  cikti <- file.path(runtime, "rapor.txt")
  writeLines("rapor", cikti, useBytes = TRUE)

  plan <- list(
    items = list(list(
      source_path = cikti,
      dest_path = file.path(takma, "rapor.txt"),
      relative_path = "rapor.txt",
      size = 6
    )),
    skipped = character(0),
    total_bytes = 6,
    source_workdir = takma
  )

  sonuclar <- env$cc_apply_output_sync_plan(plan)

  expect_true(isTRUE(sonuclar[[1]]$success))
  expect_true(file.exists(file.path(gercek, "rapor.txt")))
})

test_that("var olan normal hedef üzerine yazılabilir", {
  # REGRESYON (Windows): Sys.readlink() Windows'ta HER yol için NA döndürür ve
  # nzchar(NA) TRUE'dur. Bağlantı tespiti yalnızca buna dayandığında var olan
  # HER hedef "bağlantı" sayılıyor ve aynı dosyayı yeniden üreten her
  # çalıştırmanın aktarımı bloke oluyordu.
  env <- .cc_prepare_env()
  kaynak <- withr::local_tempdir()
  runtime <- withr::local_tempdir()

  hedef <- file.path(kaynak, "rapor.txt")
  writeLines("eski", hedef, useBytes = TRUE)

  cikti <- file.path(runtime, "rapor.txt")
  writeLines("yeni", cikti, useBytes = TRUE)

  plan <- list(
    items = list(list(
      source_path = cikti,
      dest_path = hedef,
      relative_path = "rapor.txt",
      size = 4
    )),
    skipped = character(0),
    total_bytes = 4,
    source_workdir = kaynak
  )

  sonuclar <- env$cc_apply_output_sync_plan(plan)

  expect_true(isTRUE(sonuclar[[1]]$success))
  expect_identical(readLines(hedef, warn = FALSE), "yeni")
})

test_that("üretildiği kanıtlanan çıktı kaybolursa sessizce atlanmaz", {
  # Snapshot diff dosyanın üretildiğini kanıtladı; aktarımdan önce kaybolması
  # (antivirüs karantinası, geciken yeniden adlandırma) çalıştırmayı "başarılı"
  # göstermemelidir.
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(1L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "kayip",
    prompt = "kaynak01.txt incele"
  )

  kayip <- file.path(sonuc$layout$output, "kayip.txt")

  plan <- env$cc_plan_output_sync(
    changed_files = kayip,
    layout = sonuc$layout,
    source_workdir = kaynak
  )

  expect_length(plan$items, 0L)
  expect_length(plan$skipped_approved, 1L)
  expect_identical(plan$skipped_approved[[1]]$reason, "missing_output")

  sonuclar <- env$cc_output_sync_skipped_results(plan)

  expect_length(sonuclar, 1L)
  expect_false(isTRUE(sonuclar[[1]]$success))
  expect_true(grepl("kayboldu", sonuclar[[1]]$error, fixed = TRUE))
})

test_that("izole runtime dışındaki kayıp yol onaylı başarısızlık üretmez", {
  # Yalnızca ONAYLI çıktı bölgesindeki kayıplar başarısızlık olarak
  # raporlanır; input/metadata alanındaki yollar normal atlama olarak kalır.
  env <- .cc_prepare_env()
  kaynak <- .cc_prepare_source_dir(1L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "kayip_input",
    prompt = "kaynak01.txt incele"
  )

  plan <- env$cc_plan_output_sync(
    changed_files = file.path(sonuc$layout$input, "olmayan.txt"),
    layout = sonuc$layout,
    source_workdir = kaynak
  )

  expect_length(plan$items, 0L)
  expect_length(plan$skipped_approved %||% list(), 0L)
  expect_length(plan$skipped, 1L)
})

test_that("cc_path_is_reparse_link normal dizini bağlantı saymaz", {
  env <- .cc_prepare_env()
  kok <- withr::local_tempdir()
  dosya <- file.path(kok, "veri.txt")
  writeLines("veri", dosya, useBytes = TRUE)

  expect_false(env$cc_path_is_reparse_link(kok))
  expect_false(env$cc_path_is_reparse_link(dosya))
  expect_false(env$cc_path_is_reparse_link(file.path(kok, "olmayan.txt")))
  expect_false(env$cc_path_is_reparse_link(""))
})

test_that("cc_path_is_reparse_link gerçek bağlantıyı tespit eder", {
  env <- .cc_prepare_env()
  kok <- withr::local_tempdir()
  disari <- withr::local_tempdir()
  baglanti <- file.path(kok, "baglanti")

  baglanti_ok <- if (.Platform$OS.type == "windows") {
    isTRUE(suppressWarnings(tryCatch(
      Sys.junction(disari, baglanti),
      error = function(e) FALSE
    )))
  } else {
    isTRUE(suppressWarnings(file.symlink(disari, baglanti)))
  }

  expect_true(baglanti_ok)
  expect_true(env$cc_path_is_reparse_link(baglanti))
})

test_that("çıktı anlık görüntüsü yalnızca onaylı yazılabilir alanı tarar", {
  repo_root <- resolve_repo_root_for_tests()
  env <- .cc_prepare_env()

  source(
    file.path(repo_root, "R", "helpers_claude_code_workdir_scan.R"),
    encoding = "UTF-8",
    local = env
  )

  kaynak <- .cc_prepare_source_dir(2L)

  sonuc <- env$prepare_claude_runtime_workdir(
    kaynak,
    user_id = 7L,
    runtime_token = "snapshot",
    prompt = "kaynak01.txt incele"
  )

  writeLines("cikti", file.path(sonuc$layout$output, "cikti.txt"), useBytes = TRUE)
  writeLines("meta", file.path(sonuc$layout$metadata, "meta.txt"), useBytes = TRUE)

  anlik <- env$cc_snapshot_run_output_area(
    runtime_workdir = sonuc$runtime_workdir,
    mirrored = TRUE
  )

  yollar <- names(anlik)

  expect_true(any(grepl("/output/cikti.txt$", yollar, perl = TRUE)))
  expect_false(any(grepl("/metadata/", yollar, fixed = TRUE)))
  expect_true(any(grepl("/input/kaynak01.txt$", yollar, perl = TRUE)))
})

# ------------------------------------------------------------------------------
# EŞZAMANLI DOKÜMAN DESTEK DİZİNİ İZOLASYONU
# ------------------------------------------------------------------------------

test_that("eşzamanlı doküman çalıştırmaları ayrı destek dizini kullanır", {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$get_claude_code_model_capabilities <- function() list(binary_doc_extensions = "pdf")
  env$resolve_app_root <- function() tempdir()
  env$safe_read_excel_table <- function(...) NULL

  source(
    file.path(repo_root, "R", "helpers_claude_code_document_extractors.R"),
    encoding = "UTF-8",
    local = env
  )

  taban <- withr::local_tempdir()

  birinci <- env$get_claude_code_document_support_dir(
    user_id = 5L, request_id = "run-a", base_dir = taban
  )
  writeLines("a", file.path(birinci, "cikarim.txt"), useBytes = TRUE)

  ikinci <- env$get_claude_code_document_support_dir(
    user_id = 5L, request_id = "run-b", base_dir = taban
  )

  expect_false(identical(birinci, ikinci))

  # İkinci çalıştırma birincinin çıkarımlarını SİLMEMELİDİR.
  expect_true(file.exists(file.path(birinci, "cikarim.txt")))
  expect_true(dir.exists(ikinci))
})

test_that("doküman aday sınırı uzantı filtresinden sonra uygulanır", {
  env <- .cc_prepare_env()
  kaynak <- withr::local_tempdir()
  for (i in seq_len(250L)) writeLines("metin", file.path(kaynak, sprintf("a%03d.txt", i)))
  rapor <- file.path(kaynak, "z-rapor.pdf")
  writeLines("pdf", rapor)

  source(
    file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_document_extractors.R"),
    encoding = "UTF-8", local = env
  )
  bulunan <- env$list_claude_code_binary_documents(kaynak, extensions = "pdf", max_files = 1L)
  expect_identical(normalizePath(bulunan), normalizePath(rapor))
})



test_that("eskiyen doküman destek dizinleri yaşa göre temizlenir", {
  env <- .cc_prepare_env()

  kok <- file.path(
    tempdir(),
    "claude_code_runtime",
    paste0("user_", "9911"),
    "document_support"
  )

  eski <- file.path(kok, "eski")
  yeni <- file.path(kok, "yeni")
  dir.create(eski, recursive = TRUE, showWarnings = FALSE)
  dir.create(yeni, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(dirname(kok), recursive = TRUE, force = TRUE), add = TRUE)

  Sys.setFileTime(eski, Sys.time() - 7200)

  env$cc_cleanup_stale_document_support_dirs(
    user_id = 9911L,
    max_age_sec = 3600,
    keep_paths = yeni
  )

  expect_false(dir.exists(eski))
  expect_true(dir.exists(yeni))
})

test_that("aktif runtime klasörü yaş temizliğinden korunur", {
  env <- .cc_prepare_env()

  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_run_prepare_task.R"), envir = env)
  kullanici_kok <- env$cc_runtime_user_dir(9912L)
  aktif <- file.path(kullanici_kok, "run_aktif")
  eski <- file.path(kullanici_kok, "run_eski")
  for (alan in c(aktif, eski)) {
    dir.create(file.path(alan, "metadata"), recursive = TRUE, showWarnings = FALSE)
    writeLines(sub("^run_", "", basename(alan)), env$cc_runtime_owner_file(alan))
  }
  on.exit(unlink(kullanici_kok, recursive = TRUE, force = TRUE), add = TRUE)

  Sys.setFileTime(aktif, Sys.time() - 7200)
  Sys.setFileTime(eski, Sys.time() - 7200)

  env$cc_cleanup_stale_runtime_dirs(
    user_id = 9912L,
    max_age_sec = 3600,
    keep_paths = aktif
  )

  expect_true(dir.exists(aktif))
  expect_false(dir.exists(eski))
})

# ------------------------------------------------------------------------------
# ASYNC YAŞAM DÖNGÜSÜ VE STALE CALLBACK KORUMASI
# ------------------------------------------------------------------------------

.cc_dispatch_env <- function() {
  repo_root <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())

  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  env$cc_log_info <- function(...) invisible(NULL)
  env$cc_log_warn <- function(...) invisible(NULL)
  env$log_error <- function(...) invisible(NULL)
  env$CLAUDE_CODE_LOG_PREFIX <- "[TEST]"
  env$CLAUDE_CODE_LIMIT_MESSAGE <- "sinir"
  env$cc_runtime_limit <- function(name, default_value = Inf, limits = NULL) default_value

  source(
    file.path(repo_root, "R", "helpers_claude_code_run_lifecycle.R"),
    encoding = "UTF-8",
    local = env
  )

  source(
    file.path(repo_root, "R", "helpers_claude_code_run_dispatch.R"),
    encoding = "UTF-8",
    local = env
  )

  # Bu testler gönderim/stale-callback davranışına odaklanır; future planı
  # burada eşzamansız kabul edilir. Eşzamansız olmayan planın reddedilmesi
  # test-claude-code-run-hardening-behavior.R içinde ayrıca doğrulanır.
  env$cc_future_plan_is_async <- function() TRUE
  env$mergen_cancellable_worker_available <- function(...) TRUE

  env
}

test_that("başarısız çıktı aktarımları başarılı sonuç sayılmaz", {
  env <- .cc_dispatch_env()
  # Raporlama + gönderim katmanı ayrı dosyaya taşındı (cırcır bölmesi).
  source(
    file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_run_output_dispatch.R"),
    encoding = "UTF-8", local = env
  )
  outputs <- list(sync_results = list(
    list(success = TRUE, dest_path = "iyi.txt"),
    list(success = FALSE, dest_path = "yazilamadi.txt", error = "izin yok")
  ))
  expect_identical(length(env$cc_output_sync_failures(outputs)), 1L)
  dispatch <- .cc_read_prepare_text("R/helpers_claude_code_run_output_dispatch.R")
  expect_true(grepl("cc_report_output_sync_failure\\(ctx, outputs\\)", dispatch, perl = TRUE))
})



.cc_fake_ctx <- function(env, rv, kayit) {
  list(
    session = list(
      token = "tok",
      sendCustomMessage = function(type, message) {
        kayit$mesajlar <- c(kayit$mesajlar, list(list(type = type, message = message)))
        invisible(TRUE)
      }
    ),
    ns = function(x) paste0("cc-", x),
    rv = rv,
    run_request_id = "req-1",
    finalize_streaming = function(durum_metin, durum_ikon, durum_renk, sure = NULL, request_id = NULL) {
      kayit$finalize <- c(kayit$finalize, list(list(durum = durum_metin, request_id = request_id)))
      rv$is_running <- FALSE
      rv$active_request_id <- NULL
      invisible(TRUE)
    }
  )
}

test_that("hazırlık hatası tutarlı yaşam döngüsü durumunu geri yükler", {
  env <- .cc_dispatch_env()
  kayit <- new.env(parent = emptyenv())
  kayit$mesajlar <- list()
  kayit$finalize <- list()

  rv <- new.env(parent = emptyenv())
  rv$is_running <- TRUE
  rv$active_request_id <- "req-1"

  ctx <- .cc_fake_ctx(env, rv, kayit)

  sonuc <- env$cc_fail_run_preparation(ctx, "Çalışma alanı hazırlanamadı: disk hatası")

  expect_true(isTRUE(sonuc))
  expect_false(isTRUE(rv$is_running))
  expect_null(rv$active_request_id)
  expect_equal(kayit$finalize[[1]]$durum, "Hata")
  expect_equal(kayit$finalize[[1]]$request_id, "req-1")
  expect_true(any(vapply(
    kayit$mesajlar,
    function(m) identical(m$type, "cc-add-message"),
    logical(1)
  )))
})

test_that("stale hazırlık geri çağrısı yeni çalışmayı bozmaz", {
  env <- .cc_dispatch_env()
  kayit <- new.env(parent = emptyenv())
  kayit$mesajlar <- list()
  kayit$finalize <- list()

  rv <- new.env(parent = emptyenv())
  rv$is_running <- TRUE
  # Yeni bir çalışma zaten aktif: eski request'in geri çağrısı gelirse
  # durumu temizlememelidir.
  rv$active_request_id <- "req-2"

  ctx <- .cc_fake_ctx(env, rv, kayit)

  sonuc <- env$cc_fail_run_preparation(ctx, "eski hata")

  expect_false(isTRUE(sonuc))
  expect_true(isTRUE(rv$is_running))
  expect_equal(rv$active_request_id, "req-2")
  expect_length(kayit$finalize, 0L)
  expect_length(kayit$mesajlar, 0L)
})

test_that("hazırlık sırasında durdurma geç gelen callback ile yeniden başlamaz", {
  env <- .cc_dispatch_env()
  kayit <- new.env(parent = emptyenv())
  kayit$mesajlar <- list()
  kayit$finalize <- list()

  rv <- new.env(parent = emptyenv())
  rv$is_running <- TRUE
  rv$active_request_id <- "req-1"

  ctx <- .cc_fake_ctx(env, rv, kayit)

  # Kullanıcı Durdur'a bastı: aktif request temizlendi.
  rv$is_running <- FALSE
  rv$active_request_id <- NULL

  expect_false(env$cc_is_active_run(rv, "req-1"))

  # Geç gelen hazırlık geri çağrısı hiçbir şey yapmamalıdır.
  expect_false(isTRUE(env$cc_fail_run_preparation(ctx, "geç hata")))
  expect_length(kayit$finalize, 0L)
})

test_that("çalıştırma aşamaları hazırlık ile model çalıştırmayı ayırır", {
  env <- .cc_dispatch_env()

  asamalar <- env$claude_code_run_stages

  for (anahtar in c("hazirlaniyor", "taraniyor", "girdi", "dokuman", "model",
                    "calisiyor", "cikti", "aktarim", "tamamlandi",
                    "durduruldu", "hata", "zaman_asimi")) {
    expect_true(!is.null(asamalar[[anahtar]]), info = anahtar)
    expect_true(nzchar(asamalar[[anahtar]]$metin), info = anahtar)
  }

  expect_equal(asamalar$hazirlaniyor$metin, "Hazırlanıyor")
  expect_equal(asamalar$calisiyor$metin, "Çalışıyor")

  kayit <- new.env(parent = emptyenv())
  kayit$mesajlar <- list()

  session <- list(sendCustomMessage = function(type, message) {
    kayit$mesajlar <- c(kayit$mesajlar, list(message))
    invisible(TRUE)
  })

  env$cc_send_run_stage(session, function(x) x, "taraniyor")

  expect_equal(kayit$mesajlar[[1]]$status, "Dosyalar taranıyor")
})

# ------------------------------------------------------------------------------
# ANA SÜREÇ BLOKLANMAMA SÖZLEŞMESİ
# ------------------------------------------------------------------------------

test_that("hazırlık gönderimi ana süreçte ağır işi çalıştırmaz", {
  env <- .cc_dispatch_env()
  env$mergen_cancellable_worker_available <- function(...) TRUE
  delays <- numeric()
  testthat::local_mocked_bindings(later = function(func, delay = 0, ...) {
    delays <<- c(delays, delay)
    function() NULL
  }, .package = "later")

  yakalanan <- new.env(parent = emptyenv())
  yakalanan$task_fn <- NULL
  yakalanan$mode <- NULL
  yakalanan$calisti <- FALSE

  env$cc_build_run_prepare_request <- function(...) list(request_id = "req-1")
  env$cc_run_prepare_worker_globals <- function() list()
  env$cc_prepare_run_workspace <- function(request) {
    # Ağır iş simülasyonu: worker tarafında çalışır, ana süreçte ASLA.
    Sys.sleep(1.5)
    yakalanan$calisti <- TRUE
    list(ok = TRUE)
  }

  env$tracked_future_promise <- function(task_fn, task_type = "generic",
                                         session_token = NULL,
                                         dependency_mode = "auto",
                                         globals = NULL, packages = NULL, ...) {
    yakalanan$task_fn <- task_fn
    yakalanan$mode <- dependency_mode
    yakalanan$packages <- packages
    yakalanan$deadlines <- list(...)
    promises::promise(function(resolve, reject) resolve(NULL))
  }

  rv <- new.env(parent = emptyenv())
  rv$is_running <- TRUE
  rv$active_request_id <- "req-1"
  rv$active_runtime_source <- NULL
  rv$active_runtime_workdir <- NULL

  ctx <- list(
    session = list(token = "tok", isClosed = function() FALSE, sendCustomMessage = function(...) invisible(TRUE)),
    ns = function(x) x,
    rv = rv,
    run_request_id = "req-1",
    user_id = 1L,
    workdir = tempdir(),
    prompt = "test",
    explicit_files = character(0),
    finalize_streaming = function(...) invisible(TRUE)
  )

  baslangic <- Sys.time()
  env$cc_dispatch_run_preparation(ctx)
  gecen <- as.numeric(difftime(Sys.time(), baslangic, units = "secs"))

  # Ana süreç ağır işi beklemeden döner; diğer oturumlar bloke olmaz.
  expect_lt(gecen, 1)
  expect_false(isTRUE(yakalanan$calisti))

  # Bağımlılık taraması gönderim anında değil, süreç başına bir kez yapılır.
  expect_equal(yakalanan$mode, "explicit")
  expect_true(all(c("tools", "utils", "fs", "ps") %in% yakalanan$packages))
  expect_true(is.function(yakalanan$task_fn))
  expect_equal(yakalanan$deadlines$execution_timeout, 180)
  expect_equal(yakalanan$deadlines$queue_timeout, 180)
  expect_true(360 %in% delays)
})

test_that("bir oturumun büyük klasör hazırlığı ikinci oturumu bloke etmez", {
  env <- .cc_dispatch_env()
  env$cc_runtime_limit <- function(name, default_value = Inf, limits = NULL) {
    if (identical(name, "prepare_timeout_sec")) 0.05 else default_value
  }

  ikinci_oturum_yaniti <- NULL

  env$cc_build_run_prepare_request <- function(...) list(request_id = "req-1")
  env$cc_run_prepare_worker_globals <- function() list()

  # Birinci oturumun hazırlığı worker'a gider ve HENÜZ çözülmez.
  env$tracked_future_promise <- function(task_fn, ...) {
    promises::promise(function(resolve, reject) {
      # Kasıtlı olarak çözülmeyen promise: worker hâlâ çalışıyor.
      invisible(NULL)
    })
  }

  rv <- new.env(parent = emptyenv())
  rv$is_running <- TRUE
  rv$active_request_id <- "req-1"
  rv$active_runtime_source <- NULL
  rv$active_runtime_workdir <- NULL

  # Gerçek finalize_streaming çalıştırma durumunu temizler; deadline'ın bunu
  # gerçekten çağırdığını doğrulayabilmek için stub aynı sözleşmeyi taklit eder.
  ctx <- list(
    session = list(token = "tok1", isClosed = function() FALSE, sendCustomMessage = function(...) invisible(TRUE)),
    ns = function(x) x,
    rv = rv,
    run_request_id = "req-1",
    user_id = 1L,
    workdir = tempdir(),
    prompt = "buyuk klasoru incele",
    explicit_files = character(0),
    finalize_streaming = function(durum_metin, durum_ikon, durum_renk,
                                  sure = NULL, request_id = NULL) {
      rv$is_running <- FALSE
      rv$active_request_id <- NULL
      rv$son_durum <- durum_metin
      invisible(TRUE)
    }
  )

  env$cc_dispatch_run_preparation(ctx)

  # İkinci oturum (bağımsız) basit bir reaktif işi hemen tamamlayabilmelidir.
  baslangic <- Sys.time()
  shiny::testServer(function(input, output, session) {
    sayac <- shiny::reactiveVal(0L)
    shiny::observeEvent(input$tik, sayac(sayac() + 1L))
    output$deger <- shiny::renderText(as.character(sayac()))
  }, {
    session$setInputs(tik = 1)
    ikinci_oturum_yaniti <<- output$deger
  })
  gecen <- as.numeric(difftime(Sys.time(), baslangic, units = "secs"))

  expect_equal(ikinci_oturum_yaniti, "1")
  expect_lt(gecen, 5)

  # Deadline GLOBAL later döngüsünde planlanır; shiny::testServer kendi özel
  # döngüsünü çalıştırdığı için burada global döngü açıkça boşaltılmalıdır.
  # Aksi halde test ortama bağlı olarak deadline'ı hiç tetiklemez.
  son <- Sys.time() + 3
  while (isTRUE(rv$is_running) && Sys.time() < son) {
    later::run_now(0.05)
  }

  # Deadline ana olay döngüsünde uygulanır; çözülmeyen hazırlık aktif kalmaz.
  expect_false(isTRUE(rv$is_running))
  expect_null(rv$active_request_id)
  expect_identical(rv$son_durum, "Zaman Aşımı")
})

test_that("hazırlık ve çıktı işleri açık bağımlılık modu ile gönderilir", {
  dispatch <- .cc_read_prepare_text("R/helpers_claude_code_run_dispatch.R")
  # Çıktı worker'ı gönderimi output_dispatch dosyasında yaşar.
  completion <- .cc_read_prepare_text("R/helpers_claude_code_run_output_dispatch.R")
  modul <- .cc_read_prepare_text("R/module_claude_code.R")

  for (metin in list(dispatch, completion)) {
    expect_true(grepl("tracked_future_promise\\(", metin, perl = TRUE))
    expect_true(grepl('dependency_mode\\s*=\\s*"explicit"', metin, perl = TRUE))
  }

  # Ana observer artık pahalı dosya sistemi işini kendisi yapmaz.
  expect_false(grepl("prepare_claude_runtime_workdir\\(", modul, perl = TRUE))
  expect_false(grepl("prepare_claude_code_document_context\\(", modul, perl = TRUE))
  expect_false(grepl("snapshot_claude_code_workdir_files\\(", modul, perl = TRUE))
  expect_true(grepl("cc_dispatch_run_preparation\\(", modul, perl = TRUE))
})

test_that("hazırlık geri çağrıları tarayıcı kapanışını iptal saymaz, çalıştırma durumuna bağlıdır", {
  dispatch <- .cc_read_prepare_text("R/helpers_claude_code_run_dispatch.R")

  # Tarayıcı kapanışı kabul edilmiş çalıştırmayı iptal etmez: hazırlık iptali,
  # başarı ve hata yolları oturum kapanışına değil, ayrılabilen ortak çalıştırma
  # durumuna (run_ref) bakar; geçersiz çalıştırmada lease süreç başlatılmadan bırakılır.
  expect_false(grepl("ctx\\$session\\$isClosed\\(\\)", dispatch, perl = TRUE))
  expect_gte(lengths(regmatches(dispatch, gregexpr("ctx\\$rv <- run_ref\\$rv", dispatch, perl = TRUE))), 3L)
  expect_true(grepl("cancel_check = function\\(\\) cc_is_active_run\\(run_ref\\$rv", dispatch, perl = TRUE))
  expect_true(grepl(
    paste0(
      "(?s)ctx\\$rv <- run_ref\\$rv\\s*if \\(!cc_is_active_run\\(ctx\\$rv, ctx\\$run_request_id\\)\\) \\{\\s*",
      "cc_release_runtime_lease\\(prep\\$runtime_lease.*?",
      "cc_start_streaming_run\\(ctx, prep\\)"
    ),
    dispatch,
    perl = TRUE
  ))
})

test_that("bloklayan bekleme döngüleri ana süreç dosyalarında kalmaz", {
  for (yol in c(
    "R/module_claude_code.R",
    "R/module_claude_code_stream_poll.R",
    "R/helpers_claude_code_run_dispatch.R",
    "R/helpers_claude_code_run_completion.R",
    "R/helpers_claude_code_run_output_dispatch.R"
  )) {
    metin <- .cc_read_prepare_text(yol)

    expect_false(
      grepl("Sys.sleep\\(", metin, perl = TRUE),
      info = sprintf("%s ana Shiny sürecinde bloklayan bekleme içermemelidir.", yol)
    )
  }
})

test_that("sert hazırlık iptali worker günlüğündeki çalışma kirasını bırakır", {
  env <- .cc_dispatch_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_runtime_lease.R"),
         encoding = "UTF-8", local = env)
  yukle_calisma_alani_kilidi(env)
  for (ad in c("bounded_scan", "runtime_prepare", "runtime_workdir", "run_prepare_task")) {
    source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_claude_code_", ad, ".R")),
           local = env, encoding = "UTF-8")
  }
  withr::local_options(mergen.cc_runtime_owner_base = withr::local_tempdir())
  env$cc_run_prepare_worker_globals <- function() list()
  env$cc_persist_run_result <- function(...) NULL
  lease <- NULL
  reject_worker <- NULL
  request <- NULL
  env$tracked_future_promise <- function(globals, ...) {
    if (is.null(globals$istek)) return(promises::promise_resolve(TRUE))
    request <<- globals$istek
    lease <<- env$cc_reserve_fresh_runtime(request)
    promises::promise(function(resolve, reject) reject_worker <<- reject)
  }
  rv <- new.env()
  rv$is_running <- TRUE
  rv$active_request_id <- "A"
  session <- list(userData = new.env(), isClosed = function() FALSE, token = "test", sendCustomMessage = function(...) NULL)
  ctx <- list(session = session, rv = rv, run_request_id = "A", ns = identity,
    workdir = tempdir(), user_id = 7L, prompt = "test", finalize_streaming = function(...) NULL)
  env$cc_dispatch_run_preparation(ctx)
  rv$active_request_id <- "B"
  reject_worker(simpleError("iptal"))
  for (i in 1:50) later::run_now(0)
  expect_false(file.exists(lease))
  expect_false(file.exists(request$lease_journal))
  expect_identical(rv$active_request_id, "B")
})


test_that("hazır doküman çalıştırması varsayılan domain olmadan bildirim hatasında da başlar", {
  env <- .cc_dispatch_env()
  started <- 0L
  env$showNotification <- function(..., session = shiny::getDefaultReactiveDomain()) {
    if (is.null(session)) stop("domain yok")
    session$sendNotification(...)
  }
  env$cc_send_run_stage <- function(...) TRUE
  env$cc_bind_runtime_lease <- env$cc_release_runtime_lease <- function(...) NULL
  env$cc_persist_session_begin <- function(...) NULL
  env$cc_handle_document_summary_run <- function(...) { started <<- started + 1L; TRUE }
  rv <- new.env()
  session <- list(token = "test", isClosed = function() FALSE,
    sendNotification = function(...) stop("websocket kapandı"))
  ctx <- list(session = session, ns = identity, rv = rv, run_request_id = "A", model = "model", workdir = tempdir())
  prep <- list(limit_notice = "sınır", document_context = list(has_binary_docs = TRUE,
    text_sidecars_ready = TRUE, prepared_files = list("dosya")))
  expect_true(shiny::withReactiveDomain(NULL, env$cc_start_streaming_run(ctx, prep)))
  expect_identical(started, 1L)
  env$cc_handle_document_summary_run <- function(...) FALSE
  expect_false(shiny::withReactiveDomain(NULL, env$cc_start_streaming_run(ctx, prep)))
})

test_that("süreç başlatılamazsa kayıt ve canlı bildirim aynı güvenli iletiyi taşır", {
  env <- .cc_dispatch_env()
  env$cc_send_run_stage <- env$cc_persist_session_begin <- env$cc_release_runtime_lease <- function(...) NULL
  env$cc_policy_build_cli_args <- function(...) character()
  env$resolve_claude_code_execution_model <- function(...) list(allow_run = TRUE, model = "model")
  env$build_processx_command <- function(...) stop("İç dizin C:/özel/uygulama")
  kayit <- bildirim <- NULL
  env$cc_persist_run_result <- function(final_output, ...) kayit <<- final_output
  env$cc_fail_run_preparation <- function(ctx, mesaj) bildirim <<- mesaj
  ctx <- list(session = list(token = "test"), ns = identity, rv = new.env(), run_request_id = "ilk",
              model = "model", workdir = tempdir(), prompt = "oku")
  expect_false(env$cc_start_streaming_run(ctx, list()))
  expect_identical(kayit, env$CC_RUN_START_FAILED_MESSAGE)
  expect_identical(bildirim, kayit)
})

test_that("çıktı isteği kurulurken hata pending sahiplik veya kira bırakmaz", {
  for (file in c("helpers_claude_code_run_output_dispatch.R", "helpers_claude_code_codex_output_fixes.R")) {
    for (failure in c("request", "timeout")) {
      env <- .cc_dispatch_env()
      env$.cc_codex_original_cc_process_run_outputs <- function(...) NULL
      env$.cc_prepare_worker_cache <- new.env()
      env$.cc_completion_worker_cache <- new.env()
      source(file.path(resolve_repo_root_for_tests(), "R", file), encoding = "UTF-8", local = env)
      lease <- withr::local_tempfile()
      file.create(lease)
      metadata <- withr::local_tempdir()
      rv <- new.env(); rv$is_running <- TRUE; rv$active_request_id <- "A"
      stream <- new.env(); stream$request_id <- "A"; stream$runtime_lease <- lease
      stream$runtime_layout <- list(metadata = metadata)
      calls <- character()
      env$cc_build_run_output_request <- function(...) {
        calls <<- c(calls, "request")
        if (failure == "request") stop("istek kurulamadı")
        list(active_guard = stream$output_sync_guard)
      }
      env$cc_runtime_limit <- function(name, default_value = Inf, ...) {
        calls <<- c(calls, "timeout")
        if (failure == "timeout") stop("süre kurulamadı") else default_value
      }
      env$cc_release_runtime_lease <- function(path) unlink(path)
      env$cc_send_run_stage <- function(...) TRUE
      env$cc_report_output_processing_failure <- function(...) NULL
      ctx <- list(rv = rv, env = stream, session = list(token = "test"), ns = identity, ayristirma = list())
      expect_error(env$cc_dispatch_run_output_processing(ctx),
        if (failure == "request") "istek kurulamadı" else "süre kurulamadı")
      expect_identical(calls, if (failure == "request") "request" else c("request", "timeout"))
      expect_false(isTRUE(stream$output_worker_pending), info = file)
      expect_false(file.exists(lease), info = file)
      expect_length(list.files(metadata), 0L)
    }
  }
})

test_that("hazırlık deadline'ı reaktif bağlam dışında sonlandırır ve yeni isteği korur", {
  for (successor in c(FALSE, TRUE)) {
    env <- .cc_dispatch_env()
    deadline <- NULL
    deadline_delay <- NA_real_
    reported <- character()
    env$cc_send_run_blocked_message <- function(session, ns, message) reported <<- c(reported, message)
    env$cc_build_run_prepare_request <- function(...) list(request_id = "A")
    env$cc_run_prepare_worker_globals <- function() list()
    env$tracked_future_promise <- function(...) promises::promise(function(resolve, reject) NULL)
    rv <- shiny::reactiveValues(active_request_id = "A", is_running = TRUE)
    finalized <- 0L
    ctx <- list(rv = rv, run_request_id = "A", prompt = "test", workdir = tempdir(), user_id = 1L,
      session = list(token = "tok", sendCustomMessage = function(...) NULL), ns = identity,
      finalize_streaming = function(...) {
        expect_identical(rv$active_request_id, "A")
        expect_true(rv$is_running)
        rv$is_running <- FALSE
        finalized <<- finalized + 1L
      })
    testthat::local_mocked_bindings(later = function(func, delay = 0) {
      if (delay > 0) { deadline <<- func; deadline_delay <<- delay }
      function() NULL
    }, .package = "later")
    shiny::isolate(env$cc_dispatch_run_preparation(ctx))
    expect_true(is.function(deadline))
    if (successor) rv$active_request_id <- "B"
    expect_no_error(shiny::maskReactiveContext(deadline()))
    expect_identical(finalized, if (successor) 0L else 1L)
    expect_identical(shiny::isolate(rv$is_running), successor)
    expect_length(reported, if (successor) 0L else 1L)
    if (!successor) expect_match(reported,
      paste0("(", round(deadline_delay), " saniye)"), fixed = TRUE)
    expect_no_error(shiny::maskReactiveContext(deadline()))
    expect_identical(finalized, if (successor) 0L else 1L)
  }
})

test_that("iptal, geç sonuç ve başlatma reddi yalnızca devralınmayan yeni alanı kaldırır", {
  env <- .cc_dispatch_env()
  yukle_calisma_alani_kilidi(env)
  for (dosya in c("bounded_scan", "runtime_prepare", "runtime_lease", "runtime_workdir", "run_prepare_task")) {
    source(file.path(resolve_repo_root_for_tests(), "R", paste0("helpers_claude_code_", dosya, ".R")),
           encoding = "UTF-8", local = env)
  }
  withr::local_options(mergen.cc_runtime_owner_base = file.path(withr::local_tempdir(), "claude_code_runtime"))
  env$cc_run_prepare_worker_globals <- function() list()
  env$cc_fail_run_preparation <- function(...) NULL
  env$cc_start_streaming_run <- function(...) FALSE
  env$cc_persist_run_result <- function(...) NULL
  session <- list(token = "test", userData = new.env(), sendCustomMessage = function(...) NULL)
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_output_sync.R"),
         encoding = "UTF-8", local = env)
  env$file.rename <- function(...) FALSE
  env$file.copy <- function(...) FALSE
  for (durum in c("iptal", "gec", "engel", "ret", "dolu", "zaman", "kilit")) {
    rv <- new.env()
    rv$is_running <- TRUE
    rv$active_request_id <- durum
    kok <- NULL
    env$tracked_future_promise <- function(globals, task_fn, cancel_check, ...) {
      if (is.null(globals$istek)) {
        expect_true(cancel_check())
        if (durum == "dolu") stop("Kuyruk dolu")
        if (durum == "kilit") return(promises::promise_resolve(FALSE))
        if (durum == "zaman") return(promises::promise_reject(simpleError("Kuyruk süresi doldu")))
        environment(task_fn) <- list2env(globals, parent = env)
        return(promises::promise_resolve(task_fn()))
      }
      kira <- env$cc_reserve_fresh_runtime(globals$istek)
      kok <<- dirname(dirname(kira))
      if (durum %in% c("iptal", "gec")) rv$active_request_id <- "yeni"
      if (durum == "iptal") return(promises::promise_reject(simpleError("iptal")))
      promises::promise_resolve(list(runtime_lease = kira, blocked = durum == "engel"))
    }
    ctx <- list(session = session, rv = rv, run_request_id = durum, ns = identity,
                workdir = tempdir(), user_id = 7L, prompt = "oku")
    expect_true(env$cc_dispatch_run_preparation(ctx))
    expect_true(dir.exists(kok))
    for (i in 1:30) later::run_now(0)
    if (durum %in% c("dolu", "zaman", "kilit")) {
      expect_true(dir.exists(kok))
      kira <- env$cc_runtime_request_lease(kok, durum)
      expect_identical(chartr("\\", "/", readRDS(paste0(kira, ".rds"))), chartr("\\", "/", kira))
      expect_identical(env$cc_cleanup_stale_runtime_dirs(7L, max_age_sec = 86400), 1L)
    }
    expect_false(dir.exists(kok), info = durum)
    if (durum %in% c("iptal", "gec")) expect_identical(rv$active_request_id, "yeni")
  }
})

test_that("yarım günlük yayımlanmaz ve sağlam ilk kayıt yeniden kullanılabilir", {
  env <- .cc_dispatch_env()
  sys.source(file.path(resolve_repo_root_for_tests(), "R", "helpers_claude_code_run_prepare_task.R"), envir = env)
  env$cc_path_is_reparse_link <- function(...) FALSE
  klasor <- withr::local_tempdir()
  kira <- file.path(klasor, "aktif.lease")
  kaynak <- file.path(klasor, "gunluk")
  saveRDS(kira, kaynak)
  env$file.rename <- function(...) FALSE
  env$saveRDS <- function(x, bag) {
    writeBin(as.raw(1), bag)
    stop("Depolama kesintisi")
  }
  expect_false(env$cc_gunlugu_yerlestir(kira, kaynak))
  expect_identical(list.files(klasor), "gunluk")
  expect_identical(readRDS(kaynak), kira)
  rm("saveRDS", envir = env)
  expect_true(env$cc_gunlugu_yerlestir(kira, kaynak))
  expect_identical(readRDS(paste0(kira, ".rds")), kira)
  expect_false(env$cc_gunlugu_yerlestir(kira, kaynak))
})
