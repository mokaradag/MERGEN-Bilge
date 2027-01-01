# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-takip-kapsami-davranisi.R
# Açıklama: Teslim edilen yanıttan sonraki soruya hangi adların, koşulların ve
#           konunun taşındığını sınar. Tekil, zincirleme ve derin analizi kapsar.
# ==============================================================================

testthat::local_edition(3)

if (!exists("pk_select_test_library", mode = "function")) {
  source(file.path(resolve_repo_root_for_tests(), "tests", "testthat", "helper_pk_selection.R"),
         encoding = "UTF-8")
}
pk_select_source_chain_for_tests()
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_packet_context_facts.R"), encoding = "UTF-8", local = globalenv())

.kapsam_yukle <- function(dosyalar) {
  e <- new.env(parent = globalenv())
  for (d in dosyalar) source(file.path(resolve_repo_root_for_tests(), "R", paste0(d, ".R")), local = e, encoding = "UTF-8")
  e
}

.kapsam_kosul <- function(...) {
  degerler <- list(...)
  .pk_scope_filter(lapply(names(degerler), function(ad)
    list(column = ad, operation = "equals", values = degerler[[ad]])))
}

.kapsam_baglam <- function(soru, cevap, filtre = character(), konu = NULL) {
  list(turns = list(list(role = "user", content = soru), list(role = "assistant", content = cevap)),
       source_filter = filtre, topic = konu, scope_known = TRUE)
}

# Kalkan koşullar: istemdeki sıra ve kullanıcının sözünden alınan dayanak.
.kapsam_kalkan <- function(soz, ...) lapply(c(...), function(no) list(no = as.integer(no), evidence = soz))

test_that("model cümlesindeki doğrulanmamış koşul etkin soruya kopyalanmaz", {
  b <- .kapsam_baglam("Riskleri göster", "R7 · Ali Demir")
  b$records <- c("tam/1" = "R7", "tam/1" = "Ali Demir")
  etkin <- pk_select_full_question("R7 kritik mi ve Ali Demir yalnız Ankara kayıtlarında kaç risk taşıyor?",
                                   b, "Bu kaç risk taşıyor?", list("R7", "Ali Demir"))
  expect_match(etkin, "R7, Ali Demir (aynı kayıtta)", fixed = TRUE)
  expect_false(grepl("Ankara|kritik", etkin))
})

test_that("proje numarası dönem sayılmaz, kalkan koşul yalnız bildirilen sütundur", {
  b <- .kapsam_baglam("2021 numaralı projenin 2024 bütçesi", "2021 bütçesi 10",
                      .kapsam_kosul(ProjeNo = "2021", Yil = "2024"))
  etkin <- pk_select_full_question("2021 numaralı projenin 2025 bütçesi", b, "Peki 2025?", list(), .kapsam_kalkan("2025", 2), list(2L))
  expect_match(etkin, "2021 numaralı projenin … bütçesi", fixed = TRUE)
  expect_match(etkin, "ProjeNo", fixed = TRUE)
  expect_false(grepl("2024", etkin, fixed = TRUE))
})

test_that("tarih aralığı değişince ve bütün yıllar istenince eski dönem kalkar", {
  aralik <- .pk_scope_filter(list(
    list(column = "Tarih", operation = "greater_or_equal", values = "2024-01-01"),
    list(column = "Tarih", operation = "less_or_equal", values = "2024-06-30"),
    list(column = "Ekip", operation = "equals", values = "Alfa")))
  b <- .kapsam_baglam("Alfa ekibinin ilk yarı maliyeti", "Toplam 10", aralik)
  etkin <- pk_select_full_question("Alfa ekibinin ikinci yarı maliyeti", b, "Peki ikinci yarı?", list(),
                                   .kapsam_kalkan("ikinci yarı", 1, 2))
  expect_false(grepl("2024-0", etkin, fixed = TRUE))
  expect_match(etkin, "Önceki koşulu kalkan sütunlar: Tarih", fixed = TRUE)
  expect_match(etkin, "Alfa", fixed = TRUE)

  b <- .kapsam_baglam("2024 maliyeti", "Toplam 10", .kapsam_kosul(Yil = "2024"))
  etkin <- pk_select_full_question("Bütün yılların maliyeti", b, "Bütün yıllar için?", list(),
                                   .kapsam_kalkan("Bütün yıllar", 1))
  expect_match(etkin, "Filtre: yok", fixed = TRUE)
  expect_false(grepl("2024", etkin, fixed = TRUE))
})

