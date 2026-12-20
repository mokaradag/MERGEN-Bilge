# Dosya Yolu: R/module_destek_hakkinda.R
# Açıklama: Hakkında alt sayfası modülü.
#            Marka işareti, ürün adı ve sürüm; temel özellikler ve sayfa
#            rehberi ince çizgili sade listeler olarak sunulur.

# ==============================================================================
# HAKKINDA UI
# ==============================================================================

# Başlık + tek satırlık açıklama; liste satırı olarak çizilir.
.destek_hakkinda_satir <- function(baslik, aciklama) {
  div(
    class = "destek-hakkinda-satir",
    span(class = "destek-hakkinda-satir-baslik", baslik),
    span(class = "destek-hakkinda-satir-aciklama", aciklama)
  )
}

.destek_hakkinda_bolum <- function(baslik, ...) {
  tags$section(
    class = "destek-hakkinda-bolum",
    h3(class = "destek-hakkinda-section-title", baslik),
    div(class = "destek-hakkinda-liste", ...)
  )
}

destekHakkindaUI <- function(id) {
  ns <- NS(id)
  div(
    class = "destek-hakkinda-container",

    div(
      class = "destek-hakkinda-ust",
      span(class = "destek-hakkinda-isaret", `aria-hidden` = "true", mb_brand_mark_svg()),
      h2(class = "destek-hakkinda-title", "MERGEN Bilge"),
      p(class = "destek-hakkinda-surum", paste("Sürüm", get_current_version())),
      p(class = "destek-hakkinda-subtitle",
        "Kurumsal ortamlar için tasarlanmış, Türkçe odaklı yapay zekâ asistanı."
      )
    ),

    .destek_hakkinda_bolum(
      "Temel özellikler",
      .destek_hakkinda_satir("Akıllı söyleşi",
        "Doğal dilde soru, analiz ve fikir alışverişi. Yanıtlar gerçek zamanlı akar; kod vurgulanır, takip soruları önerilir."),
      .destek_hakkinda_satir("Güvenlik",
        "Söyleşiler kullanıcı bazında ayrı tutulur, API anahtarları şifrelenerek saklanır, oturum zaman aşımı uygulanır."),
      .destek_hakkinda_satir("Dosya analizi",
        "Excel, PDF, Word, RData ve daha birçok biçim; MCP araçlarıyla derinlemesine analiz, özetleme ve veri işleme."),
      .destek_hakkinda_satir("Beş asistan personası",
        "Farklı çalışma tarzlarını temsil eden beş persona; her biri kendi yaklaşımı ve iletişim tarzıyla destek sunar.")
    ),

    .destek_hakkinda_bolum(
      "Sayfa rehberi",
      .destek_hakkinda_satir("Ana Söyleşi",
        "Sorunuzu yazın ya da mikrofonla söyleyin, dosyaları sürükleyip bırakın. Yanıtlar gerçek zamanlı akar; takip sorularıyla devam edebilirsiniz."),
      .destek_hakkinda_satir("Söyleşi Yönetimi",
        "Söyleşi Geçmişi, Kayıtlı Söyleşiler, Ortak Söyleşiler ve Görsel Galerisi: geçmişe dönün, arayın, yer imi ekleyin, görselleri indirin."),
      .destek_hakkinda_satir("Bilge Yolaç",
        "Proje klasörü üzerinde araçlarla çok adımlı işler yürüten çalışma alanı; Oturumlar ve ortak oturumlar buradan yönetilir."),
      .destek_hakkinda_satir("Ortak Çalışmalarım",
        "Ekip ile paylaşılan söyleşi ve oturumların merkezi: odaya davet edin, belgeleri birlikte kullanın."),
      .destek_hakkinda_satir("Dosya Yönetimi",
        "Yüklenen belgeler ve üretilen çıktılar: sürükle-bırak ile yükleme, önizleme ve söyleşiye ekleme."),
      .destek_hakkinda_satir("Ayarlar",
        "Üst çubuktaki dişli simgesinden açılır: persona, araçlar, arayüz, ses ve API anahtarı tercihleri."),
      .destek_hakkinda_satir("Destek",
        "Üst çubuktaki soru işareti simgesinden açılır: Yardım Asistanı, iletişim kanalları, geri bildirim ve hata bildirimi, yenilikler.")
    )
  )
}

# ==============================================================================
# HAKKINDA SERVER
# ==============================================================================

destekHakkindaServer <- function(id) {
  moduleServer(id, function(input, output, session) {
    # Hakkında sayfası statik içerik, sunucu mantığı gerekmez
    invisible(NULL)
  })
}
