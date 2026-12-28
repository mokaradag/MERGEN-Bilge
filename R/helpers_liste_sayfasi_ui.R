# ==============================================================================
# Dosya Yolu: R/helpers_liste_sayfasi_ui.R
# Açıklama: Söyleşi Geçmişi, Kayıtlı Söyleşiler, Görsel Galerisi ve Dosya
#           Yönetimi sayfalarının ortak iskelet, sayfalama ve satır yardımcıları.
# ==============================================================================

# Sayfa iskeleti: araç satırı + tek sütun içerik. Üst çubuk dar ekranda sayfa
# adını gizlediği için başlık orada görünür, geniş ekranda okuyucuya kalır.
mb_liste_sayfasi <- function(baslik, araclar, ...) {
  htmltools::tags$div(
    class = "mb-liste-sayfa",
    htmltools::tags$div(
      class = "mb-liste-govde",
      htmltools::tags$h2(class = "mb-liste-baslik", baslik),
      araclar,
      ...
    )
  )
}

# Büyüteç simgeli arama alanı; giriş kimliği ve Shiny bağı değişmez.
mb_liste_arama <- function(alan) {
  htmltools::tags$div(
    class = "mb-liste-arama",
    shiny::icon("magnifying-glass", class = "mb-liste-arama-ikon"),
    alan
  )
}

# Yalnız simgeli sessiz düğme (yenile, sil); adı erişilebilir etikettedir.
mb_ikon_dugmesi <- function(id, simge, etiket, sinif = NULL) {
  shiny::actionButton(
    id,
    label = NULL,
    icon = shiny::icon(simge),
    class = paste(c("mb-ikon-btn", sinif), collapse = " "),
    title = etiket,
    `aria-label` = etiket
  )
}

# Sayfalama yalnız birden çok sayfa varken görünür (mb_sayfalama_guncelle).
mb_sayfalama_ui <- function(ns) {
  shinyjs::hidden(htmltools::tags$nav(
    id = ns("sayfalama"),
    class = "mb-sayfalama",
    `aria-label` = "Sayfalama",
    mb_ikon_dugmesi(ns("first_page"), "angles-left", "İlk sayfa"),
    mb_ikon_dugmesi(ns("prev_page"), "angle-left", "Önceki sayfa"),
    shiny::textOutput(ns("page_info"), inline = TRUE),
    mb_ikon_dugmesi(ns("next_page"), "angle-right", "Sonraki sayfa"),
    mb_ikon_dugmesi(ns("last_page"), "angles-right", "Son sayfa")
  ))
}

mb_sayfalama_guncelle <- function(sayfa, toplam) {
  if (!isTRUE(toplam > 1L)) {
    ns <- shiny::getDefaultReactiveDomain()$ns
    shinyjs::runjs(sprintf(
      "var nav = document.getElementById('%s');
       if (nav?.contains(document.activeElement)) nav.closest('.mb-liste-sayfa')?.querySelector('.mb-liste-arama input')?.focus();",
      ns("sayfalama")
    ))
  }
  shinyjs::toggle("sayfalama", condition = isTRUE(toplam > 1L))
  geri <- isTRUE(sayfa > 1L)
  ileri <- isTRUE(sayfa < toplam)
  # Hedef etkinleşmeden odak taşınamaz. Kaynak en son kapatılır.
  hedefler <- c(first_page = geri, prev_page = geri, next_page = ileri, last_page = ileri)
  for (ad in names(hedefler)[hedefler]) shinyjs::enable(ad)
  if (xor(geri, ileri)) {
    ns <- shiny::getDefaultReactiveDomain()$ns
    hedef <- ns(if (geri) "prev_page" else "next_page")
    shinyjs::runjs(sprintf(
      "var nav = document.getElementById('%s');
       if (nav && nav.contains(document.activeElement) && !document.activeElement.disabled &&
           document.activeElement.matches('%s')) document.getElementById('%s').focus();",
      ns("sayfalama"), if (geri) '[id$="next_page"],[id$="last_page"]' else '[id$="prev_page"],[id$="first_page"]',
      hedef
    ))
  }
  for (ad in names(hedefler)[!hedefler]) shinyjs::disable(ad)
  invisible(NULL)
}

