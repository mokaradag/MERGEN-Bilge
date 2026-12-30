# ==============================================================================
# Dosya Yolu: R/helpers_pk_async_lifecycle.R
# Açıklama: Faz 6 (§5.10) — TEK bir PK isteğinin ana-süreç yaşam-döngüsü:
#           gönderim anı anlık görüntüsü, kalan istek bütçesi, netleştirme
#           çipleri, kullanıcıya görünen sonuç metni ve işçi artifact'inin
#           sunulması/temizlenmesi.
#
# Oturum kapsamlı kayıt defteri (aktif istekler, sohbet nesli, jeton sahipliği)
# AYRI dosyadadır: `R/helpers_pk_async_session_registry.R`.
#
# Bu dosya `R/helpers_pk_async_apply.R` içinden BÖLÜNMÜŞTÜR: tek dosya bakım
# ratchet'inin 25-fonksiyon tavanını tüketiyordu. Ayrım aynı zamanda daha iyi
# bir sınır: "işçi sonucunu nasıl UYGULARIM" ile "isteğin ana-süreç yaşam
# döngüsünü nasıl YÖNETİRİM" farklı sorumluluklardır.
#
# Shiny `session` NESNESİNE dokunur (userData, registerDataObj) ama REAKTİF
# okuma yapmaz; reaktif okumalar çağıran tarafından `shiny::isolate()` ile
# sarmalanır.
# ==============================================================================

#' GÖNDERİM ANI anlık görüntüsü (ayarlar + etkin API anahtarı planı)
#'
#' Asenkron PK yolunda devam kapanışı dakikalar sonra çalışır. O sırada
#' kullanıcı karakter/kodlama/görsel/TTS ayarlarını veya kişisel API anahtarını
#' değiştirebilir; canlı reaktif nesneyi yeniden okumak, aynı isteğin İKİ
#' farklı ayar durumundan derlenmesine (ve analiz başarılıyken "API anahtarı
#' eksik" ile bitmesine) yol açardı.
mergen_pk_send_snapshot <- function(session, settings_data) {
  # ANLIK GÖRÜNTÜ ALINAMAZSA CANLI REAKTİF NESNEYE DÜŞÜLMEZ.
  #
  # `server_send_message.R` bu değeri `pk_dispatch_snapshot$settings %||%
  # settings_data` ile tüketiyor; `NULL` dönmek TAM OLARAK dondurulmak istenen
  # CANLI `reactiveValues` nesnesini geri getirirdi. Asenkron bir istekte
  # `run_llm_request_stage()` dakikalar sonra çalışıp o an geçerli olan
  # karakter/TTS/akış ayarlarını okurdu — yani anlık görüntünün var olma
  # sebebi ortadan kalkardı. Başarısızlıkta deterministik bir DÜZ kopya
  # üretilir; o da olmazsa boş liste döner (yine canlı nesne DEĞİL).
  ayarlar <- tryCatch(
    shiny::isolate(shiny::reactiveValuesToList(settings_data)),
    error = function(e) NULL
  )

  if (!is.list(ayarlar)) {
    ayarlar <- tryCatch({
      duz <- shiny::isolate(as.list(settings_data))
      if (is.list(duz)) duz else list()
    }, error = function(e) list())
  }
  # ANAHTAR PLANI ALINAMAZSA AÇIK BİR "EKSİK" İŞARETİ DÖNER.
  #
  # `NULL` dönmek, `server_send_message.R` içindeki `%||%` yedeğini devreye
  # sokuyordu: ertelenen devam kapanışı DAKİKALAR SONRA çalışıp anahtarı CANLI
  # olarak yeniden çözüyor ve tek bir istek İKİ farklı yapılandırma durumundan
  # derlenebiliyordu. İşaret, isteğin o noktada dürüstçe başarısız olmasını
  # sağlar (anahtar boş olduğu için mevcut abort yolu çalışır).
  anahtar <- tryCatch(
    mb_api_key_get_cached_for_send(
      session = session, require_auth = TRUE,
      allow_default = NULL, clear_on_mismatch = TRUE
    ),
    error = function(e) NULL
  )
  if (!is.list(anahtar)) {
    anahtar <- list(key = "", source = "snapshot_failed", owner = NULL)
  }
  list(settings = ayarlar, api_key_plan = anahtar)
}

