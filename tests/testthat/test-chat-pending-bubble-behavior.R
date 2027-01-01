# ==============================================================================
# Dosya Yolu: tests/testthat/test-chat-pending-bubble-behavior.R
# Açıklama: İyimser (bekleyen) istem balonu sözleşmesi. İstemci istemi sunucu
#           turunu beklemeden çizer; sunucu her istem için "kabul"/"ret"
#           kararını istemci kimliğiyle, işleyicinin HER çıkış yolunda tam bir
#           kez bildirir. Kabul ölçütü kullanıcı mesajının gerçekten
#           eklenmesidir (mesaj eklendikten sonraki hata "ret" değildir) ve
#           kabulde eklenen mesajın kimliği döner; hız sınırı/uzunluk/erken ret
#           yolları "ret" döner ve send_message çağrılmaz. İstemci davranışı
#           gerçek input_handlers.js ile Node üzerinde doğrulanır.
# ==============================================================================

# Gözlemci fabrikası observeEvent/req/isolate'i niteleyicisiz kullanır: dosya
# tek başına çalıştırıldığında da Shiny ekli olur (diğer dosyalara dayanılmaz).
if (requireNamespace("shiny", quietly = TRUE)) {
  suppressMessages(library(shiny))
}

.istem_ortami <- function(kayit, hiz_siniri_gecer = TRUE, mesaj_ekle = TRUE) {
  env <- new.env(parent = globalenv())
  env$`%||%` <- function(a, b) if (is.null(a)) b else a
  env$resolve_effective_user_id <- function(...) 7L
  env$check_rate_limit <- function(...) hiz_siniri_gecer
  env$check_global_rate_limit <- function(...) list(allowed = TRUE, message = "")
  env$showToast <- function(session, message, type = "info", ...) {
    kayit$toast <- c(kayit$toast, message)
  }
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_send_message_core.R"), local = env, encoding = "UTF-8")
  source(file.path(resolve_repo_root_for_tests(), "R", "server_observers_chat_input.R"),
         encoding = "UTF-8", local = env)
  env
}

.istem_sunucusu <- function(env, kayit, mesaj_ekle, gonder = NULL) {
  function(input, output, session) {
    values <- shiny::reactiveValues(messages = kayit$onceki %||% list(), is_sending = FALSE, typing = FALSE)
    yakalayan <- list(
      sendCustomMessage = function(type, message) {
        kayit$mesajlar[[length(kayit$mesajlar) + 1L]] <- list(type = type, message = message)
      },
      userData = session$userData, token = "test"
    )
    env$chatInputObserversInit(
      input = input, session = yakalayan, values = values, settings_data = kayit$ayar %||% list(),
      stop_generation = shiny::reactiveVal(FALSE), active_request_id = kayit$etkin %||% shiny::reactiveVal(NULL),
      reset_chat_state = function() kayit$sifirlama <- (kayit$sifirlama %||% 0L) + 1L,
      send_message = function(text, sesli_istem = FALSE) {
        if (isTRUE(sesli_istem)) kayit$sesli <- c(kayit$sesli, text)
        kayit$gonderilen <- c(kayit$gonderilen, text)
        if (is.function(gonder)) return(gonder(text, values))
        if (isTRUE(mesaj_ekle)) {
          # Her sahte mesajın kimliği benzersizdir (ilki msg_42): yeni ekleme
          # kimlik tabanlı tespitle ayırt edilir.
          kayit$sayac <- (kayit$sayac %||% 41L) + 1L
          values$messages <- append(shiny::isolate(values$messages),
                                    list(list(id = paste0("msg_", kayit$sayac), type = "user", content = text)))
        }
      },
      current_user_id = 7L, file_manager_data = NULL, session_files = kayit$ekler %||% shiny::reactiveVal(list()),
      file_to_add = shiny::reactiveVal(NULL),
      stt_data = list(start_session = function(ret = NULL) kayit$geri <- ret, oturum_jetonu = function() kayit$jeton,
                      final_text = kayit$ses %||% shiny::reactiveVal(""))
    )
  }
}

.istem_sonuclari <- function(kayit) {
  Filter(function(m) identical(m$type, "mergenIstemSonucu"), kayit$mesajlar)
}

testthat::test_that("kabul edilen istem istemci kimliğiyle 'kabul' olarak bildirilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "Merhaba çğış", nonce = 1, client_id = "istem_abc_1"))
  })
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_identical(kayit$gonderilen, "Merhaba çğış")
  testthat::expect_length(sonuc, 1L)
  testthat::expect_identical(sonuc[[1]]$message,
                             list(client_id = "istem_abc_1", durum = "kabul", mesaj_id = "msg_42"))
})