mb_bos_durum <- function(simge, baslik, metin) {
  htmltools::tags$div(
    class = "mb-bos-durum",
    htmltools::tags$span(class = "mb-bos-durum-ikon", shiny::icon(simge)),
    htmltools::tags$h3(baslik),
    htmltools::tags$p(metin)
  )
}

mb_liste_grup_basligi <- function(etiket, sayi) {
  htmltools::tags$h3(class = "mb-liste-grup", etiket, htmltools::tags$span(sayi))
}

# Satır içi olay: değer JSON olarak kodlanır, tırnaklar niteliği bozamaz.
mb_girdi_olayi <- function(girdi_id, deger) {
  sprintf(
    "Shiny.setInputValue(%s, %s, {priority: 'event'});",
    jsonlite::toJSON(girdi_id, auto_unbox = TRUE),
    jsonlite::toJSON(deger, auto_unbox = TRUE)
  )
}

# Kısa tarih: bugün saat, bu yıl "19 Ara", önceki yıllar "19.12.2025".
# Ay adları yerel ayardan bağımsızdır (Windows ve Linux aynı sonucu verir).
mb_kisa_tarih <- function(zaman, simdi = Sys.time()) {
  aylar <- c("Oca", "Şub", "Mar", "Nis", "May", "Haz",
             "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara")
  tz <- attr(zaman, "tzone")
  tz <- if (length(tz) && nzchar(tz[1])) tz[1] else "Europe/Istanbul"
  gun <- format(zaman, "%Y-%m-%d", tz = tz)
  bugun <- format(simdi, "%Y-%m-%d", tz = tz)
  sonuc <- paste(as.integer(format(zaman, "%d", tz = tz)),
                 aylar[as.integer(format(zaman, "%m", tz = tz))])
  eski <- which(substr(gun, 1, 4) != substr(bugun, 1, 4))
  sonuc[eski] <- format(zaman[eski], "%d.%m.%Y", tz = tz)
  ayni_gun <- which(gun == bugun)
  sonuc[ayni_gun] <- format(zaman[ayni_gun], "%H:%M", tz = tz)
  sonuc[is.na(zaman)] <- ""
  sonuc
}

# İstanbul gece yarısına tek atımlık geçersizleştirme kurar; sürekli yoklama yapmaz.
mb_istanbul_gun_reaktif <- function(session, simdi_fn = Sys.time) {
  shiny::reactive({
    simdi <- simdi_fn()
    yerel <- as.POSIXlt(simdi, tz = "Europe/Istanbul")
    saniye <- 86400 - (yerel$hour * 3600 + yerel$min * 60 + yerel$sec)
    shiny::invalidateLater(ceiling(max(1, saniye) * 1000), session)
    format(simdi, "%Y-%m-%d", tz = "Europe/Istanbul")
  })
}

# Arama sunucuda çalışır. Kısa tarih yalnız tabloya eklenir, dışa aktarım ham kalır.
mb_gecmis_tablosu <- function(veri, simdi = Sys.time()) {
  zaman <- as.POSIXct(veri$Tarih, format = "%d.%m.%Y - %H:%M", tz = "Europe/Istanbul")
  kisa <- mb_kisa_tarih(zaman, simdi)
  saat <- format(zaman, "%H:%M")
  ekle <- which(!is.na(zaman) & kisa != saat)
  kisa[ekle] <- paste(kisa[ekle], saat[ekle])
  yanit <- veri$Cevap
  uzun <- which(nchar(yanit) > 100L)
  yanit[uzun] <- paste0(substr(yanit[uzun], 1L, 100L), "\u2026")
  transform(as.data.frame(veri), Cevap = yanit, KisaTarih = kisa, Zaman = as.numeric(zaman))
}
