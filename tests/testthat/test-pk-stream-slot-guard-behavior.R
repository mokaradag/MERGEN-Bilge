# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-stream-slot-guard-behavior.R
# Açıklama: Çözülmemiş olgu yuvası (`{{fact:...}}`) canlı akışa, düşünce
#           paneline, kalıcı düşünce arşivine ve TTS metnine ULAŞMAZ; bekleyen
#           köken kaydı saklanamamış olsa bile (bayat istek, depo yok) ham yuva
#           ertelemeyi KENDİSİ tetikler. Yuva iki akış parçasına bölünebildiği
#           için yarım açıcı bir sonraki parçaya kadar tutulur.
#           Kaynak: R/helpers_pk_stream_slot_guard.R, R/helpers_pk_provenance_peek.R,
#           R/server_handler_true_streaming.R
# ==============================================================================

.pk_guard_env <- function() {
  kok <- resolve_repo_root_for_tests()
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  for (f in c("helpers_pk_fact_reference.R", "helpers_pk_provenance.R",
              "helpers_pk_provenance_peek.R", "helpers_pk_stream_slot_guard.R")) {
    source(file.path(kok, "R", f), encoding = "UTF-8", local = env)
  }
  env
}

.pk_guard_stream <- function(env, parcalar) {
  durum <- new.env(parent = emptyenv())
  durum$accumulated_text <- ""
  durum$defer_visible_text <- FALSE
  gonderilen <- character(0)
  for (p in parcalar) {
    durum$accumulated_text <- paste0(durum$accumulated_text, p)
    adim <- env$mergen_pk_stream_visible_step(durum)
    if (!is.null(adim)) gonderilen <- c(gonderilen, adim$delta)
  }
  list(sent = paste(gonderilen, collapse = ""), defer = durum$defer_visible_text)
}

test_that("ham yuva, kayıt olmasa da görünür akışı ertelemeye alır; yarım açıcı gönderilmez", {
  env <- .pk_guard_env()

  # Yuva iki parçaya bölünmüş: "{{fa" gönderilmeden tutulur, tamamlanınca akış ertelenir.
  s <- .pk_guard_stream(env, c("Toplam ", "{{fa", "ct:olcu.sum.overall.ab12cd}} saat ", "planlandi."))
  expect_identical(s$sent, "Toplam ")
  expect_true(s$defer)
  expect_false(grepl("{", s$sent, fixed = TRUE))

  # Tek parçada yuva: hiçbir yuva metni gönderilmez.
  s <- .pk_guard_stream(env, c("Ozet: {{fact:x.y}} kayit."))
  expect_identical(s$sent, "")
  expect_true(s$defer)

  # Yuva içermeyen metin ve tamamlanmayan açıcı: tutulan ek sonraki parçada serbest kalır.
  s <- .pk_guard_stream(env, c("Kod: {", "{ ad }} ve {x}", " bitti"))
  expect_identical(s$sent, "Kod: {{ ad }} ve {x} bitti")
  expect_false(s$defer)

  plan <- env$mergen_pk_stream_visible_plan("Sonuc {{ FACT : abc")
  expect_true(plan$defer)
  expect_identical(env$mergen_pk_stream_visible_plan("Metin {{f")$send_until, nchar("Metin "))
})