.gozlemci_hatalari <- function(expr) {
  hatalar <- character()
  withCallingHandlers(
    tryCatch(expr, error = function(e) hatalar <<- c(hatalar, conditionMessage(e))),
    warning = function(w) {
      hatalar <<- c(hatalar, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  hatalar
}

.yeni_kayit <- function() {
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  kayit
}

testthat::test_that("mesaj eklendikten sonra hata veren gönderim 'ret' değil 'kabul' bildirilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  # Önceden var olan mesaj, kimlik tabanlı tespitin eski mesajı saymadığını da doğrular.
  kayit$onceki <- list(list(id = "msg_1", type = "user", content = "eski"))
  gonder <- function(text, values) {
    values$messages <- append(shiny::isolate(values$messages),
                              list(list(id = "msg_7", type = "user", content = text)))
    stop("model hazırlığı başarısız (test)")
  }
  hata <- .gozlemci_hatalari(shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = FALSE, gonder = gonder), {
    session$setInputs(send_prompt_from_js = list(text = "eklendi sonra hata", nonce = 6, client_id = "istem_hata_1"))
  }))
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_length(sonuc, 1L)
  testthat::expect_identical(sonuc[[1]]$message$durum, "kabul")
  testthat::expect_identical(sonuc[[1]]$message$mesaj_id, "msg_7")
  # Hata yutulmaz; yukarı taşınır.
  testthat::expect_true(any(grepl("model hazırlığı başarısız", hata, fixed = TRUE)))
})

testthat::test_that("mesaj eklemeden hata veren gönderim tam bir kez 'ret' bildirir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  gonder <- function(text, values) stop("erken hata (test)")
  hata <- .gozlemci_hatalari(shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = FALSE, gonder = gonder), {
    session$setInputs(send_prompt_from_js = list(text = "erken hata", nonce = 7, client_id = "istem_hata_2"))
  }))
  testthat::expect_true(any(grepl("erken hata", hata, fixed = TRUE)))
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_length(sonuc, 1L)
  testthat::expect_identical(sonuc[[1]]$message, list(client_id = "istem_hata_2", durum = "ret"))
})

testthat::test_that("hız sınırı denetimi hata verse bile istem sonucu bildirilir (kilit kalmaz)", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  env$check_rate_limit <- function(...) stop("hız sınırı deposu okunamadı (test)")
  hata <- .gozlemci_hatalari(shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "kilit", nonce = 8, client_id = "istem_hata_3"))
  }))
  testthat::expect_true(any(grepl("hız sınırı deposu", hata, fixed = TRUE)))
  testthat::expect_length(kayit$gonderilen, 0L)
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_length(sonuc, 1L)
  testthat::expect_identical(sonuc[[1]]$message$durum, "ret")
})

testthat::test_that("mesaj eklemeden dönen gönderim 'ret' olarak bildirilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = FALSE), {
    session$setInputs(send_prompt_from_js = list(text = "erken ret", nonce = 2, client_id = "istem_abc_2"))
  })
  testthat::expect_identical(.istem_sonuclari(kayit)[[1]]$message$durum, "ret")
})

testthat::test_that("hız sınırı ve uzunluk retleri send_message çağırmadan 'ret' döner", {
  testthat::skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  env <- .istem_ortami(kayit, hiz_siniri_gecer = FALSE)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "hızlı", nonce = 3, client_id = "istem_hiz"))
  })
  testthat::expect_length(kayit$gonderilen, 0L)
  testthat::expect_length(.istem_sonuclari(kayit), 1L)
  testthat::expect_identical(.istem_sonuclari(kayit)[[1]]$message$durum, "ret")

  kayit2 <- new.env(); kayit2$mesajlar <- list(); kayit2$gonderilen <- character(); kayit2$toast <- character()
  env2 <- .istem_ortami(kayit2)
  shiny::testServer(.istem_sunucusu(env2, kayit2, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = strrep("a", 20001), nonce = 4, client_id = "istem_uzun"))
  })
  testthat::expect_length(kayit2$gonderilen, 0L)
  testthat::expect_length(.istem_sonuclari(kayit2), 1L)
  testthat::expect_identical(.istem_sonuclari(kayit2)[[1]]$message$durum, "ret")
})