test_that("yazım farkı olan aynı soru bağımsız kalır, eksik takip alanı onarıma gider", {
  b <- .kapsam_baglam("Eski soru", "Eski yanıt")
  for (s in c("ISPARTA  bütçesi nedir", "Isparta butcesi nedir?", "ısparta bütçesi nedir ?"))
    expect_null(pk_select_full_question(s, b, "Isparta bütçesi nedir?", list()))
  expect_true(is.na(pk_select_full_question(NULL, b, "Peki bunlar?", NULL)))
  expect_true(is.na(pk_select_full_question("Başka kentin bütçesi", .kapsam_baglam("", "Eski yanıt"), "Bütçesi?", list())))
})

.kapsam_teslim <- function(s, e, soru, etkin, cevap, filtreler = NULL, olgular = NULL, istek = "r1", anahtar = "oda") {
  s$userData$pk_provenance_request_id <- istek
  pk_select_commit_selection(list(id = "q002", pk_pending_chat_key = anahtar, pk_original_question = soru,
                                  pk_effective_question = etkin), s)
  durum <- .pk_select_state_read(s)
  durum[[anahtar]]$pending_scope$request <- istek
  .pk_select_state_write(s, durum, anahtar)
  e$pk_provenance_stash(s, "\n\n---\n**Analiz Kaynağı**\nBütçe\n", istek, facts = olgular, filters = filtreler)
  e$pk_provenance_decorate(cevap, s, istek)
}

test_that("üçüncü takipte ilk konu ve yürütülen koşullar kaybolmaz", {
  e <- .kapsam_yukle("helpers_pk_provenance")
  s <- list(userData = new.env(parent = emptyenv()))
  f <- list(list(column = "Yil", operation = "equals", values = "2025"))
  cfg <- pk_select_config()
  ilk <- .kapsam_teslim(s, e, "2024 proje maliyetleri", NULL, "Atlas pahalı.",
                        list(modifyList(f[[1]], list(values = "2024"))))
  baglam <- function(gecmis, soru) {
    attr(gecmis, "pk_scope") <- .pk_select_state_read(s)$oda$scope
    pk_select_follow_up_context(gecmis, NULL, "q002", cfg, user_prompt = soru)
  }
  g <- list(list(type = "user", content = "2024 proje maliyetleri"), list(type = "ai", content = ilk))
  ikinci <- pk_select_full_question("2025 proje maliyetleri", baglam(g, "Peki 2025?"), "Peki 2025?", list(), .kapsam_kalkan("2025", 1), list(1L))
  yanit <- .kapsam_teslim(s, e, "Peki 2025?", ikinci, "Bora pahalı.", f, istek = "r2")
  g <- c(g, list(list(type = "user", content = "Peki 2025?"), list(type = "ai", content = yanit)))
  b <- baglam(g, "En yüksek hangisi?")
  ucuncu <- pk_select_full_question("2025 yılında en yüksek proje maliyeti hangisi?", b, "En yüksek hangisi?", list(), list())
  expect_match(ucuncu, "proje maliyetleri", fixed = TRUE)
  expect_match(ucuncu, '"2025"', fixed = TRUE)
  expect_false(grepl("2024", ucuncu, fixed = TRUE))
  expect_match(.pk_select_agreement_text("En yüksek hangisi?", b), "proje maliyetleri", fixed = TRUE)
})

test_that("uygulanamayan koşul soru metniyle takibe geri dönmez", {
  e <- .kapsam_yukle(c("helpers_pk_provenance", "helpers_pk_telemetry_base", "helpers_pk_telemetry"))
  gozlem <- list(applied_filters = list(list(column = "Ekip", operation = "equals", values = "Alfa")),
                 dropped_filters = list(list(filter = list(column = "Il", value = "Ankara"), reason = "politika")))
  s <- list(userData = new.env(parent = emptyenv()))
  cevap <- .kapsam_teslim(s, e, "Alfa ekibinin Ankara maliyeti", NULL, "Toplam 10.", e$.pk_observation_scope(gozlem))
  kapsam <- .pk_select_answer_scope(cevap, .pk_select_state_read(s)$oda$scope)
  expect_identical(kapsam$question, "Alfa ekibinin … maliyeti")
  expect_match(kapsam$filter, "Alfa", fixed = TRUE)
})