test_that("düşünce akışı yuvayı nötrler; bölünmüş yuva tamamlanana kadar tutulur", {
  env <- .pk_guard_env()
  durum <- new.env(parent = emptyenv())
  durum$accumulated_reasoning <- ""
  gonderilen <- character(0)
  for (p in c("Once ", "{{fact:olcu.s", "um.overall.ab12cd}} degerini ", "inceliyorum. {")) {
    durum$accumulated_reasoning <- paste0(durum$accumulated_reasoning, p)
    gonderilen <- c(gonderilen, env$mergen_pk_stream_reasoning_step(durum, FALSE))
  }
  gonderilen <- c(gonderilen, env$mergen_pk_stream_reasoning_step(durum, TRUE))
  canli <- paste(gonderilen, collapse = "")

  expect_false(grepl("{{", canli, fixed = TRUE))
  expect_false(grepl("fact:", canli, fixed = TRUE))
  expect_identical(canli, paste0("Once ", env$PK_FACT_REF_UNRESOLVED_TR, " degerini inceliyorum. {"))
  # Kalıcı arşiv metni de aynı nötrleyiciden geçer.
  expect_identical(env$mergen_pk_neutral_text(durum$accumulated_reasoning), canli)

  # Kapanmayan uzun açıcı süresiz tutulmaz; bozuk yuva olarak nötrlenir.
  uzun <- paste0("{{fact:", strrep("a", 250))
  r <- env$mergen_pk_stream_reasoning_release(uzun, 0L, FALSE)
  expect_identical(r$sent, nchar(uzun))
  expect_false(grepl("{{fact:", r$delta, fixed = TRUE))
})

test_that("köken kaydı yokken TTS ve benzetimli akış metni ham yuva taşımaz", {
  env <- .pk_guard_env()
  env$pk_provenance_blocks_streaming <- function(session, request_id = NULL) FALSE
  env$pk_provenance_defers_streaming <- function(session, request_id = NULL) FALSE

  metin <- "Toplam {{fact:olcu.sum.overall.ab12cd}} saat planlandi."
  out <- env$mergen_pk_block_mode_texts(metin, session = NULL, request_id = "req-1")
  expect_false(grepl("{{", out$tts, fixed = TRUE))
  expect_false(grepl("{{", out$display, fixed = TRUE))
  expect_true(grepl(env$PK_FACT_REF_UNRESOLVED_TR, out$tts, fixed = TRUE))

  # PK dışı sıradan metin değişmez.
  sade <- "Merhaba {{ ad }}, kod blogu {x} icerir."
  expect_identical(env$mergen_pk_block_mode_texts(sade, session = NULL)$tts, sade)
})

test_that("gerçek akış işleyicisi görünür ve düşünce metnini koruyucudan geçirir", {
  # Yorumlar ayıklanır: yorumda alıntılanan çağrı, silinmiş kodu gizleyemez.
  kaynak <- pk_test_strip_r_comments(paste(readLines(
    file.path(resolve_repo_root_for_tests(), "R", "server_handler_true_streaming.R"),
    warn = FALSE, encoding = "UTF-8"), collapse = "\n"))
  expect_true(grepl("gorunur <- mergen_pk_stream_visible_step(stream_env)", kaynak, fixed = TRUE))
  expect_true(grepl("delta = gorunur$delta", kaynak, fixed = TRUE))
  expect_true(grepl("mergen_pk_stream_reasoning_step(stream_env, FALSE)", kaynak, fixed = TRUE))
  expect_true(grepl("mergen_pk_stream_reasoning_step(stream_env, TRUE)", kaynak, fixed = TRUE))
  expect_true(grepl("mergen_pk_neutral_text(stream_env$accumulated_reasoning", kaynak, fixed = TRUE))
  # Ham parça doğrudan istemciye gitmez.
  expect_false(grepl("delta = batches$delta_text", kaynak, fixed = TRUE))
  expect_false(grepl("delta = batches$reasoning_text", kaynak, fixed = TRUE))
  expect_false(grepl("delta = recovery_plan$delta", kaynak, fixed = TRUE))
})

# --- Kaydı elde olan yanıt yuvaları dolarak akar ------------------------------

.pk_onizleme_env <- function() {
  env <- .pk_guard_env()
  for (f in c("helpers_pk_config.R", "helpers_pk_precision.R", "helpers_pk_packet_stats.R",
              "helpers_pk_fact_reference_scan.R", "helpers_pk_numeric_provenance.R")) {
    source(file.path(resolve_repo_root_for_tests(), "R", f), encoding = "UTF-8", local = env)
  }
  env
}