testthat::test_that("kaydı başarısız (kimliği boş/NA) ardışık mesajlar 'ret' sanılmaz; mesaj_id NA gönderilmez", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  # Önceki kaydı başarısız mesaj: save_message_safely NULL döndüğünde chat_add_message
  # kimliği character(0) olarak saklar.
  kayit$onceki <- list(list(id = character(0), type = "user", content = "eski"))
  kimlikler <- list(character(0), NA_character_, NULL)
  gonder <- function(text, values) {
    kayit$sayac <- (kayit$sayac %||% 0L) + 1L
    mesaj <- list(type = "user", content = text)
    mesaj["id"] <- list(kimlikler[[kayit$sayac]])
    values$messages <- append(shiny::isolate(values$messages), list(mesaj))
  }
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = FALSE, gonder = gonder), {
    session$setInputs(send_prompt_from_js = list(text = "birinci", nonce = 20, client_id = "istem_kayitsiz_1"))
    session$setInputs(send_prompt_from_js = list(text = "ikinci", nonce = 21, client_id = "istem_kayitsiz_2"))
    session$setInputs(send_prompt_from_js = list(text = "üçüncü", nonce = 22, client_id = "istem_kayitsiz_3"))
  })
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_length(sonuc, 3L)
  for (i in seq_along(sonuc)) {
    testthat::expect_identical(sonuc[[i]]$message,
                               list(client_id = paste0("istem_kayitsiz_", i), durum = "kabul"),
                               info = "eklenen mesaj kabul edilmeli; boş kimlik mesaj_id olarak gönderilmemeli")
  }
  # Kabul edilen istem geri yüklenmediği için yeniden gönderimle çoğalmaz.
  testthat::expect_identical(kayit$gonderilen, c("birinci", "ikinci", "üçüncü"))
})

testthat::test_that("aynı istemci kimliğiyle yeniden teslim edilen istem ikinci kez işlenmez, ilk sonuç yinelenir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "tekrar teslim", nonce = 10, client_id = "istem_tekrar"))
    session$setInputs(send_prompt_from_js = list(text = "tekrar teslim", nonce = 11, client_id = "istem_tekrar"))
    # Farklı kimlikli yeni istem normal işlenir.
    session$setInputs(send_prompt_from_js = list(text = "yeni istem", nonce = 12, client_id = "istem_yeni"))
  })
  testthat::expect_identical(kayit$gonderilen, c("tekrar teslim", "yeni istem"))
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_length(sonuc, 3L)
  testthat::expect_identical(sonuc[[2]]$message, sonuc[[1]]$message)
  testthat::expect_identical(sonuc[[1]]$message$durum, "kabul")
  # Yeni kimlikli istem de kabul edilir ve kendi (farklı) mesaj kimliğini alır.
  testthat::expect_identical(sonuc[[3]]$message$client_id, "istem_yeni")
  testthat::expect_identical(sonuc[[3]]$message$durum, "kabul")
  testthat::expect_identical(sonuc[[1]]$message$mesaj_id, "msg_42")
  testthat::expect_identical(sonuc[[3]]$message$mesaj_id, "msg_43")
})

testthat::test_that("boşlukla şişirilmiş istem uzunluk sınırını aşamaz; sınır içindeki metin aynen gönderilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = paste0("a", strrep(" ", 20005)), nonce = 20, client_id = "istem_bosluk"))
    session$setInputs(send_prompt_from_js = list(text = "  sınır içinde çğış  ", nonce = 21, client_id = "istem_normal"))
  })
  testthat::expect_identical(kayit$gonderilen, "  sınır içinde çğış  ")
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_identical(sonuc[[1]]$message$durum, "ret")
  testthat::expect_identical(sonuc[[2]]$message$durum, "kabul")
  testthat::expect_identical(sonuc[[2]]$message$mesaj_id, "msg_42")
})

testthat::test_that("geçersiz istemci kimliği geri yansıtılmaz ama gönderim çalışır", {
  testthat::skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "kimliksiz", nonce = 5, client_id = "<script>x</script>"))
  })
  testthat::expect_identical(kayit$gonderilen, "kimliksiz")
  testthat::expect_length(.istem_sonuclari(kayit), 0L)
})