test_that("görünen grup adları ve ara tablo satırları takipte anılabilir, metindeki ad anılamaz", {
  e <- .kapsam_yukle(c("helpers_pk_filter_focus", "helpers_pk_packet_keys", "helpers_pk_packet_stats",
                       "helpers_pk_packet_context_facts", "helpers_pk_packet_highlights",
                       "helpers_pk_analysis_packet", "helpers_pk_result_size",
                       "helpers_pk_export_plan", "helpers_pk_answer_compose", "helpers_pk_provenance"))
  s <- list(userData = new.env(parent = emptyenv()))
  gruplar <- data.frame(Departman = c("Satış", "ArGe1"), Adet = c(4L, 2L))
  paket <- e$pk_packet_build(gruplar, list(id = "q", meta = list()),
                             list(aggregation = "group_by", focus = list(group = "Departman")))
  olgular <- e$pk_packet_context_facts(paket)
  cevap <- .kapsam_teslim(s, e, "Departman sayıları", NULL, "Satış 4, ArGe1 2. Uydurma ad.", olgular = olgular)
  b <- .pk_select_answer_scope(cevap, .pk_select_state_read(s)$oda$scope)
  expect_true(all(c("Satış", "ArGe1") %in% b$records))
  expect_false("Uydurma" %in% b$records)

  tablo <- data.frame(ProjeAdi = sprintf("P%02d", 1:20), Yonetici = paste("Kişi", letters[1:20]), Tutar = 200 - 1:20)
  odak <- list(columns = "Tutar", order = "desc")
  adlar <- e$pk_compose_visible_names(list(mode = "inline_table"), tablo, list(), odak)
  expect_length(adlar, 15L)
  olgular <- e$pk_record_name_facts(adlar, "tablo")
  cevap <- .kapsam_teslim(s, e, "Pahalı projeler", NULL, "P06 ve P17 · Kişi f", olgular = olgular, istek = "r2")
  b <- c(.pk_select_answer_scope(cevap, .pk_select_state_read(s)$oda$scope),
         list(turns = list(list(role = "assistant", content = cevap))))
  b$answer_body <- b$body
  expect_match(pk_select_full_question("P06 kimin?", b, "Altıncı kimin?", list("P06")), "P06", fixed = TRUE)
  expect_true(is.na(pk_select_full_question("P17 kimin?", b, "Bu kimin?", list("P17"))))
  expect_match(pk_select_full_question("P06 ve Kişi f", b, "Altıncı kimin?", list("P06", "Kişi f")), "aynı kayıtta", fixed = TRUE)
})

test_that("derin analizde yalnız başarılı sorguların uygulanan koşulu taşınır", {
  e <- .kapsam_yukle(c("helpers_pk_analysis_filters_base", "helpers_pk_analysis_filters", "helpers_pk_telemetry_base", "helpers_pk_telemetry",
                       "helpers_deep_analysis_reconcile"))
  e$pk_analysis_observe <- function(...) ""
  e$pk_provenance_stash <- function(..., filters) filters
  alfa <- list(column = "Ekip", operation = "equals", values = "Alfa")
  yil <- list(column = "Yil", operation = "equals", values = "2025")
  motor_v2 <- TRUE
  e$pk_engine_is_v2 <- function(...) motor_v2
  uygula <- function(gozlemler, uygulanan = list(), kunye = "künye") {
    g <- e$pk_deep_observation_helpers(NULL, NULL, "u", "s", "r", Sys.time())
    for (ad in names(uygulanan))
      e$.pk_filter_observation_store(list(request_id = "r", query_id = ad, question = "s"), uygulanan[[ad]])
    for (o in gozlemler) g$observe(o)
    g$stash(kunye)
  }
  basarili <- list(query_id = "a", outcome = "Basarili", filters = list(alfa))
  red <- list(query_id = "b", outcome = "Reddedildi", filters = list(yil))
  for (sira in list(list(basarili, red), list(red, basarili)))
    expect_match(.pk_scope_filter(uygula(sira)), "Alfa", fixed = TRUE)
  expect_true(is.na(.pk_scope_filter(uygula(list(basarili, modifyList(red, list(outcome = "Basarili")))))))

  # Gözlem yazılamayıp künye boş kalsa da bilinen koşul saklanır. Başarılı sorgu yoksa kapsam koşulsuz sayılmaz.
  expect_match(.pk_scope_filter(uygula(list(basarili), kunye = character())), "Alfa", fixed = TRUE)
  expect_true(is.na(.pk_scope_filter(uygula(list(red)))))

  # Eski motorda tanı kaydı yoksa istenen koşul doğrulanmış sayılmaz.
  motor_v2 <- FALSE
  expect_true(is.na(.pk_scope_filter(uygula(list(basarili)))))
  expect_length(uygula(list(modifyList(basarili, list(filters = NULL)))), 0L)

  # İstenen ama uygulanamayan koşul kapsama girmez, değeri unutulacaklara eklenir.
  istenen <- modifyList(basarili, list(filters = list(alfa, yil)))
  sonuc <- uygula(list(istenen), list(a = list(applied_filters = list(alfa),
    dropped_filters = list(list(filter = yil, reason = "tür uyuşmuyor")))))
  expect_length(sonuc, 1L)
  expect_identical(attr(sonuc, "dropped"), "2025")
})