.pk_onizleme_olgulari <- function(env) {
  env$pk_measure_facts(c(1000, 250), "Butce", list(label = "Bütçe"), additive = TRUE)
}

.pk_onizleme_jetonu <- function(env, olgular, hesap = "sum") {
  olgu <- Filter(function(o) identical(o$aggregation, hesap), olgular)[[1]]
  env$pk_fact_reference_token(olgu$fact_id)
}

.pk_onizleme_akisi <- function(env, parcalar, olgular) {
  durum <- new.env(parent = emptyenv())
  durum$accumulated_text <- ""
  durum$defer_visible_text <- TRUE
  durum$pk_preview_facts <- olgular
  ekran <- character(0)
  gorunen <- ""
  for (p in parcalar) {
    durum$accumulated_text <- paste0(durum$accumulated_text, p)
    adim <- env$mergen_pk_stream_visible_step(durum)
    if (is.null(adim)) next
    gorunen <- if (is.null(adim$delta)) adim$text else paste0(gorunen, adim$delta)
    testthat::expect_identical(gorunen, adim$text)
    ekran <- c(ekran, gorunen)
  }
  list(ekran = ekran, durum = durum)
}

test_that("yuvalı yanıt değerleri dolarak akar, ham yuva hiçbir adımda görünmez", {
  env <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(env)
  metin <- sprintf("## Özet\nToplam bütçe %s düzeyinde.\n\nEn yüksek değer %s olarak görünüyor. Bitti.\n",
                   .pk_onizleme_jetonu(env, olgular), .pk_onizleme_jetonu(env, olgular, "max"))
  for (boy in c(1L, 7L, 40L)) {
    bas <- seq(1L, nchar(metin), by = boy)
    akis <- .pk_onizleme_akisi(env, substring(metin, bas, bas + boy - 1L), olgular)
    expect_gt(length(akis$ekran), 2L)
    expect_false(any(grepl("{{", akis$ekran, fixed = TRUE)))
    son <- akis$ekran[length(akis$ekran)]
    # Parça parça çözülen metin, tek seferde çözülenle aynıdır.
    expect_identical(son, env$pk_numeric_provenance_validate(metin, olgular)$kept)
    expect_match(son, "Toplam bütçe 1.250 düzeyinde.", fixed = TRUE)
  }
})

test_that("değer paketteki gibi yuvanın önüne kopyalansa da iki kez görünmez", {
  env <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(env)
  akis <- .pk_onizleme_akisi(env, c("Toplam 1.250 ", .pk_onizleme_jetonu(env, olgular), " oldu. "), olgular)
  expect_false(any(grepl("1.250 1.250", akis$ekran, fixed = TRUE)))
  expect_match(akis$ekran[length(akis$ekran)], "Toplam 1.250 oldu.", fixed = TRUE)
})

test_that("önizleme `block` kipinde, kayıt yokken ve hata hâlinde kapalıdır", {
  env <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(env)
  env$pk_provenance_peek <- function(session, request_id = NULL) list(facts = olgular)
  expect_identical(env$mergen_pk_stream_preview_facts(NULL, "r1", FALSE), olgular)
  expect_null(env$mergen_pk_stream_preview_facts(NULL, "r1", TRUE))
  expect_null(env$mergen_pk_stream_preview_facts(NULL, "r1", NULL))
  env$pk_provenance_peek <- function(session, request_id = NULL) stop("kayıt okunamadı")
  expect_null(env$mergen_pk_stream_preview_facts(NULL, "r1", FALSE))

  expect_length(.pk_onizleme_akisi(env, c("Toplam ", "bütçe yüksek. "), NULL)$ekran, 0L)
  env$pk_numeric_provenance_validate <- function(...) stop("çözümleyici hatası")
  akis <- .pk_onizleme_akisi(env, c("Toplam ", "bütçe yüksek. "), olgular)
  expect_length(akis$ekran, 0L)
  expect_null(akis$durum$pk_preview_facts)
})

