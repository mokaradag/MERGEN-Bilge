test_that("başlangıç dosyaları yerel ayar korumasını kendi varsayılanlarıyla kullanır", {
  kok <- resolve_repo_root_for_tests()
  dosyalar <- c("app.R", "global.R", "run_mergen_prod.R")
  kod <- lapply(file.path(kok, dosyalar), parse_r_file_utf8)
  names(kod) <- dosyalar
  for (dosya in dosyalar) {
    expect_false("Sys.setlocale" %in% all.names(kod[[dosya]]), info = dosya)
  }

  yerel_ifadeler <- function(kod, yukleme = NULL) {
    Filter(function(ifade) {
      "mergen_utf8_yerel_ayari_dene" %in% all.names(ifade) ||
        (!is.null(yukleme) && identical(deparse1(ifade), deparse1(yukleme)))
    }, as.list(kod))
  }
  global_yukleme <- expression(
    if (!exists("mergen_utf8_yerel_ayari_dene", mode = "function")) {
      source("R/bootstrap_log_path.R", encoding = "UTF-8", local = globalenv())
    }
  )[[1L]]
  beklenen_global <- list(
    global_yukleme,
    quote(mergen_utf8_yerel_ayari_dene("LC_ALL", "en_US.UTF-8")),
    quote(mergen_utf8_yerel_ayari_dene("LC_CTYPE", "Turkish_Turkey.UTF-8"))
  )
  expect_identical(
    vapply(yerel_ifadeler(kod[["global.R"]], global_yukleme), deparse1, character(1)),
    vapply(beklenen_global, deparse1, character(1))
  )
  beklenen_uretim <- expression(
    local({
      yerel_env <- new.env(parent = baseenv())
      source(file.path(repo_root, "R", "bootstrap_log_path.R"), encoding = "UTF-8", local = yerel_env)
      yerel_env$mergen_utf8_yerel_ayari_dene("LC_CTYPE", "Turkish_Turkey.UTF-8")
      yerel_env$mergen_utf8_yerel_ayari_dene("LC_COLLATE", "Turkish_Turkey.UTF-8")
    })
  )
  # Beklenen çağrılardan yalnızca kaynak konumu bilgilerini çıkar.
  expect_identical(yerel_ifadeler(kod[["run_mergen_prod.R"]]), as.list(utils::removeSource(beklenen_uretim)))

  yukleme_adimlari <- Filter(function(ifade) {
    is.call(ifade) && identical(ifade[[1L]], quote(boot_step)) &&
      ifade[[2L]] %in% c("bootstrap_log_path", "global.R")
  }, as.list(kod[["app.R"]]))
  beklenen_yukleme <- expression(
    boot_step("bootstrap_log_path", {
      safe_source("R/bootstrap_log_path.R", encoding = "UTF-8")
    }),
    boot_step("global.R", {
      safe_source("global.R", encoding = "UTF-8")
    })
  )
  expect_identical(yukleme_adimlari, as.list(utils::removeSource(beklenen_yukleme)))
})