test_that("v2 derin analizde kimliksiz ilk soru tek söyleşi kaydı açar", {
  s <- list(userData = new.env(parent = emptyenv()))
  temel <- function(user_prompt, chat_history, session, detail_level, stop_check) {
    anahtar <- pk_select_chat_key(chat_history, session)
    find_multiple_queries_with_ai(user_prompt, list(), session)
    anahtar
  }
  e <- new.env(parent = globalenv())
  e$pk_deep_analysis_process <- temel
  e$pk_engine_is_v2 <- function(...) TRUE
  e$pk_analysis_observe <- e$execute_single_deep_query <- e$pk_deep_select_multi_queries <- function(...) NULL
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_query_selection_deep.R"), local = e, encoding = "UTF-8")
  e$pk_select_queries_v2 <- function(prompt, library, chat_history, session, ...) {
    list(primary = list(id = "q001", pk_pending_chat_key = pk_select_chat_key(ilk, session)))
  }
  ilk <- list(list(type = "user", content = "2025 bütçesi"))
  expect_length(e$pk_deep_analysis_process("2025 bütçesi", ilk, s), 0L)
  expect_length(.pk_select_state_read(s), 1L)
  k <- names(.pk_select_state_read(s))
  pk_select_commit_selection(list(id = "q001", pk_pending_chat_key = k, pk_original_question = "2025 bütçesi"), s)
  takip <- c(ilk, list(list(type = "ai", content = "120 TL"), list(type = "user", content = "Peki 2026?")))
  expect_identical(pk_select_prior_query_id(s, pk_select_chat_key(takip, s)), "q001")
})

test_that("puan çelişkisi giderilince geçersiz kimlik geri gelmez, geçerli gereksinim korunur", {
  lib <- pk_select_test_library()
  olcu <- .pk_select_query_capabilities(lib[[2]])[1]
  yanit <- function(id, guven, diger, diger_guven, olculer, eksik = list()) as.character(jsonlite::toJSON(list(
    id = id, confidence = guven, reason = "gerekçe", missing_info = NULL,
    alternates = list(list(id = diger, confidence = diger_guven), list(id = "q003", confidence = 10L), list(id = "q004", confidence = 5L)),
    requirements = list(entity = NULL, measures = as.list(olculer), dates = list(), dimensions = list(), group_by = list(), unsupported = eksik)
  ), auto_unbox = TRUE, null = "null"))
  llm <- pk_select_stub_llm(list('{"candidates":["q001","q002","q003","q004"]}',
    yanit("q001", 70L, "q002", 95L, c(olcu, "measure.typo")), yanit("q002", 95L, "q001", 20L, character())))
  sonuc <- NULL
  utils::capture.output(sonuc <- pk_select_query_v2("Bütçe nedir?", lib, list(), llm_fn = llm$fn))
  expect_identical(sonuc$id, "q002")
  expect_identical(unlist(sonuc$pk_selection$requirements$measures), olcu)
  # Karşılanmayan ihtiyaç onarımda silinmez, katı kipte seçimi durdurur.
  onarim <- paste(vapply(llm$log$calls[[3]]$messages, function(m) m$content, ""), collapse = " ")
  expect_match(onarim, "measure.typo.*unsupported alanina yaz")
  llm <- pk_select_stub_llm(list('{"candidates":["q001","q002","q003","q004"]}',
    yanit("q001", 70L, "q002", 95L, c(olcu, "measure.typo")), yanit("q002", 95L, "q001", 20L, olcu, list("maliyet tutarı"))))
  utils::capture.output(sonuc <- pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"),
    pk_select_query_v2("Bütçe nedir?", lib, list(), llm_fn = llm$fn)))
  expect_null(sonuc$id)
  expect_true(nzchar(sonuc$refusal_message))
  # İlk yanıttaki ölçülerin hepsi geçersizse onarılan yanıt onları devralmaz.
  llm <- pk_select_stub_llm(list('{"candidates":["q001","q002","q003","q004"]}',
    yanit("q001", 70L, "q002", 95L, "measure.typo"), yanit("q002", 95L, "q001", 20L, olcu)))
  utils::capture.output(sonuc <- pk_select_with_env(c(MERGEN_PK_REQUIRE_CAPABILITY_MATCH = "TRUE"),
    pk_select_query_v2("Bütçe nedir?", lib, list(), llm_fn = llm$fn)))
  expect_identical(sonuc$id, "q002")
})