testthat::test_that("oturum sahibi değişince istemciye bekleyen istemleri sıfırlama bildirimi gider ve kimlik önbelleği temizlenir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_user_session_identity.R"),
         encoding = "UTF-8", local = env)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$userData$kimlik_sahibi <- 7L
    session$setInputs(send_prompt_from_js = list(text = "A istemi", nonce = 30, client_id = "istem_sahip"))
    env$mergen_session_owner_transition(session$userData, 7L, 8L)
    # Önceki sahip altında yazılıp sıfırlamadan önce yola çıkmış istem (nesil
    # yok/eski) yeni sahip adına işlenmez.
    session$setInputs(send_prompt_from_js = list(text = "A gecikmiş", nonce = 32, client_id = "istem_eski_nesil",
                                                 sahip_nesli = 0L))
    # Aynı istemci kimliği yeni sahipte önceki sahibin sonucunu yinelemez; yeniden işlenir.
    session$setInputs(send_prompt_from_js = list(text = "B istemi", nonce = 31, client_id = "istem_sahip",
                                                 sahip_nesli = 1L))
    session$setInputs(send_prompt_from_js = list(text = "nesilsiz eski istem", nonce = 33))
    session$setInputs(send_prompt_from_js = list(text = "ileri nesil", nonce = 34, sahip_nesli = 2L))
    session$setInputs(send_prompt_from_js = list(text = "modülsüz istem", nonce = 35, sahip_nesli = 1L))
  })
  sifirla <- Filter(function(m) identical(m$type, "mergenBekleyenIstemSifirla"), kayit$mesajlar)
  testthat::expect_length(sifirla, 1L)
  testthat::expect_identical(sifirla[[1]]$message$neden, "sahip_degisti")
  testthat::expect_identical(sifirla[[1]]$message$nesil, 1L)
  testthat::expect_identical(kayit$gonderilen, c("A istemi", "B istemi", "modülsüz istem"))
  eski <- Filter(function(m) identical(m$message$client_id, "istem_eski_nesil"), .istem_sonuclari(kayit))
  testthat::expect_length(eski, 1L)
  testthat::expect_identical(eski[[1]]$message$durum, "ret")
})

testthat::test_that("istem alanları tam adla okunur: client_id_hint önbellekteki sonucu yinelemez", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "ilk", nonce = 40, client_id = "istem_a"))
    # Kısmi ad eşleşmesi kimlik sayılmaz: istem kendi metniyle işlenir.
    session$setInputs(send_prompt_from_js = list(text = "ikinci", nonce = 41, client_id_hint = "istem_a"))
    # Çok elemanlı kimlik geçersizdir: önbellek anahtarı olamaz.
    session$setInputs(send_prompt_from_js = list(text = "üçüncü", nonce = 42, client_id = c("istem_a", "x")))
  })
  testthat::expect_identical(kayit$gonderilen, c("ilk", "ikinci", "üçüncü"))
  testthat::expect_length(.istem_sonuclari(kayit), 1L)
})

testthat::test_that("mesaj kaydı DB'ye yazılamasa da kullanıcı balonu yerel kimlikle çizilir; kimlik boş kalmaz", {
  testthat::skip_if_not_installed("shiny")
  testthat::skip_if_not_installed("shinyjs")
  env <- new.env(parent = globalenv())
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_chat_runtime.R"), encoding = "UTF-8", local = env)
  cizim <- new.env()
  env$format_timestamp <- function(...) "10:00"
  env$process_message_content <- function(content, type) list(html = content, has_code = FALSE)
  env$save_message_safely <- function(...) NULL   # DB yazımı başarısız (hata fırlatmaz)
  env$normalize_character_id <- function(x) x
  env$get_character_record <- function(x) NULL
  env$render_message_bubble_ui <- function(msg, settings, is_last_user_message, ...) {
    cizim$id <- msg$id
    cizim$son <- is_last_user_message
    shiny::div(id = paste0("message_wrapper_", msg$id))
  }
  env$insertUI <- function(...) { cizim$eklendi <- TRUE; invisible(NULL) }
  env$removeUI <- function(...) invisible(NULL)
  env$showToast <- function(...) invisible(NULL)
  testthat::local_mocked_bindings(runjs = function(...) invisible(NULL), .package = "shinyjs")
  values <- new.env()
  values$messages <- list(); values$current_chat_id <- "5"; values$show_welcome <- FALSE; values$saved_chats <- list()
  ayarlar <- new.env(); ayarlar$selected_character <- NULL
  oturum <- list(userData = new.env())

  mesaj <- env$chat_add_message(oturum, values, ayarlar, output = NULL, content = "Merhaba çğış",
                                type = "user", current_user_id = 7L)
  testthat::expect_true(is.character(mesaj$id) && length(mesaj$id) == 1L && grepl("^msg_", mesaj$id))
  testthat::expect_null(mesaj$db_id)
  testthat::expect_identical(cizim$id, mesaj$id)
  testthat::expect_true(isTRUE(cizim$son))
  testthat::expect_true(isTRUE(cizim$eklendi), info = "asıl balon DOM'a eklenmeli (kabul eşlenebilir)")
  testthat::expect_identical(values$messages[[1]]$id, mesaj$id)

  # Başarılı kayıtta DB kimliği kullanılır.
  env$save_message_safely <- function(...) 123L
  mesaj2 <- env$chat_add_message(oturum, values, ayarlar, output = NULL, content = "ikinci",
                                 type = "user", current_user_id = 7L)
  testthat::expect_identical(mesaj2$id, "123")
  testthat::expect_identical(mesaj2$db_id, 123L)

  # Uzun yanıt kısaltılarak kaydedilir, uygulanan filtreyi gösteren kaynak bölümü kaybolmaz.
  kaynak <- "\n\n---\n**Analiz Kaynağı**\nBütçe\nFiltre: Yıl \"2024\""
  env$save_message_safely <- function(chat_id, msg, ...) { cizim$kayit <- msg$content; 124L }
  for (ek in c(kaynak, "")) {
    env$chat_add_message(oturum, values, ayarlar, output = NULL, content = paste0(strrep("ğ", 25000), ek), type = "ai", current_user_id = 7L)
    testthat::expect_lte(nchar(cizim$kayit), 19900L)
    testthat::expect_match(cizim$kayit, "[Not: Mesaj çok uzun", fixed = TRUE)
    testthat::expect_identical(endsWith(cizim$kayit, kaynak), nzchar(ek))
  }

  onceki_mesajlar <- values$messages
  onceki_kayitlar <- values$saved_chats[["5"]]$messages
  cizim$eklendi <- FALSE
  env$save_message_safely <- function(...) stop(errorCondition("Son istem değişti.", class = "mergen_stale_prompt"))
  eski <- env$chat_add_message(oturum, values, ayarlar, output = NULL, content = "eski yanıt",
                               type = "ai", current_user_id = 7L, prompt_guard = list(user_id = 7L, message_id = 1L))
  testthat::expect_null(eski)
  testthat::expect_false(cizim$eklendi)
  testthat::expect_identical(values$messages, onceki_mesajlar)
  testthat::expect_identical(values$saved_chats[["5"]]$messages, onceki_kayitlar)
  testthat::expect_true(values$saved_chats[["5"]]$transkript_yenile)
})

