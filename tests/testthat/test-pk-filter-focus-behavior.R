# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-filter-focus-behavior.R
# Açıklama: Filtre adımındaki modelin bildirdiği soru odağının doğrulanmasını ve
#           özetleme isteğinin ölçü sütunlarını silmemesini sınar.
# ==============================================================================

testthat::local_edition(3)

.pk_soru_odagi_env <- function(tavan = 100L) {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (dosya in c("helpers_pk_ascii_tokens.R", "helpers_pk_text_turkish.R", "helpers_pk_filter_compile.R",
                  "helpers_pk_filter_group.R", "helpers_pk_filter_policy.R",
                  "helpers_pk_packet_keys.R", "helpers_pk_analysis_packet.R", "helpers_pk_analysis_filters_v2.R", "helpers_pk_filter_focus.R")) {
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

test_that("sıralama yönü yalnızca sözleşmedeki iki kodla kabul edilir", {
  env <- .pk_soru_odagi_env()
  yon <- function(deger) env$pk_filter_focus(list(focus_columns = "Butce", order = deger),
                                             .pk_soru_odagi_veri())$order
  expect_identical(yon("desc"), "desc")
  expect_identical(yon("asc"), "asc")
  for (deger in list(NULL, "azalan", "", NA, list(), list(list(a = 1)), 3)) {
    expect_identical(yon(deger), character(0))
  }
})

test_that("tablo görünümü kaydı tanıtan sütunla başlar ve odak sütununa göre sıralanır", {
  env <- .pk_soru_odagi_env()
  veri <- .pk_soru_odagi_veri()
  veri$Durum <- c("Açık", "Kapalı", "Açık", "Açık")
  gorunum <- env$pk_focus_view(veri, list(columns = "Butce", order = "desc"))
  expect_identical(names(gorunum$data), c("ProjeAdi", "Butce", "Durum"))
  expect_identical(gorunum$data$Butce, c(400, 300, 200, 100))
  expect_identical(gorunum$sorted_by, "Butce")
  expect_identical(env$pk_focus_view(veri, list(columns = "Butce", order = "asc"))$data$Butce, veri$Butce)
  # Odakta metin sütunu varsa tanıtıcı odur.
  expect_identical(names(env$pk_focus_view(veri, list(columns = c("Butce", "Durum")))$data)[1:2],
                   c("Durum", "Butce"))
})

test_that("yön ya da odak yoksa kayıt sırası korunur, bozuk girdi hata üretmez", {
  env <- .pk_soru_odagi_env()
  veri <- .pk_soru_odagi_veri()
  expect_identical(env$pk_focus_view(veri, NULL)$data, veri)
  expect_identical(env$pk_focus_view(veri, list(columns = "Yok", order = "desc"))$data, veri)
  yonsuz <- env$pk_focus_view(veri, list(columns = "Butce"))
  expect_identical(yonsuz$data$Butce, veri$Butce)
  expect_null(yonsuz$sorted_by)
  # Metin sütunu ve boş veri.
  expect_identical(env$pk_focus_view(veri, list(columns = "ProjeAdi", order = "desc"))$data$ProjeAdi,
                   sort(veri$ProjeAdi, decreasing = TRUE))
  expect_identical(nrow(env$pk_focus_view(veri[0, ], list(columns = "Butce", order = "desc"))$data), 0L)
})

test_that("sıralama tam zaman ve büyük tam sayı ayrımını korur", {
  env <- .pk_soru_odagi_env()
  veri <- data.frame(Ad = c("b", "c", "a"), Puan = c(Inf, 12, 1),
    Zaman = as.POSIXct("2026-01-01", tz = "UTC") + c(0.01, 0.03, 0.02))
  for (sutun in c("Puan", "Zaman", "Ad")) {
    x <- env$pk_focus_view(veri, list(columns = sutun, order = "desc"), 1L, 2L)
    expect_identical(x$data$Ad, "c")
  }
  bozuk <- env$pk_filter_focus(list(focus_columns = c("Yok", "Puan"), order = "desc"), veri)
  expect_length(bozuk$order, 0L)
  skip_if_not_installed("bit64")
  veri$Kod <- bit64::as.integer64(c("9007199254740992", "9007199254740993", "1"))
  expect_identical(env$pk_focus_view(veri, list(columns = "Kod", order = "desc"))$data$Ad[1], "c")
})

test_that("sayım için sunulan tablo ayrıntılı çalışma kümesinden ayrıdır", {
  env <- .pk_soru_odagi_env()
  veri <- transform(.pk_soru_odagi_veri(), Adet = 999)
  for (tur in c("count", "group_by")) {
    x <- .pk_soru_odagi_uygula(env, list(aggregation = tur, group_column = "ProjeAdi"), veri)
    expect_equal(nrow(x$veri), 4L)
    expect_equal(sum(x$karar$summary[[2]]), 4L)
    expect_false("Adet" %in% names(x$karar$summary))
  }
})

test_that("dosya biçimi özetin yerine ayrıntı satırlarını geçirmez", {
  skip_if_not_installed("readxl")
  skip_if_not_installed("writexl")
  kok <- resolve_repo_root_for_tests()
  env <- .pk_soru_odagi_env(500L)
  source(file.path(kok, "R/config_source_manifest.R"), encoding = "UTF-8", local = env)
  for (yol in grep("^R/helpers_pk_", env$source_manifest_runtime_paths, value = TRUE)) {
    source(file.path(kok, yol), encoding = "UTF-8", local = env)
    if (endsWith(yol, "helpers_pk_analysis_result.R")) break
  }
  sorgu <- list(id = "Kirilim", name = "Kırılım", meta = list(column_meta = list(
    Departman = list(role = "dimension"), Kisi = list(role = "dimension"),
    Butce = list(role = "measure", additive = TRUE, aggregate = "sum"))))
  for (ad in c("bootstrap", "artifact")) {
    source(file.path(kok, "R", paste0("helpers_pk_async_", ad, ".R")), local = env, encoding = "UTF-8")
  }
  temizlik <- list()
  on.exit(for (fn in temizlik) fn(), add = TRUE)
  oturum <- list(userData = new.env(), onSessionEnded = function(fn) temizlik <<- c(temizlik, list(fn)),
                 registerDataObj = function(...) "session/deneme")
  for (n in 200:201) {
    veri <- data.frame(Departman = rep_len(c("A", "B"), n), Kisi = paste0("Kisi", seq_len(n)),
                       Butce = 94000 + seq_len(n))
    for (kip in c("ekran", "ozet", "ayrinti")) {
      ayrinti <- kip == "ayrinti"
      istek <- switch(kip, ekran = "Departman başına kaç kişi var?",
                      ozet = "Departmanlara göre kayıt sayılarını yalnızca özet olarak Excel'e aktar.",
                      ayrinti = "Departmanlara göre tüm kişi ve bütçe kayıtlarını Excel'e aktar.")
      talimat <- list(status = "ok", aggregation = if (ayrinti) "list" else "group_by",
                      filters = list(), group_column = "Departman", focus = list(group = "Departman"))
      x <- .pk_soru_odagi_uygula(env, talimat, veri)
      isci <- n == 201L && kip != "ekran"
      hedef <- if (isci) env$pk_async_worker_session(list(username = "deneme", request_id = "istek")) else oturum
      sonuc <- env$.pk_result_v2(x$veri, veri, sorgu, istek, "summary", x$karar, talimat, hedef)
      if (isci) {
        expect_length(sonuc$pk_attachment$files, 1L)
        expect_null(sonuc$pk_attachment$files[[1]]$url)
        sunum <- env$mergen_pk_serve_worker_artifact(sonuc, oturum)
        expect_true(sunum$ok)
        sonuc <- sunum$result
        expect_identical(sonuc$pk_attachment$files[[1]]$url, "session/deneme")
      }
      expect_equal(nrow(sonuc$data), if (ayrinti) n else 2L)
      if (kip == "ekran") {
        expect_match(sonuc$pk_fallback_text, "100 kayıt", fixed = TRUE)
        if (n == 201) expect_match(sonuc$pk_fallback_text, "101 kayıt", fixed = TRUE)
        expect_null(sonuc$pk_attachment)
        next
      }
      yol <- sonuc$pk_attachment$files[[1]]$path
      sayfa <- readxl::read_excel(yol, sheet = "Veri")
      unlink(yol)
      if (ayrinti) {
        expect_setequal(sayfa[[2]], veri$Kisi)
        expect_setequal(sayfa[[3]], veri$Butce)
      } else {
        expect_equal(ncol(sayfa), 2L)
        expect_equal(sayfa[[2]][match(c("A", "B"), sayfa[[1]])], c(n - 100, 100))
      }
    }
  }
})

test_that("sıralama sütunu görünmese de tarih ve tam sayı duyarlılığı korunur", {
  e <- .pk_soru_odagi_env()
  d <- data.frame(Ad = c("A", "B", "C"), Gun = c("02.02.2025", "31.01.2025", NA))
  x <- e$pk_focus_view(d, list(columns = "Gun", order = "asc"), max_cols = 1L)
  expect_identical(x$data[[1]], d$Gun[c(2, 1, 3)])
  expect_identical(x$sort_type, "date")
})

test_that("görünmeyen büyük tam sayı sütunu sıralanır", {
  skip_if_not_installed("bit64")
  e <- .pk_soru_odagi_env()
  d <- data.frame(Ad = c("A", "B", "C"))
  d$Kod <- bit64::as.integer64(c("9007199254740992", "9007199254740993", NA))
  y <- e$pk_focus_view(d, list(columns = "Kod", order = "desc"), max_cols = 1L)
  expect_identical(y$data$Ad, c("B", "A", "C"))
})

test_that("liste, boş bildirim ile geçersiz kırılımı ayırır ve yedek sütun seçmez", {
  e <- .pk_soru_odagi_env()
  for (tur in list(NULL, "", "list", "none")) {
    for (ad in list("Yok", c("ProjeAdi", "Yok"), "", character())) {
      x <- .pk_soru_odagi_uygula(e, list(aggregation = tur, group_column = ad, filters = list()))
      expect_identical(identical(x$karar$action, "refuse"), "Yok" %in% ad)
    }
  }
})

test_that("gerçek sütun adları özetleme değişkenlerini gölgelemez", {
  e <- .pk_soru_odagi_env()
  for (isim in c("deger", "group_col", "sayac", "N", ".N")) {
    d <- setNames(data.frame(a = c("A", "A", "B"), b = c(1, 2, 3)), c(isim, "Miktar"))
    x <- e$.pk_filtre_ozeti(d, list(aggregation = "group_by", group_column = isim), NULL)
    expect_equal(x[[2]], c(2, 1))
  }
})

test_that("grup sayımında eşit adaylar tablo ve paket için aynı anahtarla sıralanır", {
  e <- .pk_soru_odagi_env(1L)
  d <- data.frame(Ekip = c("Z", "B", "A", "Ç", "Z"))
  for (yon in c("asc", "desc")) {
    istek <- list(aggregation = "group_by", filters = list(), group_column = "Ekip",
                  focus = list(columns = "Adet", group = "Ekip", order = yon))
    x <- .pk_soru_odagi_uygula(e, istek, d)$veri
    y <- .pk_soru_odagi_uygula(e, istek, d[5:1, , drop = FALSE])$veri
    expect_identical(x$Ekip, y$Ekip)
    expect_length(x$Ekip, 4L)
  }
})

test_that("tek gruptaki büyük tam sayı taşması kısmi toplam üretmez", {
  skip_if_not_installed("bit64")
  e <- .pk_soru_odagi_env()
  d <- data.frame(Ekip = c("A", "A", "B"), Tutar = bit64::as.integer64(c("9223372036854775807", "1", "3")))
  istek <- list(aggregation = "sum", group_column = "Ekip", focus = list(columns = "Tutar"))
  expect_match(e$.pk_filtre_ozeti(d, istek, NULL), "taşma")
  d$Tutar[1] <- bit64::as.integer64("9007199254740992")
  expect_identical(as.character(e$.pk_filtre_ozeti(d, istek, NULL)$Tutar), c("9007199254740993", "3"))
})
