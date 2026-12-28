# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-filter-focus-behavior.R
# Açıklama: Filtre adımındaki modelin bildirdiği soru odağının doğrulanmasını ve
#           özetleme isteğinin ölçü sütunlarını silmemesini sınar.
# ==============================================================================

testthat::local_edition(3)

.pk_soru_odagi_env <- function(tavan = 100L) {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (dosya in c("helpers_pk_text_turkish.R", "helpers_pk_filter_compile.R",
                  "helpers_pk_filter_group.R", "helpers_pk_filter_policy.R",
                  "helpers_pk_analysis_filters_v2.R", "helpers_pk_filter_focus.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = env)
  }
  env$pk_row_cap_stage <- function(data, query_meta = NULL) {
    list(status = if (nrow(data) > tavan) "too_large" else "ok")
  }
  env
}

.pk_soru_odagi_veri <- function() {
  data.frame(
    ProjeAdi = c("Kuzey", "Güney", "Doğu", "Kuzey"),
    Butce = c(100, 200, 300, 400), stringsAsFactors = FALSE
  )
}

.pk_soru_odagi_uygula <- function(env, talimat, veri = .pk_soru_odagi_veri()) {
  sonuc <- NULL
  utils::capture.output(sonuc <- env$pk_apply_row_filters_v2(veri, talimat))
  list(veri = sonuc, karar = attr(sonuc, env$PK_FILTER_V2_ATTR, exact = TRUE))
}

test_that("yalnızca sonuçta bulunan sütun adları, bildirim sırasıyla kabul edilir", {
  env <- .pk_soru_odagi_env()
  odak <- env$pk_filter_focus(list(
    focus_columns = list("Butce", "UydurmaSutun", " ProjeAdi ", "Butce"),
    group_column = "ProjeAdi"
  ), .pk_soru_odagi_veri())
  expect_identical(odak$columns, c("Butce", "ProjeAdi"))
  expect_identical(odak$group, "ProjeAdi")
})

test_that("eksik ya da bozuk bildirim boş odak üretir, hata üretmez", {
  env <- .pk_soru_odagi_env()
  for (yanit in list(NULL, list(), "metin", list(focus_columns = NULL),
                     list(focus_columns = list()), list(focus_columns = list(list(a = 1))),
                     list(focus_columns = 7, group_column = list()))) {
    odak <- env$pk_filter_focus(yanit, .pk_soru_odagi_veri())
    expect_identical(odak$columns, character(0))
    expect_identical(odak$group, character(0))
  }
  uzun <- as.data.frame(as.list(stats::setNames(1:20, paste0("S", 1:20))))
  expect_length(env$pk_filter_focus(list(focus_columns = as.list(names(uzun))), uzun)$columns, 8L)
})

test_that("gruplama ve sayım isteği satırları ve ölçü sütununu korur", {
  env <- .pk_soru_odagi_env()
  for (bicim in c("group_by", "count", "GROUP_BY", "list")) {
    sonuc <- .pk_soru_odagi_uygula(env, list(
      filters = list(), aggregation = bicim, group_column = "ProjeAdi",
      focus = list(columns = "Butce", group = "ProjeAdi")
    ))
    expect_identical(names(sonuc$veri), c("ProjeAdi", "Butce"))
    expect_identical(nrow(sonuc$veri), 4L)
    expect_null(sonuc$karar$aggregation)
    expect_identical(sonuc$karar$focus$columns, "Butce")
    expect_length(sonuc$karar$disclosures, 0L)
  }
})

test_that("toplama isteği toplanmış satırı ve biçimini taşır", {
  env <- .pk_soru_odagi_env()
  sonuc <- .pk_soru_odagi_uygula(env, list(filters = list(), aggregation = "sum"))
  expect_equal(sonuc$veri$Butce, 1000)
  expect_identical(sonuc$karar$aggregation, "sum")
  expect_identical(sonuc$karar$matched_rows, 4L)
})

test_that("toplanacak ölçü yoksa istek reddedilmez, durum açıkça bildirilir", {
  env <- .pk_soru_odagi_env()
  sonuc <- .pk_soru_odagi_uygula(env, list(filters = list(), aggregation = "sum"),
                                 .pk_soru_odagi_veri()["ProjeAdi"])
  expect_identical(nrow(sonuc$veri), 4L)
  expect_false(identical(sonuc$karar$action, "refuse"))
  expect_match(sonuc$karar$disclosures, "uygulanamadı", fixed = TRUE)
})

test_that("satır tavanını aşan küme sayım ve gruplama ile yine cevaplanır", {
  env <- .pk_soru_odagi_env(tavan = 2L)
  sayim <- .pk_soru_odagi_uygula(env, list(filters = list(), aggregation = "count"))
  expect_equal(sayim$veri$Adet, 4L)
  expect_identical(sayim$karar$aggregation, "count")
  grup <- .pk_soru_odagi_uygula(env, list(
    filters = list(), aggregation = "group_by", group_column = "ProjeAdi"
  ))
  expect_identical(names(grup$veri), c("ProjeAdi", "Adet"))
  expect_equal(sum(grup$veri$Adet), 4L)
})

test_that("sıfır satırın sayımı `Adet = 0` olarak cevaplanır", {
  env <- .pk_soru_odagi_env()
  sonuc <- .pk_soru_odagi_uygula(env, list(filters = list(), aggregation = "count"),
                                 .pk_soru_odagi_veri()[0, ])
  expect_identical(sonuc$veri$Adet, 0L)
})

test_that("filtre reddi özetleme isteğiyle aşılamaz", {
  env <- .pk_soru_odagi_env()
  gercek <- env$pk_apply_smart_filters_v2
  env$pk_apply_smart_filters_v2 <- function(data, filter_instructions, query = NULL) {
    sonuc <- gercek(data, filter_instructions, query)
    karar <- attr(sonuc, env$PK_FILTER_V2_ATTR, exact = TRUE)
    karar$action <- "refuse"
    attr(sonuc, env$PK_FILTER_V2_ATTR) <- karar
    sonuc
  }
  for (bicim in c("sum", "count", "group_by")) {
    sonuc <- .pk_soru_odagi_uygula(env, list(filters = list(), aggregation = bicim))
    expect_identical(sonuc$karar$action, "refuse")
  }
})