# ------------------------------------------------------------------------------
# İSTEK BÜTÇESİ (SENKRON YEDEK İÇİN)
# ------------------------------------------------------------------------------
mergen_pk_request_started_at <- function(request) {
  baslangic <- suppressWarnings(as.numeric(request$started_at_epoch %||% NA_real_)[1])
  if (length(baslangic) != 1L || is.na(baslangic)) return(NULL)
  as.POSIXct(baslangic, origin = "1970-01-01")
}

mergen_pk_request_deadline_at <- function(request) {
  baslangic <- mergen_pk_request_started_at(request)
  if (is.null(baslangic)) return(NULL)
  butce <- suppressWarnings(as.numeric(request$deadline_sec %||% NA_real_)[1])
  if (length(butce) != 1L || is.na(butce) || !is.finite(butce) || butce <= 0) return(NULL)
  pk_deadline_at(baslangic, butce)
}

mergen_pk_residual_budget_sec <- function(request) {
  son_tarih <- mergen_pk_request_deadline_at(request)
  if (is.null(son_tarih)) return(Inf)
  pk_deadline_remaining_sec(son_tarih)
}

# ------------------------------------------------------------------------------
# NETLEŞTİRME ÇİPLERİ
# ------------------------------------------------------------------------------
# v2 seçicisi düşük güven/yakın beraberlik durumlarında TIKLANABİLİR seçenekler
# üretir. Yalnızca prozayı eklemek, kullanıcıdan seçmesini isteyip seçenekleri
# göstermemek olurdu.
#' Çip nesnelerini TARAYICININ beklediği DÜZ METİN dizisine çevir
#'
#' İşleyici her öğeyi metne çevirir; `list(id=, name=)` nesnesi ekrana "[object
#' Object]" basıyordu. Çipe tıklamak metni bir sonraki isteme yazar ve
#' `pk_select_resolve_user_choice()` onu ADIYLA çözer.
.mergen_pk_chip_labels <- function(chips) {
  if (!is.list(chips) || !length(chips)) return(character(0))
  etiketler <- vapply(chips, function(cip) {
    # ADAYLAR SIRAYLA DENENİR. `%||%` YALNIZCA `NULL` atlar; `name` alanı
    # `NA_character_` geldiğinde eski kod `label` adayını HİÇ denemiyor,
    # doğrudan `id`/`value` değerine düşüyordu (PR #719 inceleme, P3).
    # ÇÖZÜMLEYİCİ ÇİPLERİ `label`/`value` taşır; yalnızca `name`/`id` okununca
    # etiketler BOŞ kalıyor ve tıklanabilir seçenek HİÇ gösterilmiyordu.
    adaylar <- if (is.list(cip)) {
      list(cip[["name"]], cip[["label"]], cip[["id"]], cip[["value"]])
    } else {
      list(cip)
    }
    for (aday in adaylar) {
      deger <- suppressWarnings(stringi::stri_trim_both(as.character(aday)[1]))
      if (length(deger) == 1L && !is.na(deger) && nzchar(deger)) return(deger)
    }
    ""
  }, character(1))
  # ADLAR DÜŞÜRÜLÜR: `vapply` çip listesinin adlarını taşır, adlı bir vektör
  # `as.list()` sonrası JSON NESNESİ olur ve tarayıcı yine "[object Object]" basar.
  unname(etiketler[nzchar(etiketler)])
}

