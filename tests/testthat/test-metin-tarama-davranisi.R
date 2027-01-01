# Metin taramaları sözcük listesine ve kalıba değil karakter sınıfına dayanır.
.tarama_ortami <- function(...) {
  ortam <- new.env(parent = globalenv())
  for (dosya in c("utils_common.R", "helpers_pk_text_turkish.R", ...)) {
    source(file.path(resolve_repo_root_for_tests(), "R", dosya), encoding = "UTF-8", local = ortam)
  }
  ortam
}

test_that("tam sözcük araması Türkçe ekleri ve birleşen işaretleri ayırır", {
  e <- .tarama_ortami()
  say <- function(metin, aranan, ...) nrow(e$.pk_tam_gecisler(metin, aranan, ...))
  expect_identical(say("Açık, açıklama, Açık'ta (Açık)", "Açık"), 3L)
  expect_identical(say("Açıklama", "Açık"), 0L)
  expect_identical(say("çAçık", "Açık"), 0L)
  expect_identical(say(paste0("Acik", "\u0301"), "Acik"), 0L)
  expect_identical(say("Motor…", "Motor"), 1L)
  expect_identical(say("Motor…", "Motor", "…"), 0L)
  expect_identical(say("", "Motor"), 0L)
  # Kalıp gibi okunabilecek değerler düz metindir.
  expect_identical(say("P.1 ve Px1 ve (a|b)*", "P.1"), 1L)
  expect_identical(say("P.1 ve Px1 ve (a|b)*", "(a|b)*"), 1L)
})

test_that("yıl, kaçış ve indirme adresi taraması sınırları korur", {
  e <- .tarama_ortami("helpers_pk_query_selection_history.R")
  expect_identical(e$.pk_select_years("2024 ile 2025, P2023 ve 2024'te 1899 12024"), c("2024", "2025"))
  expect_length(e$.pk_select_years(""), 0L)
  expect_identical(e$.pk_kacis_coz("\\*a\\\\\\_b\\ç"), "*a\\_b\\ç")
  expect_identical(e$.pk_kacis_coz(""), "")
  sil <- e$.pk_select_remove_download
  expect_identical(sil("Özet [Bütçe.xlsx](session/a/dataobj/k?w=1) hazır"), "Özet  hazır")
  expect_identical(sil("Adres session/a/dataobj/k?w=1 burada"), "Adres  burada")
  expect_identical(sil("session/a/dataobj/k"), "")
  expect_identical(sil("Bağlantı yok"), "Bağlantı yok")
})

test_that("saat bileşenleri tek tek doğrulanır", {
  e <- .tarama_ortami("helpers_pk_packet_keys.R")
  saniye <- function(x) e$.pk_saat_saniyesi(paste0("2024-03-01", x))
  expect_identical(saniye(c(" 10:15", "T10:15:30", " 10:15:30.25+03:00", " 00:10 -0330", " 10:15Z")),
                   c(36900, 36930, 26130.25, 13200, 36900))
  expect_true(all(is.na(saniye(c("", " 24:00", " 10:60", " 10:15:60", " 10:15:30.", " 10:15+3", " 9:15", "x10:15")))))
  # Fark yazımında iki nokta yalnız saat ile dakika arasında olabilir.
  expect_true(all(is.na(saniye(c(" 10:15+:0300", " 10:15+030:0", " 10:15+0300:")))))
})

test_that("yalnız bu oturumda sunulmayan analiz dosyaları açıklamaya dönüşür", {
  e <- .tarama_ortami("helpers_messaging.R")
  kart <- function(oturum, anahtar) sprintf(
    '<a class="k" href="session/%s/dataobj/%s?w=1" target="_blank"><b>Şantiye.xlsx</b></a>', oturum, anahtar)
  html <- paste0("<p>", kart("o1", "pk_export_1"), kart("o1", "pk_export_2"), kart("o2", "pk_export_1"),
                 '<a href="https://ornek.test/dataobj/pk_export_1">dış</a>', kart("o1", "baska"), "</p>")
  sonuc <- e$mb_suresi_dolan_ekler(html, "o1", function(anahtar) identical(anahtar, "pk_export_1"))
  uyari <- "<em>Ek dosyanın süresi doldu. İndirmek için analizi yeniden çalıştırın.</em>"
  expect_identical(sonuc, paste0("<p>", kart("o1", "pk_export_1"), uyari, uyari,
                                 '<a href="https://ornek.test/dataobj/pk_export_1">dış</a>', kart("o1", "baska"), "</p>"))
  expect_identical(e$mb_suresi_dolan_ekler("<p>Yalın metin</p>", "o1", function(...) TRUE), "<p>Yalın metin</p>")
})
