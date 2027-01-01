# ==============================================================================
# Dosya Yolu: tests/testthat/test-pk-takip-surekliligi-davranisi.R
# Açıklama: Ret, hata, yeniden oluşturma ve seçenek tıklamasından sonra takip
#           sorusunun son teslim edilen yanıta bağlı kaldığını sınar.
# ==============================================================================

testthat::local_edition(3)

if (!exists("pk_select_test_library", mode = "function")) {
  source(file.path(resolve_repo_root_for_tests(), "tests", "testthat", "helper_pk_selection.R"),
         encoding = "UTF-8")
}
pk_select_source_chain_for_tests()
source(file.path(resolve_repo_root_for_tests(), "R", "helpers_pk_packet_context_facts.R"), encoding = "UTF-8", local = globalenv())

.surek_ortam <- function(...) {
  e <- new.env(parent = globalenv())
  for (d in c("helpers_pk_provenance", ...))
    source(file.path(resolve_repo_root_for_tests(), "R", paste0(d, ".R")), local = e, encoding = "UTF-8")
  e
}

.surek_soru <- function(metin) list(type = "user", content = metin)
.surek_cevap <- function(metin, ...) c(list(type = "ai", content = metin), list(...))
.surek_kosul <- function(sutun, deger) list(column = sutun, operation = "equals", values = deger)

# Yanıtı üretim yolundaki sırayla kaydeder ve teslim edilen metni döndürür.
.surek_teslim <- function(s, e, soru, cevap, filtreler = list(), konu = NULL, istek = "r1", olgular = NULL) {
  s$userData$pk_provenance_request_id <- istek
  etkin <- structure(soru, konu = konu)
  pk_select_commit_selection(list(id = "q002", pk_pending_chat_key = "oda", pk_original_question = soru,
                                  pk_effective_question = etkin), s)
  durum <- .pk_select_state_read(s)
  durum$oda$pending_scope$request <- istek
  .pk_select_state_write(s, durum, "oda")
  e$pk_provenance_stash(s, "\n\n---\n**Analiz Kaynağı**\nBütçe\n", istek, facts = olgular, filters = filtreler)
  e$pk_provenance_decorate(cevap, s, istek)
}

.surek_baglam <- function(s, gecmis, soru, tur = 2L) {
  attr(gecmis, "pk_scope") <- .pk_select_state_read(s)$oda$scope
  pk_select_follow_up_context(c(gecmis, list(.surek_soru(soru))) |> structure(pk_scope = attr(gecmis, "pk_scope")),
                              NULL, "q002", modifyList(pk_select_config(), list(history_turns = tur)), user_prompt = soru)
}

test_that("konu zincirinde ara soruda gelen ölçü ve ilk konu birlikte kalır", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  g <- list()
  konu <- NULL
  sorular <- c("2024 projeleri", "Gerçekleşen bütçesi en yüksek olan?", "Peki Ankara için?", "Peki İzmir için?", "Sorumlusu kim?")
  for (i in seq_along(sorular)) {
    if (i > 1L) {
      b <- .surek_baglam(s, g, sorular[i])
      etkin <- pk_select_full_question(paste("Tam soru", i), b, sorular[i], list(), list(), list())
      konu <- attr(etkin, "konu")
    }
    g <- c(g, list(.surek_soru(sorular[i]), .surek_cevap(.surek_teslim(s, e, sorular[i], paste("Yanıt", i), konu = konu, istek = paste0("r", i)))))
  }
  expect_match(etkin, "2024 projeleri.*Gerçekleşen bütçesi.*Ankara.*İzmir")
  # Zincir sınırsız büyümez, ilk konu ve en yeni sorular kalır.
  uzun <- c("ilk konu", paste(strrep("x", 300), 1:9))
  kisa <- .pk_scope_topic(uzun)
  expect_identical(kisa[c(1L, length(kisa))], uzun[c(1L, 10L)])
  expect_lte(sum(nchar(kisa)), .PK_SELECT_TOPIC_CHARS)
  expect_identical(.pk_scope_topic(c("a", "b", "a", NA, "")), c("b", "a"))
})