mergen_pk_emit_chips <- function(ctx, chips, message_id = NULL) {
  if (!is.list(chips) || length(chips) == 0L) return(invisible(FALSE))
  oturum <- tryCatch(ctx$session, error = function(e) NULL)
  # Düğmeler iletinin DOM kimliğine bağlanır. İstek kimliği bu amaçla kullanılamaz.
  kimlik <- tryCatch(as.character(message_id %||% "")[1], error = function(e) "")

  # Çipler NETLEŞTİRME seçenekleridir, takip sorusu değildir; tarayıcı `kind`
  # değerine göre metindeki numaralı listenin yerine geçirir.
  etiketler <- .mergen_pk_chip_labels(chips)
  if (!length(etiketler)) return(invisible(FALSE))

  sohbet <- attr(chips, "sohbet", exact = TRUE)
  if (length(sohbet)) {
    durum <- .pk_select_state_read(oturum)
    teklif <- durum[[sohbet]]$offer
    if (is.na(kimlik) || !nzchar(kimlik) || !length(teklif) ||
        !identical(unname(vapply(teklif, function(x) x$id, character(1))),
                   unname(vapply(chips, function(x) x$id, character(1))))) return(invisible(FALSE))
    durum[[sohbet]]$offer_message <- kimlik
    if (!isTRUE(.pk_select_state_write(oturum, durum, sohbet))) return(invisible(FALSE))
  }

  gonder <- tryCatch(ctx$emit_chips_fn, error = function(e) NULL)
  if (is.function(gonder)) {
    # Özel gönderim hata verirse aynı ileti için bağlantı yolunu dene.
    sonuc <- try(gonder(chips), silent = TRUE)
    if (!inherits(sonuc, "try-error")) return(invisible(TRUE))
  }
  if (is.null(oturum) || !is.function(tryCatch(oturum$sendCustomMessage, error = function(e) NULL))) {
    return(invisible(FALSE))
  }

  if (is.na(kimlik) || !nzchar(kimlik)) return(invisible(FALSE))
  # Kopan bağlantıda teslim başarısı bildirme.
  gonderim <- try(oturum$sendCustomMessage("updateFollowupSuggestions", list(
    id = kimlik,
    followups = as.list(etiketler),
    kind = "secenek", offer = if (length(sohbet)) kimlik,
    pending = FALSE
  )), silent = TRUE)
  invisible(!inherits(gonderim, "try-error"))
}

mergen_pk_worker_outcome_text <- function(status, error = NA_character_) {
  if (identical(status, "cancelled") || identical(status, "deadline")) {
    return(pk_async_halt_message(status))
  }
  # Tipli KAYNAK sonuçları "modül hatası" değildir; kullanıcıya ne yapması
  # gerektiğini söyleyen kendi mesajları vardır.
  if (identical(status, "timeout")) {
    return(get0("PK_SQL_TIMEOUT_MESSAGE", inherits = TRUE,
                ifnotfound = "Veritaban\u0131 bu soruyu ayr\u0131lan s\u00fcrede tamamlayamad\u0131."))
  }
  if (identical(status, "too_large")) {
    return(get0("PK_RESULT_TOO_LARGE_MESSAGE", inherits = TRUE,
                ifnotfound = "Sonu\u00e7 \u00e7ok b\u00fcy\u00fck; l\u00fctfen sorunuzu daralt\u0131n."))
  }
  if (identical(status, "export_failed")) {
    return(paste0(
      "Analiz tamamland\u0131 ama indirilebilir dosya haz\u0131rlanamad\u0131. L\u00fctfen ",
      "yeniden deneyin."
    ))
  }
  # ALTYAPI ARIZASI: analiz arka plan iscisinde baslatilamadi. Senkron TEKRAR
  # OYNATMA YAPILMAZ (bu, promise geri cagrisinda olay dongusunu bloklardi ve
  # kullanıcının Durdur olayı da işlenemezdi), bu yüzden mesaj kullanıcıya
  # gerçekte ne olduğunu ve ne yapması gerektiğini söyler.
  if (identical(status, "bootstrap_failed") || identical(status, "infrastructure")) {
    return(paste0(
      "\U000026A0\U0000FE0F **Analiz Altyapısı Hazır Değil:** Analiz arka plan ",
      "işçisinde başlatılamadı. Lütfen sorunuzu tekrar gönderin; sorun sürerse ",
      "sistem yöneticinize bildirin."
    ))
  }
  mesaj <- try(as.character(error)[1], silent = TRUE)
  if (inherits(mesaj, "try-error")) mesaj <- NA_character_
  if (is.null(mesaj) || !length(mesaj) || is.na(mesaj) || !nzchar(mesaj)) {
    mesaj <- "Analiz tamamlanamadı."
  }
  paste0("\U000026A0\U0000FE0F Analiz modülü hatası: ", mesaj)
}