test_that("seçenek düğmesi sunucudan tıklamaya kadar teklif kimliğini ve sırayı korur", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node kullanılamıyor")
  skip_if_not_installed("withr")
  ortam <- .kapsam_yukle(c("helpers_pk_async_lifecycle", "server_observers_chat_ui"))
  ortam$showToast <- function(...) uyari <<- uyari + 1L
  giden <- NULL
  uyari <- 0L
  s <- list(userData = new.env(parent = emptyenv()), sendCustomMessage = function(tur, ileti) giden <<- list(tur, ileti))
  lib <- pk_select_library_index(list(list(id = "q1", name = "\u00a0"), list(id = "q2", name = paste0("Bütçe", "\u00a0")), list(id = "q3", name = "Takvim")))
  secim <- pk_select_chips(names(lib), lib)
  attr(secim, "sohbet") <- "oda"
  pk_select_remember_offer(s, secim, "oda", question = "Soru")
  expect_true(ortam$mergen_pk_emit_chips(list(session = s), secim, "ileti-1"))
  expect_identical(giden[[1]], "updateFollowupSuggestions")
  expect_identical(giden[[2]][c("kind", "offer")], list(kind = "secenek", offer = "ileti-1"))
  expect_identical(unlist(giden[[2]]$followups), c("q1", "Bütçe", "Takvim"))

  betik <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "secenek_dugmesi_davranisi.js")
  # Türkçe yük komut satırında kod sayfasına bağlı kalmasın.
  yuk <- stringi::stri_escape_unicode(as.character(jsonlite::toJSON(giden[[2]], auto_unbox = TRUE, null = "null")))
  yuk <- gsub('\\"', '"', yuk, fixed = TRUE)
  cikti <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, c(shQuote(betik), shQuote(yuk)), stdout = TRUE, stderr = TRUE, timeout = 60)))
  expect_null(attr(cikti, "status"), info = paste(cikti, collapse = "\n"))

  shiny::testServer(function(input, output, session) {
    session$userData$pk_select_state <- .pk_select_state_read(s)
    session$userData$giden <- list()
    ortam$chatUIObserversInit(input, session, shiny::reactiveValues(saved_chats = list(), messages = list(list(id = "ileti-1", type = "ai", content = "x"))),
      start_new_chat = function() NULL, send_message = function(p) session$userData$giden <- c(session$userData$giden, list(p)),
      render_welcome_screen = function(...) NULL, settings_data = NULL)
  }, {
    session$flushReact()
    tikla <- function(...) { session$setInputs(followup_question_clicked = list(...)); session$flushReact() }
    tikla(text = "Bütçe", teklif = "ileti-1", sira = "2", nonce = 1)
    expect_identical(vapply(session$userData$giden, function(p) p$text, ""), "2")
    tikla(text = "Bütçe", teklif = "ileti-0", sira = "2", nonce = 2)
    tikla(text = "Bütçe", teklif = "ileti-1", sira = "9", nonce = 3)
    expect_length(session$userData$giden, 1L)
  })
  expect_identical(uyari, 2L)
  expect_identical(pk_select_resolve_user_choice(s, "2", "oda"), "q2")
})

test_that("koşul yalnız kullanıcının kendi sözüne dayanarak kalkar", {
  kosul <- .kapsam_kosul(Ekip = "Alfa", Yil = "2024")
  b <- .kapsam_baglam("Alfa ekibinin 2024 maliyeti", "Toplam 10", kosul)
  sor <- function(tam, soz, kalkan) pk_select_full_question(tam, b, soz, list(), kalkan)
  # Yıl değişikliği ekip koşulunu kaldıramaz, uydurma söz hiçbirini kaldıramaz.
  expect_true(is.na(sor("2025 maliyeti", "Peki 2025?", .kapsam_kalkan("2025", 1, 2))))
  expect_true(is.na(sor("Bütün ekiplerin maliyeti", "Toplam ne?", .kapsam_kalkan("bütün ekipler", 1))))
  expect_true(is.na(sor("2025 maliyeti", "Peki 2025?", .kapsam_kalkan("2025", 3))))
  etkin <- sor("Bütün ekiplerin 2024 maliyeti", "Bütün ekipler için?", .kapsam_kalkan("Bütün ekipler", 1))
  expect_false(grepl("Alfa", etkin, fixed = TRUE))
  expect_match(etkin, '"2024"', fixed = TRUE)
  # Tam soruda hâlâ geçen değerin koşulu kalkmış sayılmaz, değişen filtre olarak görünür.
  etkin <- pk_select_full_question("Alfa ekibinin 2025 maliyeti", b, "Peki 2025 ve hepsi?", list(),
                                   c(.kapsam_kalkan("hepsi", 1), .kapsam_kalkan("2025", 2)), list(2L))
  expect_match(etkin, 'Değişen filtre .*"Ekip".*"Alfa"')
  expect_false(grepl("2024|kalkan sütunlar: Ekip", etkin))
})