test_that("yeniden oluşturulan takip yanıtı bir önceki yanıtın koşuluna bağlanır", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  g <- list(.surek_soru("2024 maliyeti"), .surek_cevap(.surek_teslim(s, e, "2024 maliyeti", "Toplam 10.", list(.surek_kosul("Yil", "2024")))))
  ikinci <- "En pahalısı hangisi?"
  for (i in 1:4) {
    b <- .surek_baglam(s, g, ikinci)
    expect_true(isTRUE(b$scope_known))
    expect_identical(b$question, "2024 maliyeti")
    expect_match(b$source_filter, '"2024"', fixed = TRUE)
    .surek_teslim(s, e, ikinci, paste("Atlas, deneme", i), list(.surek_kosul("Yil", "2024"), .surek_kosul("Il", "Ankara")), istek = paste0("y", i))
  }
  # Eski kayıtlar iç içe birikmez.
  kayit <- .pk_select_state_read(s)$oda$scope
  expect_lte(length(kayit$older), .PK_SELECT_OLD_SCOPES)
  expect_false(any(vapply(kayit$older, function(k) "older" %in% names(k), NA)))
})

test_that("ret ve hata iletisi son teslim edilen yanıtın kapsamını düşürmez", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  g <- list(.surek_soru("2024 maliyeti"), .surek_cevap(.surek_teslim(s, e, "2024 maliyeti", "Toplam 10.", list(.surek_kosul("Yil", "2024")))))
  ret <- c(g, list(.surek_soru("Ekiplerin dağılımı?"), .surek_cevap("Hangi analizi kastettiniz?", pk_yanitsiz = TRUE)))
  b <- .surek_baglam(s, ret, "Peki Ankara için?")
  expect_true(isTRUE(b$scope_known))
  expect_identical(b$question, "2024 maliyeti")
  expect_identical(b$unanswered, "Ekiplerin dağılımı?")
  expect_identical(vapply(b$turns, `[[`, "", "role"), c("user", "assistant", "user", "assistant"))
  etkin <- pk_select_full_question("Ankara'daki ekiplerin 2024 dağılımı", b, "Peki Ankara için?", list(), list(), list())
  expect_match(etkin, "2024 maliyeti Ekiplerin dağılımı?", fixed = TRUE)
  expect_match(etkin, '"values":["2024"]', fixed = TRUE)
  # Aynı soru yeniden gönderilirse konu iki kez yazılmaz.
  expect_length(.surek_baglam(s, ret, "ekiplerin dağılımı")$unanswered, 0L)
  # Yanıtı gelmeden durdurulan soru da konuyu taşır.
  expect_identical(.surek_baglam(s, c(g, list(.surek_soru("Ekiplerin dağılımı?"))), "Ankara?")$unanswered, "Ekiplerin dağılımı?")
  # İşaretsiz düz yanıt teslim edilmiş sayılır, eski kapsama dönülmez.
  duz <- c(g, list(.surek_soru("Merhaba"), .surek_cevap("Merhaba!")))
  expect_null(.surek_baglam(s, duz, "Peki Ankara için?")$scope_known)
  # Hiç yanıt yokken netleştirme sorusunun cevabı ilk soruyu taşır.
  b <- .surek_baglam(s, list(.surek_soru("Ekiplerin maliyeti"), .surek_cevap("Hangi yıl?", pk_yanitsiz = TRUE)), "2024")
  expect_match(pk_select_full_question("Ekiplerin 2024 maliyeti", b, "2024", list(), list(), list()), "Ekiplerin maliyeti", fixed = TRUE)
})