testthat::test_that("bekleyen istem balonu istemci davranışı gerçek JavaScript ile korunur", {
  node <- Sys.which("node")
  testthat::skip_if(!nzchar(node), "Node kullanılamıyor")
  script <- file.path(resolve_repo_root_for_tests(), "tests", "scripts", "chat_pending_bubble_regressions.js")
  # Devralınan NODE_OPTIONS (ör. --inspect) test sürecini askıda bırakmasın;
  # sonlu süre aşılırsa çıkış durumu sıfırdan farklıdır ve test başarısız olur.
  out <- withr::with_envvar(c(NODE_OPTIONS = NA), suppressWarnings(
    system2(node, shQuote(script), stdout = TRUE, stderr = TRUE, timeout = 120)))
  durum <- attr(out, "status") %||% 0L
  testthat::expect_identical(as.integer(durum), 0L, info = paste(out, collapse = "\n"))
  testthat::expect_true(any(grepl("chat_pending_bubble_regressions: OK", out, fixed = TRUE)))
})

testthat::test_that("uzun söyleşide kabul tespiti doğru kalır: yalnız yeni kimlikli kullanıcı mesajı kabul sayılır", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  # 4000 mesajlık geçmiş: kimlikli kullanıcı/yanıt mesajları ve kimliksiz eski kayıtlar.
  kayit$onceki <- lapply(seq_len(4000L), function(i) {
    list(id = if (i %% 10L == 0L) NA_character_ else paste0("eski_", i),
         type = if (i %% 2L == 1L) "user" else "ai", content = "geçmiş")
  })
  env <- .istem_ortami(kayit)
  # Gönderim, geçmişteki bir kullanıcı mesajını (aynı kimlik) yeniden ekler: yeni değil.
  tekrar <- function(text, values) {
    values$messages <- append(shiny::isolate(values$messages), list(kayit$onceki[[1]]))
  }
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE, gonder = tekrar), {
    session$setInputs(send_prompt_from_js = list(text = "eski kimlik", nonce = 1, client_id = "istem_uzun_1"))
  })
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "yeni çğış", nonce = 2, client_id = "istem_uzun_2"))
  })
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_identical(sonuc[[1]]$message$durum, "ret")
  testthat::expect_identical(sonuc[[2]]$message,
                             list(client_id = "istem_uzun_2", durum = "kabul", mesaj_id = "msg_42"))
})

