# ==============================================================================
# Dosya Yolu: tests/testthat/test-global-source-manifest-contract.R
# Açıklama: global.R boot sözleşmesini ve manifest tabanlı kritik kaynak sırasını
#           doğrular. Uygulamayı başlatmaz; statik ve warning-safe çalışır.
# ==============================================================================

.read_repo_file_bytes_for_manifest_contract <- function(path) {
  repo_root <- resolve_repo_root_for_tests()
  full_path <- file.path(repo_root, path)

  size <- suppressWarnings(file.info(full_path)$size[1])
  if (is.na(size) || size <= 0) {
    return("")
  }

  con <- file(full_path, open = "rb")
  on.exit(close(con), add = TRUE)

  raw_data <- readBin(con, what = "raw", n = size)

  if (length(raw_data) >= 3L &&
      identical(as.integer(raw_data[1:3]), c(239L, 187L, 191L))) {
    raw_data <- raw_data[-(1:3)]
  }

  # NUL BAYTI SİLİNMEZ, DOSYA REDDEDİLİR.
  #
  # `global.R` UTF-16LE ile ya da bozuk biçimde kaydedilmişse NUL baytlarını
  # ATMAK geriye beklenen TÜM belirteçleri içeren geçerli görünen bir ASCII
  # metin bırakır: bu test GEÇER, ama uygulama açılışında
  # `source("global.R", encoding = "UTF-8")` dosyayı AYRIŞTIRAMAZ. Sözleşme
  # kapalı-başarısız olmalıdır.
  if (any(raw_data == as.raw(0))) {
    stop("Kaynak dosya NUL bayti iceriyor (UTF-16/bozuk kayit): global.R", call. = FALSE)
  }

  txt <- rawToChar(raw_data, multiple = FALSE)
  Encoding(txt) <- "bytes"

  txt <- gsub("\r\n", "\n", txt, fixed = TRUE, useBytes = TRUE)
  txt <- gsub("\r", "\n", txt, fixed = TRUE, useBytes = TRUE)

  txt
}

test_that("global.R manifest bootstrap ve güvenli yükleme kapısını korur", {
  txt <- .read_repo_file_bytes_for_manifest_contract("global.R")

  expected_tokens <- c(
    'safe_source("R/bootstrap_source_manifest.R", encoding = "UTF-8")',
    'paths = "R/config_source_manifest.R"',
    'safe_source("R/config_source_manifest.R", encoding = "UTF-8")',
    "source_manifest_validate_config_objects()",
    "source_manifest_current_paths <- source_manifest_get_runtime_paths()",
    "source_manifest_validate(",
    "source_manifest_load(source_manifest_group_1_paths)",
    "source_manifest_load(source_manifest_after_future_paths)"
  )

  found <- vapply(
    expected_tokens,
    function(token) grepl(token, txt, fixed = TRUE, useBytes = TRUE),
    logical(1)
  )

  expect_true(
    all(found),
    info = paste(
      "global.R manifest boot/yükleme sözleşmesi eksik:",
      paste(expected_tokens[!found], collapse = ", ")
    )
  )
})

test_that("runtime manifest kritik helper'ları beklenen sırada içerir", {
  expected_order <- c(
    "R/config_packages.R",
    "R/utils_common.R",
    "R/utils_text_encoding.R",
    "R/config_logging.R",
    "R/utils_rate_limiter.R",
    "R/helpers_worker_monitor.R",
    "R/utils_path_helpers.R",
    "R/utils_safe_path.R",
    "R/utils_atomic_write.R",
    "R/utils_upload_validator.R",
    "R/utils_log_redact.R",
    "R/utils_session_cleanup.R",
    "R/utils_safe_worker_run.R",
    "R/utils_file_index.R",
    "R/utils_excel_reader.R"
  )

  expect_source_manifest_order_for_tests(
    expected_order,
    label = "Runtime manifest kritik helper source sırası bozulmuş:"
  )
})

test_that("runtime manifest file store helper sırasını korur", {
  expect_source_manifest_order_for_tests(
    c(
      "R/config_file_store.R",
      "R/config_file_store_index_mutation.R",
      "R/config_file_store_listing_helpers.R",
      "R/config_file_store_registry.R"
    ),
    label = "File store manifest source sırası bozulmuş:"
  )
})

test_that("runtime manifest MCP bootstrap yol helper'larını tablo okuyuculardan önce hazırlar", {
  expect_source_manifest_order_for_tests(
    c(
      "R/helpers_mcp_context.R",
      "R/helpers_mcp_bootstrap.R",
      "R/helpers_mcp_table_readers.R",
      "R/helpers_mcp_file_resolver.R",
      "R/helpers_mcp_schema_helpers.R",
      "R/helpers_mcp_basic_tools.R",
      "R/helpers_mcp_chart_tools.R",
      "R/helpers_mcp_analyze_visualize.R",
      "R/helpers_mcp_tools.R"
    ),
    label = "MCP manifest source sırası bozulmuş:"
  )
})

test_that("runtime manifest welcome ekranı kaynaklarını server_welcome_handlers öncesinde içerir", {
  expect_source_manifest_order_for_tests(
    c(
      "R/welcome_screen_modern.R",
      "welcome_screen.R",
      "R/server_welcome_handlers.R"
    ),
    label = "Welcome screen kaynak sırası bozulmuş:"
  )
})