test_that("yanıtsız ileti işareti konuşmada ve işçi kopyasında korunur", {
  e <- .surek_ortam("helpers_pk_async_snapshot")
  degerler <- new.env(parent = emptyenv())
  degerler$messages <- list(c(list(id = "m1"), .surek_cevap("Yanıt")), c(list(id = "m2"), .surek_cevap("Ret")))
  ileti <- list(id = "m2", db_id = 7L)
  expect_identical(pk_select_mark_unanswered(degerler, ileti), ileti)
  expect_null(degerler$messages[[1]]$pk_yanitsiz)
  expect_true(degerler$messages[[2]]$pk_yanitsiz)
  duz <- e$.pk_async_plain_history(degerler$messages)
  expect_null(duz[[1]]$pk_yanitsiz)
  expect_true(duz[[2]]$pk_yanitsiz)
  # İleti bulunamazsa ya da liste yoksa istek akışı bozulmaz.
  expect_identical(pk_select_mark_unanswered(NULL, "m9"), "m9")
  expect_identical(pk_select_mark_unanswered(degerler, NULL), NULL)
})

test_that("tek iletilik geçmiş penceresinde önceki soru ve koşullar görünür", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  g <- list(.surek_soru("Ekip maliyetleri"), .surek_cevap(.surek_teslim(s, e, "Ekip maliyetleri", "Alfa 10.",
                                                                       list(.surek_kosul("Yil", "2024"), .surek_kosul("Il", "Ankara")))))
  b <- .surek_baglam(s, g, "Peki toplam?", 1L)
  expect_length(b$turns, 1L)
  ileti <- tail(.pk_select_context_messages(b), 1L)[[1]]$content
  for (satir in c("Onceki soru: Ekip maliyetleri", 'Kosul 1: {"column":"Yil"', 'Kosul 2: {"column":"Il"'))
    expect_match(ileti, satir, fixed = TRUE)
  expect_match(pk_select_full_question("Ekiplerin 2024 toplam maliyeti", b, "Peki toplam?", list(), list(), list()), "Ekip maliyetleri", fixed = TRUE)
  # Soru turlarda zaten varsa ikinci kez yazılmaz.
  ileti <- tail(.pk_select_context_messages(.surek_baglam(s, g, "Peki toplam?")), 1L)[[1]]$content
  expect_false(grepl("Onceki soru:", ileti, fixed = TRUE))
})

test_that("yalnız kategori dağılımında geçen ad takipte anılabilir", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  olgular <- list(k1 = list(aggregation = "category_count", group_keys = c("Sorumlu", "Deniz"), display = "4"),
                  t1 = list(aggregation = "sum", display = "10"))
  cevap <- .surek_teslim(s, e, "Sorumlu dağılımı", "Deniz 4 kayıtla önde.", olgular = olgular)
  b <- .surek_baglam(s, list(.surek_soru("Sorumlu dağılımı"), .surek_cevap(cevap)), "Onun projeleri?")
  expect_true("Deniz" %in% b$records)
  expect_match(pk_select_full_question("Deniz'in projeleri", b, "Onun projeleri?", list("Deniz")), "Deniz", fixed = TRUE)
})

test_that("önceki sorudan kalan söz yeni soruda geçmiyorsa sorguyu dışlamaz", {
  kutuphane <- list(q1 = list(id = "q1", meta = list(not_for = "planlanan bütçe")), q2 = list(id = "q2", meta = list(not_for = "2023 kayıtları")))
  b <- list(turns = list(list(role = "user", content = "Planlanan bütçe nedir?"), list(role = "assistant", content = "10")),
            question = "Planlanan bütçe nedir?", topic = "2023 kayıtları")
  metin <- .pk_select_agreement_text("Gerçekleşen maliyet?", b, "Projenin gerçekleşen maliyeti nedir?")
  expect_match(metin, "Planlanan", fixed = TRUE)
  expect_length(pk_retrieval_excluded_ids(kutuphane, metin), 0L)
  # Tam soruda süren söz dışlamayı korur.
  expect_identical(pk_retrieval_excluded_ids(kutuphane, .pk_select_agreement_text("Peki Ankara?", b, "Ankara için planlanan bütçe")), "q1")
  expect_identical(pk_retrieval_excluded_ids(kutuphane, "planlanan bütçe"), "q1")
})