test_that("yıla benzeyen yeni proje numarası eski numaranın koşulunu kaldırır", {
  sor <- function(tam, soz, dayanak, yeni, ...) pk_select_full_question(tam,
    .kapsam_baglam("Önceki soru", "Toplam 10", .kapsam_kosul(...)), soz, list(),
    list(list(no = 1L, evidence = dayanak, new_value = yeni)))
  etkin <- sor("2025 numaralı projenin bütçesi", "Peki 2025 numaralı proje?", "2025 numaralı proje", "2025", ProjeNo = "1234")
  expect_false(is.na(etkin))
  expect_false(grepl("1234", etkin, fixed = TRUE))
  expect_false(is.na(sor("PRJ-2025 bütçesi", "Peki PRJ-2025?", "PRJ-2025", "PRJ-2025", ProjeKodu = "PRJ-1234")))
  expect_false(is.na(sor("2025 numaralı projenin bütçesi", "Peki 2025 numaralı proje?", "2025 numaralı proje", "2025", ProjeNo = "123")))
  expect_false(is.na(sor("2025 numaralı projenin bütçesi", "Peki 2025 numaralı proje?", "2025 numaralı proje", 2025L, ProjeNo = "1234")))
  # Yıl isteği proje koşulunu kaldıramaz, sorudan alınmayan yeni değer kanıt olmaz.
  expect_true(is.na(sor("2025 bütçesi", "Peki 2025 yılı için?", "2025 yılı", NULL, ProjeNo = "1234")))
  expect_true(is.na(sor("2025 bütçesi", "Peki 2025 yılı için?", "2025 yılı", "1235", ProjeNo = "1234")))
  expect_true(is.na(sor("2025 bütçesi", "Peki 2025?", "2025", "2025", ProjeNo = "1234", Yil = "2024")))
})

test_that("aralığın yalnız bir ucu kalkabilir", {
  aralik <- .pk_scope_filter(list(
    list(column = "Tarih", operation = "greater_or_equal", values = "2024-01-01"),
    list(column = "Tarih", operation = "less_or_equal", values = "2024-06-30")))
  b <- .kapsam_baglam("Ocak ile haziran arası maliyet", "Toplam 10", aralik)
  etkin <- pk_select_full_question("Ocaktan eylüle maliyet", b, "Bitiş eylül olsun", list(), .kapsam_kalkan("eylül", 2))
  expect_match(etkin, "2024-01-01", fixed = TRUE)
  expect_false(grepl("2024-06-30", etkin, fixed = TRUE))
})

test_that("çok değerli koşul takip kapsamında bütün olarak taşınır", {
  degerler <- sprintf("Proje-%03d", 1:150)
  f <- .pk_scope_filter(list(list(column = "ProjeKodu", operation = "in", values = degerler)))
  expect_gt(nchar(f), 1500L)
  b <- .kapsam_baglam("Seçili projelerin maliyeti", "Toplam 10", f)
  etkin <- pk_select_full_question("Seçili projelerin en pahalısı", b, "En pahalısı hangisi?", list(), list())
  expect_match(etkin, "Proje-150", fixed = TRUE)
})

test_that("süzgeçte uygulanamayan değer ilk konudan da silinir", {
  s <- list(answer = pk_select_answer_digest("Toplam 10"), question = "Ankara maliyeti", dropped = "Ankara",
            topic = c("Ankara projeleri", NA), filter = character())
  kapsam <- .pk_select_answer_scope("Toplam 10", s)
  expect_identical(kapsam$topic, c("… projeleri", NA))
  expect_identical(kapsam$question, "… maliyeti")
})

test_that("odada farklı soranın takip sorusu önceki yanıta bağlanır", {
  # Oda yanıtı künyesiz kaydedilir, soran değişince oturumda kapsam kaydı bulunmaz.
  gecmis <- list(list(role = "user", content = "Alfa ekibinin 2024 maliyeti"),
                 list(role = "assistant", content = "En pahalı kayıt Atlas projesi."),
                 list(role = "user", content = "Bunun sorumlusu kim?"))
  oda <- list(userData = new.env(parent = emptyenv()))
  b <- pk_select_follow_up_context(gecmis, oda, "q001", pk_select_config(), user_prompt = "Bunun sorumlusu kim?")
  etkin <- pk_select_full_question("Atlas projesinin sorumlusu kim?", b, "Bunun sorumlusu kim?", list("Atlas"))
  expect_match(etkin, "Atlas", fixed = TRUE)
  expect_match(etkin, "Alfa ekibinin 2024 maliyeti", fixed = TRUE)
})