test_that("satır sonu sayıyı izleyen çok satırlı olgu yuvasını ayırmaz", {
  env <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(env)
  jeton <- sub("fact:", "fact:\n", .pk_onizleme_jetonu(env, olgular), fixed = TRUE)
  metin <- paste0("Toplam 1.250\n", jeton, " oldu. ")
  akis <- .pk_onizleme_akisi(env, strsplit(metin, "", fixed = TRUE)[[1]], olgular)
  expect_false(any(grepl("{{", akis$ekran, fixed = TRUE)))
  expect_identical(tail(akis$ekran, 1L), env$pk_numeric_provenance_validate(metin, olgular)$kept)
  expect_match(tail(akis$ekran, 1L), "1.250 oldu.", fixed = TRUE)
})

test_that("tam yuva korunur, izleyen yarım yuva ve yinelenebilecek tutar bekler", {
  e <- .pk_onizleme_env()
  f <- .pk_onizleme_olgulari(e)
  j <- .pk_onizleme_jetonu(e, f)
  for (x in c("1.250 ", "1.250 TL\n", "1.250\n")) {
    a <- .pk_onizleme_akisi(e, c(paste0("Tutar ", x), "{{fact:"), f)
    expect_false(any(grepl("1.250", a$ekran, fixed = TRUE)))
    a <- .pk_onizleme_akisi(e, c(paste0("Tutar ", x), j, " oldu. "), f)
    expect_identical(tail(a$ekran, 1), e$pk_numeric_provenance_validate(paste0("Tutar ", x, j, " oldu. "), f)$kept)
  }
  a <- .pk_onizleme_akisi(e, c(paste0("Aralık ", sub("}}", " }}", j)), "–{{fact:b"), f)
  expect_match(tail(a$ekran, 1), "1.250", fixed = TRUE)
  expect_false(any(grepl("{{", a$ekran, fixed = TRUE)))
  for (parca in c(paste0("Tutar ", j, "\n"), paste0(j, "\n"), paste0("- ", j, "\n"))) {
    metin <- strrep(parca, 10)
    a <- .pk_onizleme_akisi(e, rep(parca, 10), f)
    expect_gt(a$durum$pk_preview_done$chars, 0)
    expect_identical(tail(a$ekran, 1), e$pk_numeric_provenance_validate(metin, f)$kept)
    expect_false(any(grepl("{{", a$ekran, fixed = TRUE)))
  }
  metin <- paste0(strrep("Metin ", 850), j, " bitti. ")
  a <- .pk_onizleme_akisi(e, c(metin, " "), f)
  expect_match(tail(a$ekran, 1), "1.250 bitti.", fixed = TRUE)
})

test_that("çok sözcüklü birimin ilk parçası önizlemede kalıcılaşmaz", {
  e <- .pk_onizleme_env()
  f <- e$pk_measure_facts(c(1000, 250), "Karbon", list(label = "Karbon", unit = "ton karbon"), additive = TRUE)
  parcalar <- c(paste0("Toplam ", .pk_onizleme_jetonu(e, f), "\n"), "ton ", "karbon oldu. ")
  a <- .pk_onizleme_akisi(e, parcalar, f)
  expect_identical(tail(a$ekran, 1), e$pk_numeric_provenance_validate(paste0(parcalar, collapse = ""), f)$kept)
  expect_false(any(grepl("karbon\\s+ton", a$ekran)))
})