test_that("seçenekle verilen yanıt özgün soruyu taşır ve yeniden oluşturulabilir", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  lib <- pk_select_test_library()
  indeks <- pk_select_library_index(lib)
  secenekler <- pk_select_chips(names(indeks)[1:2], indeks)
  g <- list(c(list(id = "u1"), .surek_soru("Maliyet nedir?")), c(list(id = "a1"), .surek_cevap("Hangisi?", pk_yanitsiz = TRUE)),
            c(list(id = "u2"), .surek_soru("2")))
  pk_select_remember_offer(s, secenekler, "oda", question = "Maliyet nedir?")
  durum <- .pk_select_state_read(s)
  durum$oda$offer_message <- "a1"
  .pk_select_state_write(s, durum, "oda")
  sor <- function() .pk_select_decide_for_request("2", lib, g, s, function(...) stop("modele gidilmemeli"), pk_select_config(), NULL, "oda")
  ilk <- sor()
  expect_identical(ilk$query_id, names(indeks)[2])
  expect_identical(ilk$original_question, "Maliyet nedir?")
  cevap <- .surek_teslim(s, e, ilk$original_question, "Toplam 10.")
  expect_null(.pk_select_state_read(s)$oda$offer)
  # Takipte "2" değil asıl soru görünür.
  b <- .surek_baglam(s, c(g, list(.surek_cevap(cevap))), "Peki toplam?")
  expect_identical(b$question, "Maliyet nedir?")
  expect_false("2" %in% vapply(b$turns, `[[`, "", "content"))
  etkin <- pk_select_full_question("Toplam maliyet nedir?", b, "Peki toplam?", list(), list(), list())
  expect_match(etkin, "Maliyet nedir?", fixed = TRUE)
  expect_false(grepl("2", etkin, fixed = TRUE))
  # Yeniden oluşturmada geçmiş yine teklif iletisiyle biter.
  ikinci <- sor()
  expect_identical(ikinci[c("query_id", "original_question")], ilk[c("query_id", "original_question")])
  # Söyleşi ilerlediyse eski teklif açılmaz.
  pk_select_forget_offer(s, "oda")
  expect_false(pk_select_reopen_offer(s, "oda", c(g[1:3], list(.surek_cevap(cevap)), list(.surek_soru("2"))), "2"))
  expect_false(pk_select_reopen_offer(s, "oda", NULL, "2"))
})

test_that("künyesi yazılamayan yanıt da koşullarını takibe taşır", {
  s <- list(userData = new.env(parent = emptyenv()))
  e <- .surek_ortam()
  kosullar <- list(r1 = list(.surek_kosul("Yil", "2024")), r2 = list())
  for (istek in names(kosullar)) {
    kosul <- kosullar[[istek]]
    s$userData$pk_provenance_request_id <- istek
    pk_select_commit_selection(list(id = "q002", pk_pending_chat_key = "oda", pk_original_question = "Maliyet"), s)
    durum <- .pk_select_state_read(s)
    durum$oda$pending_scope$request <- istek
    .pk_select_state_write(s, durum, "oda")
    expect_true(e$pk_provenance_stash(s, "", istek, filters = kosul))
    cevap <- e$pk_provenance_decorate("Toplam 10.", s, istek)
    expect_identical(cevap, "Toplam 10.")
    b <- .surek_baglam(s, list(.surek_soru("Maliyet"), .surek_cevap(cevap)), "Peki Ankara?")
    expect_true(b$scope_known)
    expect_length(.pk_scope_leaves(b$source_filter), length(kosul))
  }
  # Saklanacak hiçbir şey yoksa kayıt açılmaz.
  expect_false(e$pk_provenance_stash(s, "", "r3"))
})