testthat::test_that("nesne olmayan istem yükü alan erişiminden önce reddedilir; boş metinli dosya istemi kabul edilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  # Hız sınırı geçer: koruma kaldırılırsa adsız liste send_message'a ulaşır ve test düşer.
  env <- .istem_ortami(kayit, hiz_siniri_gecer = TRUE)
  hatalar <- .gozlemci_hatalari(shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    # Skaler ve adsız liste yükleri oturumu kapatacak hata üretmez, işlenmez.
    session$setInputs(send_prompt_from_js = "biçimsiz")
    session$setInputs(send_prompt_from_js = list("adsız"))
  }))
  testthat::expect_length(hatalar, 0L)
  testthat::expect_length(.istem_sonuclari(kayit), 0L)
  testthat::expect_length(kayit$gonderilen, 0L)
  # Boş metinli nesne (yalnız dosya istemi) olağan yoldan geçer.
  kayit2 <- .yeni_kayit()
  env2 <- .istem_ortami(kayit2)
  shiny::testServer(.istem_sunucusu(env2, kayit2, mesaj_ekle = TRUE), {
    session$setInputs(send_prompt_from_js = list(text = "", nonce = 30, client_id = "istem_dosya_1"))
  })
  testthat::expect_identical(kayit2$gonderilen, "")
  testthat::expect_identical(.istem_sonuclari(kayit2)[[1]]$message$durum, "kabul")
})

testthat::test_that("eski nesil istemin reddi güncel neslin önbelleğine yazılmaz; güncel kabul eski isteme yinelenmez", {
  testthat::skip_if_not_installed("shiny")
  kayit <- .yeni_kayit()
  env <- .istem_ortami(kayit)
  source(file.path(resolve_repo_root_for_tests(), "R", "helpers_user_session_identity.R"),
         encoding = "UTF-8", local = env)
  shiny::testServer(.istem_sunucusu(env, kayit, mesaj_ekle = TRUE), {
    session$userData$kimlik_sahibi <- 7L
    env$mergen_session_owner_transition(session$userData, 7L, 8L)      # nesil 1
    # Sıfırlamadan sonra gelen eski nesil teslimi (kimlik X) reddedilir...
    session$setInputs(send_prompt_from_js = list(text = "eski", nonce = 40, client_id = "istem_x", sahip_nesli = 0L))
    # ...ama aynı kimliği kullanan güncel nesil istemi o redle yanıtlanmaz.
    session$setInputs(send_prompt_from_js = list(text = "güncel", nonce = 41, client_id = "istem_x", sahip_nesli = 1L))
    # Ters sıra: güncel kabulden sonra aynı kimlikli eski teslim kabul almaz.
    session$setInputs(send_prompt_from_js = list(text = "eski tekrar", nonce = 42, client_id = "istem_x", sahip_nesli = 0L))
    # Güncel nesilde yinelenen teslim hâlâ önbellekten yanıtlanır (ikinci gönderim yok).
    session$setInputs(send_prompt_from_js = list(text = "güncel", nonce = 43, client_id = "istem_x", sahip_nesli = 1L))
  })
  testthat::expect_identical(kayit$gonderilen, "güncel")
  durumlar <- vapply(Filter(function(m) identical(m$message$client_id, "istem_x"), .istem_sonuclari(kayit)),
                     function(m) m$message$durum, character(1))
  testthat::expect_identical(durumlar, c("ret", "kabul", "ret", "kabul"))
})