test_that("global.R future cluster test modunda başlatılmaz sözleşmesini korur", {
  txt <- .read_repo_file_bytes_for_manifest_contract("global.R")

  expect_true(
    grepl("MERGEN_DISABLE_FUTURES", txt, fixed = TRUE, useBytes = TRUE),
    info = "global.R test/bootstrap koşumunda MERGEN_DISABLE_FUTURES bayrağını dikkate almalı."
  )

  expect_true(
    grepl("future::plan(future::sequential)", txt, fixed = TRUE, useBytes = TRUE),
    info = "MERGEN_DISABLE_FUTURES aktifken future sequential plana düşmeli."
  )

  expect_true(
    grepl("init_future_cluster()", txt, fixed = TRUE, useBytes = TRUE),
    info = "Üretim koşumunda future cluster başlatma yolu korunmalı."
  )
})
# ------------------------------------------------------------------------------
# Opsiyonel manifest yolları ve boot güvenliği
#
# REGRESYON: PR #672 Codex sertleştirme dosyaları manifeste ZORUNLU olarak
# eklendiğinde, dosyaların henüz bulunmadığı on-prem çalışma kopyasında üretim
# uygulaması "Kaynak manifesti doğrulaması başarısız: eksik kaynak dosya(lar)"
# hatasıyla HİÇ AÇILMADI. Manifest eksik dosyada fail-fast yapmaya devam
# etmelidir; yalnızca bilinçli olarak opsiyonel işaretlenmiş yollar tolere
# edilir.
# ------------------------------------------------------------------------------

test_that("opsiyonel manifest yolları eksik olsa da doğrulama ve yükleme sürer", {
  # `withr` bu pakette OPSİYONELDİR (bkz. test-pk-export-stabilization-behavior.R).
  # Koruma olmadan eksik bir opsiyonel paket, manifest kodu DOĞRU olduğu hâlde
  # `stop_on_failure = TRUE` yüzünden TÜM suite'i düşürürdü.
  skip_if_not_installed("withr")
  repo_root <- resolve_repo_root_for_tests()

  env <- new.env(parent = globalenv())
  env$`%||%` <- function(x, y) if (is.null(x)) y else x
  source(file.path(repo_root, "R", "utils_safe_source.R"), encoding = "UTF-8", local = env)
  source(file.path(repo_root, "R", "bootstrap_source_manifest.R"), encoding = "UTF-8", local = env)

  kok <- withr::local_tempdir()
  dir.create(file.path(kok, "R"))
  writeLines("var_olan <- TRUE", file.path(kok, "R", "var_olan.R"), useBytes = TRUE)

  yollar <- c("R/var_olan.R", "R/yok_ama_opsiyonel.R")

  # Opsiyonel işaretlenmemişken eksik dosya ölümcül kalmalıdır.
  env$source_manifest_optional_source_paths <- character(0)
  expect_error(
    env$source_manifest_validate_files(yollar, repo_root = kok),
    "eksik kaynak dosya"
  )

  # Opsiyonel işaretlendiğinde doğrulama ve parse geçmelidir.
  env$source_manifest_optional_source_paths <- "R/yok_ama_opsiyonel.R"
  expect_true(env$source_manifest_validate_files(yollar, repo_root = kok))
  expect_true(env$source_manifest_validate_parse(yollar, repo_root = kok))

  # Eksik opsiyonel yol yükleme listesinden düşer, mevcut olan kalır.
  expect_identical(
    env$source_manifest_present_paths(yollar, repo_root = kok),
    "R/var_olan.R"
  )

  # Opsiyonel OLMAYAN eksik dosya listede kalır ki fail-fast bozulmasın.
  env$source_manifest_optional_source_paths <- character(0)
  expect_identical(
    env$source_manifest_present_paths(yollar, repo_root = kok),
    yollar
  )
})

test_that("Codex sertleştirme dosyaları opsiyonel işaretlidir", {
  repo_root <- resolve_repo_root_for_tests()

  # Opsiyonel/yokluğu beklenen katman tanımları bootstrap dosyasındadır
  # (Faz 4, E5): manifest saf VERİ dosyasıydı ve bakım borcu tavanına tek
  # satır kala gelmişti. Okuma yolu değişmedi; yalnızca tanım yeri değişti.
  env <- new.env(parent = globalenv())
  for (manifest_dosyasi in c("bootstrap_source_manifest.R",
                             "config_source_manifest.R")) {
    source(file.path(repo_root, "R", manifest_dosyasi), encoding = "UTF-8", local = env)
  }

  opsiyonel <- env$source_manifest_optional_source_paths

  expect_true(is.character(opsiyonel))
  # Kilit primitifleri zorunludur; yalnız sertleştirme katmanları opsiyoneldir.
  expect_false("R/helpers_claude_code_codex_runtime_lock.R" %in% opsiyonel)
  expect_true("R/helpers_claude_code_codex_runtime_lock.R" %in% env$source_manifest_runtime_paths)
  expect_true("R/helpers_claude_code_codex_runtime_fixes.R" %in% opsiyonel)
  expect_true("R/helpers_claude_code_codex_output_fixes.R" %in% opsiyonel)

  # Opsiyonel liste dar tutulur; her yol manifestte de yer almalıdır.
  expect_true(all(opsiyonel %in% env$source_manifest_runtime_paths))
  expect_lte(length(opsiyonel), 5L)
})