test_that("gösterim sınırı doğrulanan olguyu bozmaz ve yarım sayı yayımlamaz", {
  e <- .pk_onizleme_env()
  e$mergen_stream_text_char_limit <- function(kind) 1000L
  f <- .pk_onizleme_olgulari(e)
  j <- .pk_onizleme_jetonu(e, f)
  ham <- paste0("Tutar ", j, ". ", strrep("Özet. ", 220))
  for (kip in c("off", "log", "block")) {
    sonuc <- e$pk_numeric_provenance_apply(ham, f, kip)
    expect_match(sonuc$text, "1.250", fixed = TRUE)
    expect_match(sonuc$text, "kısaltıldı", fixed = TRUE)
    expect_false(sonuc$blocked)
  }
  expect_false(grepl("123", e$.pk_answer_cap(paste0(strrep("ş", 996), "123456 TL"))))
  uzun <- paste0(strrep(paste0(j, " oldu. "), 30), "son. ")
  a <- .pk_onizleme_akisi(e, uzun, f)
  expect_identical(tail(a$ekran, 1), e$pk_numeric_provenance_apply(uzun, f, "log")$text)
})

test_that("sınır değeri ve rakam içeren birimi bölmez", {
  e <- .pk_onizleme_env()
  for (birim in c("m2", "m3")) for (sinir in 6:11) {
    e$mergen_stream_text_char_limit <- function(kind) sinir
    expect_false(grepl("25", e$.pk_answer_cap(paste("Alan 25", birim, "ve devamı"))))
  }
})

test_that("sınır, çözülen değeri birimi ve adıyla birlikte tutar ya da bütünüyle bırakır", {
  e <- .pk_onizleme_env()
  sinirla <- function(metin, n, olgular = NULL) {
    e$mergen_stream_text_char_limit <- function(kind) n
    sub(e$.PK_ANSWER_CAP_NOTE, "", e$.pk_answer_cap(metin, olgular), fixed = TRUE)
  }
  for (birim in c("TL/saat", "kg/m2", "kg/m³", "kişi/saat", "ton karbon", "°C")) {
    metin <- paste("Birim değer 100", birim, "olarak hesaplandı ve eklendi")
    tam <- nchar(paste("Birim değer 100", birim))
    for (n in 13:(tam - 1L)) expect_false(grepl("100", sinirla(metin, n)), info = paste(birim, n))
    olgu <- list(list(fact_id = "a", display = paste("100", birim)))
    for (n in 13:(tam - 1L)) expect_false(grepl("100", sinirla(metin, n, olgu)), info = paste(birim, n))
  }
  for (n in 7:24) expect_false(grepl("2026", sinirla("Zaman 2026-12-29 11:29:37 kaydı", n)))
  expect_false(grepl("1", sinirla(paste0(strrep("1", 160), " son"), 130)))
  ad <- list(list(fact_id = "a", display = "Kuzey Hattı Yenileme"))
  expect_identical(sinirla("Proje: Kuzey Hattı Yenileme bitti", 15, ad), "Proje: ")
  expect_match(sinirla("Toplam 1.250 TL oldu. Diğer konu sürüyor ve bitmedi", 40), "1.250 TL oldu. Diğer konu", fixed = TRUE)
})

test_that("yalnız başlık kalan yanıt her sınırda deterministik yedeğe döner", {
  e <- .pk_onizleme_env()
  f <- .pk_onizleme_olgulari(e)
  ham <- paste0(strrep("## Genel bakış\n", 80), "Hesap 987654 TL.")
  for (n in c(1000L, 2000L)) {
    e$mergen_stream_text_char_limit <- function(kind) n
    sonuc <- e$pk_numeric_provenance_apply(ham, f, "block", "Yedek özet")
    expect_true(sonuc$blocked)
    expect_match(sonuc$text, "Yedek özet", fixed = TRUE)
  }
})