testthat::test_that("kabul, kullanıcı mesajı eklenince eşzamanlı analiz bitmeden tam bir kez iletilir", {
  testthat::skip_if_not_installed("shiny")
  kayit <- new.env(); kayit$mesajlar <- list(); kayit$gonderilen <- character(); kayit$toast <- character()
  env <- .istem_ortami(kayit)
  # send_message: mesajı ekler, kancayı çağırır, ardından "uzun analiz" sürer
  # (bu noktada istemciye giden sonuçlar kaydedilir) ve sonunda hata verse de
  # kabul geri alınmaz.
  gonder <- function(text, values) {
    msg <- list(id = "msg_77", type = "user", content = text)
    values$messages <- append(shiny::isolate(values$messages), list(msg))
    kanca <- kayit$oturum_verisi$mergen_istem_kabul_bildir
    testthat::expect_true(is.function(kanca))
    kanca(msg)
    kanca(msg)  # yinelenen çağrı ikinci bildirim üretmez
    kayit$analiz_sirasinda <- length(.istem_sonuclari(kayit))
    stop("analiz sonradan başarısız (test)")
  }
  shiny::testServer(function(input, output, session) {
    kayit$oturum_verisi <- session$userData
    .istem_sunucusu(env, kayit, mesaj_ekle = TRUE, gonder = gonder)(input, output, session)
  }, {
    session$setInputs(send_prompt_from_js = list(text = "uzun analiz", nonce = 1, client_id = "istem_uzun_1"))
    testthat::expect_identical(kayit$sifirlama, 1L)
    testthat::expect_identical(kayit$toast, "Mesajınız alındı ancak yanıt başlatılamadı.")
    # Kanca istem işlendikten sonra oturumda kalmaz (başka gönderime sızmaz).
    testthat::expect_null(session$userData$mergen_istem_kabul_bildir)
    # Aynı kimlikle yeniden teslim, önbellekteki kabulü yineler; yeniden işlemez.
    session$setInputs(send_prompt_from_js = list(text = "uzun analiz", nonce = 2, client_id = "istem_uzun_1"))
  })
  sonuc <- .istem_sonuclari(kayit)
  testthat::expect_identical(kayit$analiz_sirasinda, 1L)
  testthat::expect_identical(kayit$gonderilen, "uzun analiz")
  testthat::expect_length(sonuc, 2L)
  beklenen <- list(client_id = "istem_uzun_1", durum = "kabul", mesaj_id = "msg_77")
  testthat::expect_identical(sonuc[[1]]$message, beklenen)
  testthat::expect_identical(sonuc[[2]]$message, beklenen)
})

testthat::test_that("yalnız bekleyen yanıt nedeniyle reddedilen sesli istem taslağa döner", {
  kayit <- new.env()
  kayit$ses <- shiny::reactiveVal("")
  env <- .istem_ortami(kayit)
  gonder <- function(text, values) if (length(kayit$sesli) == 1L) "bekleyen_yanit"
  shiny::testServer(.istem_sunucusu(env, kayit, TRUE, gonder), {
    kayit$ses("İlk ses")
    session$flushReact()
    expect_identical(kayit$ses(), "")
    kayit$ses("İlk ses")
    session$flushReact()
    kayit$ses("İkinci ses")
    session$flushReact()
  })
  expect_identical(kayit$gonderilen, c("İlk ses", "İlk ses", "İkinci ses"))
  expect_identical(kayit$sesli, kayit$gonderilen)
  expect_length(.istem_sonuclari(kayit), 1L)
  expect_identical(.istem_sonuclari(kayit)[[1]]$message, list(durum = "ret", sesli_metin = "İlk ses", ses_id = 1L, sahip_nesli = 0L))
})

test_that("balonsuz yazılı gönderimde yalnız bekleyen kayıt reddi taslağı geri verir", {
  kayit <- new.env()
  env <- .istem_ortami(kayit)
  gonder <- function(text, values) if (text == "Yazı") "bekleyen_yanit"
  shiny::testServer(.istem_sunucusu(env, kayit, FALSE, gonder), {
    session$setInputs(send_prompt_from_js = list(text = "Yazı", sahip_nesli = 0L))
    session$setInputs(send_prompt_from_js = list(text = "Başka"))
  })
  expect_length(.istem_sonuclari(kayit), 1L)
  expect_identical(.istem_sonuclari(kayit)[[1]]$message,
                   list(durum = "ret", text = "Yazı", sahip_nesli = 0L))
})

test_that("aynı ses kaydının reddi ve kabulü aynı kimliği taşır, yeni kayıt ayrılır", {
  kayit <- new.env()
  kayit$ses <- shiny::reactiveVal("")
  kayit$jeton <- 1L
  env <- .istem_ortami(kayit)
  gonder <- function(text, values) {
    if (length(kayit$sesli) != 3L) return("bekleyen_yanit")
    kabul <- kayit$ud$mergen_istem_kabul_bildir
    kabul(list(id = "a"))
    kabul(list(id = "a"))
  }
  shiny::testServer(function(input, output, session) {
    kayit$ud <- session$userData
    .istem_sunucusu(env, kayit, TRUE, gonder)(input, output, session)
  }, {
    for (i in 1:3) {
      kayit$ses("Aynı ses")
      session$flushReact()
      expect_null(kayit$ud$mergen_istem_kabul_bildir)
    }
    kayit$jeton <- 2L
    kayit$ses("")
    session$flushReact()
    kayit$ses("Aynı ses")
    session$flushReact()
  })
  sonuc <- .istem_sonuclari(kayit)
  expect_identical(vapply(sonuc, function(s) s$message$ses_id, integer(1)), c(1L, 1L, 1L, 2L))
  expect_identical(vapply(sonuc, function(s) s$message$durum, character(1)), c("ret", "ret", "kabul", "ret"))
})