# Modelin bildirdiği değişiklik: sıra, kullanıcının sözü, yeni değer.
.kapsam_degisen <- function(no, soz, yeni = NULL) list(no = no, evidence = soz, new_value = yeni)

test_that("yıl taşıyan söz ay ve çeyrek koşulunu değiştirebilir", {
  sor <- function(tam, soz, kalkan, donem, ...) pk_select_full_question(tam,
    .kapsam_baglam("Önceki soru", "Toplam 10", .kapsam_kosul(...)), soz, list(), kalkan, donem)
  etkin <- sor("2024'ün tamamının maliyeti", "2024'ün tamamı?", list(.kapsam_degisen(2L, "2024'ün tamamı")), list(1L, 2L), Yil = "2024", Ay = "Mart")
  expect_match(etkin, '"column":"Yil".*"2024"')
  expect_false(grepl("Mart", etkin, fixed = TRUE))
  expect_false(is.na(sor("Nisan 2024 maliyeti", "Nisan 2024?", list(.kapsam_degisen(2L, "Nisan 2024", 4L)), list(1L, 2L), Yil = "2024", Ay = "3")))
  # Durum değeri çeyrek sözünde geçse de dönem dışı koşul yerinde kalır.
  etkin <- sor("Aktif kayıtların 2024 birinci çeyrek maliyeti", "1. çeyrek?", list(.kapsam_degisen(2L, "1. çeyrek", "1")), list(2L), Aktif = "1", Ceyrek = "3")
  expect_match(etkin, '"column":"Aktif"', fixed = TRUE)
  expect_false(grepl('"column":"Ceyrek"', etkin, fixed = TRUE))
})

test_that("yıla benzeyen kimlik dönem sayılmaz", {
  for (no in c("2024", "2025", "PRJ-2025")) {
    b <- .kapsam_baglam("Önceki soru", "Toplam 10", .kapsam_kosul(ProjeNo = no))
    red <- function(donem) pk_select_full_question("2026 bütçesi", b, "Peki 2026 yılı için?", list(),
                                                   list(.kapsam_degisen(1L, "2026 yılı")), donem)
    expect_true(is.na(red(list())))
    # Sütunun tanımlı rolü kimlikse modelin dönem bildirimi geçersizdir.
    b$roles <- c(ProjeNo = "id")
    expect_true(is.na(red(list(1L))))
    # Süren proje koşulu yeni yıl isteğini reddettirmez.
    etkin <- pk_select_full_question("Projenin 2026 yılı bütçesi", b, "Peki 2026 yılı için?", list(), list(), list())
    expect_match(etkin, paste0('"', no, '"'), fixed = TRUE)
  }
  # Tarih rolündeki sütun model bildirmese de dönemdir. Değişmeyen eski yıl sürdürülmez.
  b <- .kapsam_baglam("2024 maliyeti", "Toplam 10", .kapsam_kosul(Yil = "2024"))
  b$roles <- c(Yil = "date")
  expect_true(is.na(pk_select_full_question("2025 maliyeti", b, "Peki 2025?", list(), list(), list())))
  expect_false(is.na(pk_select_full_question("2025 maliyeti", b, "Peki 2025?", list(), .kapsam_kalkan("2025", 1), list())))
  meta <- list(Yil = list(role = "date"), Proje = list(role = "dimension", entity = "proje"), No = list(role = "id"), Tutar = list(role = "measure"), Bos = list())
  expect_identical(.pk_scope_roles(meta), c(Yil = "date", Proje = "id", No = "id", Tutar = "measure", Bos = ""))
  expect_null(.pk_scope_roles(NULL))
})