test_that("pencere sınırında bölünen birim ve baştaki tek yuva önizlemeyi durdurmaz", {
  e <- .pk_onizleme_env()
  f <- e$pk_measure_facts(c(1000, 250), "Karbon", list(label = "Karbon", unit = "ton karbon"), additive = TRUE)
  j <- .pk_onizleme_jetonu(e, f)
  for (bosluk in 0:14) {
    parcalar <- c(paste0(strrep("a", 4096L - nchar(j) - bosluk), " ", j, " ton "), "karbon oldu. ", "Sonraki cümle geldi. ")
    a <- .pk_onizleme_akisi(e, parcalar, f)
    expect_match(tail(a$ekran, 1), "Sonraki cümle", fixed = TRUE)
    expect_false(any(grepl("karbon\\s+ton", a$ekran)))
  }
  f <- .pk_onizleme_olgulari(e)
  j <- .pk_onizleme_jetonu(e, f)
  parcalar <- c(paste("Toplam", j, "oldu. "), rep(strrep("metin ", 160), 7), "Bir cümle. ", "Son cümle. ")
  a <- .pk_onizleme_akisi(e, parcalar, f)
  expect_match(tail(a$ekran, 1), "Son cümle", fixed = TRUE)
  expect_identical(tail(a$ekran, 1), e$pk_numeric_provenance_validate(paste0(parcalar, collapse = ""), f)$kept)
})

test_that("art arda kod işaretli adların ikisi de çözülür", {
  e <- .pk_onizleme_env()
  ad <- function(id, d) list(fact_id = id, display = d, value = d, aggregation = "record_name", group_keys = id)
  s <- e$pk_numeric_provenance_validate("`{{fact:a}}`{{fact:b}}` son", list(ad("a", "Alfa"), ad("b", "Beta")))
  expect_match(s$kept, "Alfa", fixed = TRUE)
  expect_match(s$kept, "Beta", fixed = TRUE)
  expect_false(grepl("fact:", s$kept, fixed = TRUE))
})

test_that("planlama satırı önizlemeden çıkarılırken ham imleç korunur", {
  e <- .pk_onizleme_env()
  source(file.path(resolve_repo_root_for_tests(), "R", "utils_common.R"), local = e, encoding = "UTF-8")
  parcalar <- c("We need to inspect the results.\nAnaliz hazır. ", strrep("Bulgu. ", 100), "Bitti. ")
  a <- .pk_onizleme_akisi(e, parcalar, .pk_onizleme_olgulari(e))
  expect_false(any(grepl("We need", a$ekran)))
  expect_identical(trimws(tail(a$ekran, 1)), e$strip_planner_text(paste0(parcalar, collapse = "")))
})

test_that("yuvanın önündeki yüzde ve para simgesi yuvayla birlikte çözülür", {
  e <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(e)
  j <- .pk_onizleme_jetonu(e, olgular)
  for (simge in c("%", "\u20ba", "$ ", "\u20ac")) {
    metin <- paste0("Toplam ", simge, j, " oldu. ")
    akis <- .pk_onizleme_akisi(e, strsplit(metin, "", fixed = TRUE)[[1]], olgular)
    expect_false(any(endsWith(trimws(akis$ekran), trimws(simge))))
    expect_identical(tail(akis$ekran, 1L), e$pk_numeric_provenance_validate(metin, olgular)$kept)
  }
})

test_that("yanıt hangi harfte durursa dursun yarım yuva metinde kalmaz", {
  e <- .pk_onizleme_env()
  olgular <- .pk_onizleme_olgulari(e)
  metin <- paste0("Toplam ", .pk_onizleme_jetonu(e, olgular), " ve {not} kaldı.")
  for (n in seq_len(nchar(metin))) {
    kesik <- e$mergen_pk_stream_open_slot_cut(substr(metin, 1L, n))
    gorunen <- e$pk_numeric_provenance_validate(kesik, olgular)$kept
    expect_false(any(stringi::stri_detect_fixed(gorunen, c("değer yok", "{{", "fact"))), info = kesik)
    expect_true(startsWith(metin, kesik))
  }
  expect_identical(e$mergen_pk_stream_open_slot_cut(metin), metin)
  expect_identical(e$mergen_pk_stream_open_slot_cut(""), "")
})