test_that("kayıt sürerken gelen devam istemi yalnız aynı söyleşide ve tek kez işlenir", {
  for (durum in c("tamam", "gezinme", "hata", "ek değişikliği", "sahip değişikliği", "araç", "model", "yol", "süre", "akış")) {
    kayit <- new.env()
    kayit$mesajlar <- list()
    kayit$etkin <- shiny::reactiveVal("ilk")
    kayit$ekler <- shiny::reactiveVal(list(list(name = "rapor.txt")))
    kayit$ayar <- shiny::reactiveValues(model_selection = "ilk")
    env <- .istem_ortami(kayit)
    shiny::testServer(.istem_sunucusu(env, kayit, TRUE), {
      if (durum == "akış") kayit$ayar$enable_process_tools <- TRUE
      session$userData$current_session_files <- list("rapor.txt" = list(path = "ilk"))
      is <- new.env()
      is$id <- "ilk"
      is$gecerli <- function() isTRUE(is$ayni)
      is$ayni <- TRUE
      is$makbuz <- promises::promise(function(resolve, reject) is$bitir <- resolve)
      session$userData$son_akis_kaydi <- is
      if (durum == "süre") {
        zamanla <- later::later
        testthat::local_mocked_bindings(later = function(func, delay = 0, ...) {
          if (identical(delay, 10)) {
            kayit$son_tarih <- func
            return(function() NULL)
          }
          zamanla(func, delay, ...)
        }, .package = "later")
      }
      metin <- if (durum == "süre") "" else "Devam"
      session$setInputs(send_prompt_from_js = list(text = metin, client_id = "ikinci", nonce = 1))
      if (durum == "gezinme") is$ayni <- FALSE
      session$setInputs(send_prompt_from_js = list(text = "Devam", client_id = "ikinci", nonce = 2))
      if (durum == "araç") kayit$ayar$enable_process_tools <- TRUE
      if (durum == "akış") session$setInputs(chat_process_flow = "başka")
      if (durum == "model") kayit$ayar$model_selection <- "başka"
      if (durum == "yol") session$userData$current_session_files[["rapor.txt"]]$path <- "yeni"
      expect_null(kayit$gonderilen)
      expect_length(.istem_sonuclari(kayit), 0L)
      if (durum == "süre") {
        kayit$son_tarih()
        expect_match(tail(kayit$toast, 1L), "dosya seçimini")
      }
      if (durum == "ek değişikliği") kayit$ekler(list("başka.txt"))
      if (durum == "sahip değişikliği") session$userData$kimlik_nesli <- 1L
      kayit$etkin(NULL)
      session$userData$son_akis_kaydi <- NULL
      is$bitir(durum != "hata")
      for (i in 1:10) later::run_now(0)
      expect_identical(kayit$gonderilen, if (durum == "tamam") "Devam" else NULL)
      if (durum != "sahip değişikliği") {
        expect_length(.istem_sonuclari(kayit), 1L)
        expect_identical(.istem_sonuclari(kayit)[[1]]$message$durum, if (durum == "tamam") "kabul" else "ret")
      }
    })
  }
})

test_that("sesli taslak yalnız aynı metin yazıyla kabul edilince geri alma listesinden çıkar", {
  for (balon in c(TRUE, FALSE)) {
    kayit <- new.env()
    kayit$ses <- shiny::reactiveVal("")
    kayit$jeton <- 7L
    env <- .istem_ortami(kayit)
    gonder <- function(text, values) {
      if (length(kayit$gonderilen) <= 2L) return("kayit_reddi")
      kanca <- kayit$ud$mergen_istem_kabul_bildir
      if (is.function(kanca)) kanca(list(id = "mesaj"))
    }
    shiny::testServer(function(input, output, session) {
      kayit$ud <- session$userData
      .istem_sunucusu(env, kayit, TRUE, gonder)(input, output, session)
    }, {
      kayit$ses("Sesli taslak")
      session$flushReact()
      for (i in 1:3) {
        metin <- if (i == 2L) "Başka istem" else "Sesli taslak"
        session$setInputs(send_prompt_from_js = list(text = metin, nonce = i, client_id = if (balon) paste0("g", i)))
        session$setInputs(voice_btn = i)
        if (i < 3L) expect_identical(kayit$geri, list(jeton = 7L, metin = "Sesli taslak"))
        else expect_null(kayit$geri)
        expect_null(session$userData$mergen_istem_kabul_bildir)
      }
      expect_length(kayit$gonderilen, 4L)
    })
  }
})