test_that("karşılaştırma, ekleme ve çıkarma eski değeri kaldırmaz", {
  sor <- function(tam, soz, kalkan, donem = list(), filtre) pk_select_full_question(tam,
    .kapsam_baglam("Önceki soru", "Toplam 10", filtre), soz, list(), kalkan, donem)
  tek <- .kapsam_kosul(Yil = "2024")
  etkin <- sor("2024 maliyetini 2023 ile karşılaştır", "2023 ile karşılaştır", list(.kapsam_degisen(1L, "2023 ile karşılaştır", "2023")), list(1L), tek)
  expect_match(etkin, 'Değişen filtre .*"2024"')
  expect_false(grepl("kalkan sütunlar|Filtre: yok", etkin))
  etkin <- sor("Ankara ve İzmir maliyeti", "İzmir'i de ekle", list(.kapsam_degisen(1L, "İzmir'i de ekle", "İzmir")), filtre = .kapsam_kosul(Il = "Ankara"))
  expect_match(etkin, 'Değişen filtre .*"Ankara"')
  etkin <- sor("Uzay dışındaki programlar", "Peki diğer programlar?", list(.kapsam_degisen(1L, "diğer programlar")), filtre = .kapsam_kosul(Program = "Uzay"))
  expect_match(etkin, 'Değişen filtre .*"Uzay"')
  coklu <- .pk_scope_filter(list(list(column = "Il", operation = "in", values = c("Ankara", "İzmir"))))
  etkin <- sor("Ankara maliyeti", "İzmir'i çıkar", list(.kapsam_degisen(1L, "İzmir'i çıkar")), filtre = coklu)
  expect_match(etkin, 'Değişen filtre .*"Ankara"')
  # Çok değerli koşulda yalnız bir ad değişirse öbür ad korunur.
  ekipler <- .pk_scope_filter(list(list(column = "Ekip", operation = "in", values = c("Alfa", "Beta"))))
  etkin <- sor("Alfa ve Gamma ekiplerinin maliyeti", "Diğer ekip kalsın, Beta yerine Gamma kullan",
               list(.kapsam_degisen(1L, "Beta yerine Gamma", "Gamma")), filtre = ekipler)
  expect_match(etkin, 'Değişen filtre .*"Alfa"')
  # Yeni değer eskisinin yerini aldıysa koşul kalkar.
  etkin <- sor("Gamma ekibinin maliyeti", "Peki Gamma?", list(.kapsam_degisen(1L, "Gamma", "Gamma")), filtre = ekipler)
  expect_match(etkin, "kalkan sütunlar: Ekip", fixed = TRUE)
  expect_false(grepl("Alfa|Beta", etkin))
  # Tarih aralığında eski dönem yılıyla anılır.
  aralik <- .pk_scope_filter(list(list(column = "Tarih", operation = "greater_or_equal", values = "2024-01-01"),
                                  list(column = "Tarih", operation = "less_or_equal", values = "2024-12-31")))
  etkin <- sor("2024 maliyetini 2023 ile karşılaştır", "2023 ile karşılaştır",
               lapply(1:2, .kapsam_degisen, "2023 ile karşılaştır", "2023"), list(1L, 2L), aralik)
  expect_match(etkin, "Değişen filtre .*2024-01-01.*2024-12-31")
})

test_that("kalan koşulların VE ile VEYA bölümleri korunur", {
  yaprak <- function(deger, bag) list(column = "Ekip", operation = "contains", logic = bag, values = list(deger))
  yapraklar <- list(yaprak("A", "and"), yaprak("B", "and"), yaprak("C", "or"))
  bag <- function(sira) vapply(.pk_scope_keep(yapraklar, sira), `[[`, "", "logic")
  expect_identical(bag(c(1L, 3L)), c("and", "and"))
  expect_identical(bag(2:3), c("and", "or"))
  expect_identical(bag(1:2), c("and", "and"))
  expect_length(.pk_scope_keep(yapraklar, integer()), 0L)
})

test_that("örtüşen ve yinelenen değerler önceki sorudan tek parça silinir", {
  expect_identical(.pk_scope_forget_values("Ankara Metro ve Ankara bütçesi", c("Ankara", "Ankara Metro")), "… ve … bütçesi")
  expect_identical(.pk_scope_forget_values("A A A A xyz", c("A A", "A")), "… xyz")
  expect_identical(.pk_scope_forget_values("Plan Plan Plan END", "Plan Plan"), "… END")
  expect_identical(.pk_scope_forget_values("Ankaralı ekip", "Ankara"), "Ankaralı ekip")
  expect_identical(.pk_scope_forget_values("Değişmez", character()), "Değişmez")
})

test_that("geçersiz koşul sırası ve bozuk dönem listesi kapsamı genişletmez", {
  b <- .kapsam_baglam("2024 maliyeti", "Toplam 10", .kapsam_kosul(Yil = "2024"))
  for (bozuk in list(NULL, list(0L), list(7L), list("bir"), list(NULL), list(a = list()), "1"))
    expect_true(is.na(pk_select_full_question("2025 maliyeti", b, "Peki 2025?", list(), .kapsam_kalkan("2025", 1), bozuk)))
})
