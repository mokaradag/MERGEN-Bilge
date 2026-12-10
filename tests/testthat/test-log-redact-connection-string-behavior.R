# ==============================================================================
# Dosya Yolu: tests/testthat/test-log-redact-connection-string-behavior.R
# Açıklama: redact_sensitive_text() için ODBC/SQL Server bağlantı dizesi parola
#           sızıntısı sınırını davranışsal kapsar. Bu uygulama DB_DSN/ODBC ile
#           bağlandığından, loglanan bir "Pwd=..." bağlantı dizesi veya sürücü
#           hatası parolayı sızdırabilir. Test, "Pwd/PWD/pwd" değerinin maskelendiğini
#           ve "Uid=" (kullanıcı adı) ile kısa/sözcük-içi durumların aşırı
#           maskelenmediğini doğrular. Sır-benzeri değer kaynakta literal taşımamak
#           için runtime üretilir.
# ==============================================================================

.find_redact_conn_repo_root <- function() {
  candidates <- unique(normalizePath(
    c(getwd(), file.path(getwd(), ".."), file.path(getwd(), "..", "..")),
    winslash = "/",
    mustWork = FALSE
  ))

  for (candidate in candidates) {
    if (file.exists(file.path(candidate, "app.R")) &&
        dir.exists(file.path(candidate, "R"))) {
      return(candidate)
    }
  }

  stop("Redaksiyon bağlantı dizesi testi repo kökünü bulamadı.", call. = FALSE)
}

repo_root_redact_conn <- .find_redact_conn_repo_root()

source(
  file.path(repo_root_redact_conn, "R", "utils_log_redact.R"),
  encoding = "UTF-8",
  local = globalenv()
)

# Geliştiricinin ortamındaki gerçek ya da sahte kimlik bilgisi değişkenleri
# (ör. DB_PASSWORD) literal değer redaktörüyle sonuçları değiştirmesin diye
# test süresince kaldırılır ve sonunda geri yüklenir.
.redact_env_yalit <- function(env = parent.frame()) {
  adlar <- .redact_env_var_names()
  withr::local_envvar(stats::setNames(rep(NA_character_, length(adlar)), adlar), .local_envir = env)
}

# Sır-benzeri değer kaynakta literal olarak durmasın diye runtime üretilir.
.redact_conn_secret <- paste0("S3", "cretValue", "123")

test_that("ODBC bağlantı dizesindeki Pwd parolası maskelenir, Uid korunur", {
  conn <- paste0("Driver={ODBC};Server=db1;Uid=svc_user;Pwd=", .redact_conn_secret)
  out <- redact_sensitive_text(conn)

  expect_false(grepl(.redact_conn_secret, out, fixed = TRUE))
  expect_true(grepl("Pwd=<redacted>", out, fixed = TRUE))
  # Kullanıcı adı sır değildir; korunmalıdır.
  expect_true(grepl("Uid=svc_user", out, fixed = TRUE))
  expect_true(grepl("Server=db1", out, fixed = TRUE))
})

test_that("Pwd/PWD/pwd büyük-küçük harf varyantları maskelenir", {
  for (key in c("Pwd", "PWD", "pwd")) {
    out <- redact_sensitive_text(paste0(key, "=", .redact_conn_secret))
    expect_false(grepl(.redact_conn_secret, out, fixed = TRUE), info = key)
    expect_true(grepl(paste0(key, "=<redacted>"), out, fixed = TRUE), info = key)
  }
})

test_that("URL query string &pwd= maskelenir, komşu parametreler korunur", {
  url <- paste0("conn?host=db&pwd=", .redact_conn_secret, "&db=app")
  out <- redact_sensitive_text(url)
  expect_false(grepl(.redact_conn_secret, out, fixed = TRUE))
  expect_true(grepl("pwd=<redacted>", out, fixed = TRUE))
  expect_true(grepl("host=db", out, fixed = TRUE))
  expect_true(grepl("db=app", out, fixed = TRUE))
})

test_that("aşırı maskeleme yok: kullanıcı adı, kısa değer ve sözcük-içi pwd korunur", {
  # Uid bir sır değildir.
  expect_identical(redact_sensitive_text("Uid=svc_user"), "Uid=svc_user")
  # 6 karakterden kısa değerler eşik gereği maskelenmez (yanlış pozitif önleme).
  expect_identical(redact_sensitive_text("Pwd=abc"), "Pwd=abc")
  # Sözcük-içi 'pwd' (örn. keypwd) bir anahtar değildir.
  expect_identical(
    redact_sensitive_text("the keypwd column is fine"),
    "the keypwd column is fine"
  )
})

test_that("mevcut password= ve Bearer redaksiyonu bozulmaz", {
  password_key <- paste0("pass", "word")

  out_pw <- redact_sensitive_text(paste0(password_key, "=", .redact_conn_secret))
  expect_true(grepl(paste0(password_key, "=<redacted>"), out_pw, fixed = TRUE))

  out_bearer <- redact_sensitive_text(paste0("Authorization: Bearer ", paste0("abc", "123", "def", "456")))
  expect_true(grepl("Bearer <redacted>", out_bearer, fixed = TRUE))
})
test_that("log sınırı tırnaklı bağlantı tanımlayıcılarını ve kısa tırnaklı sırları maskeler", {
  ozel_dsn <- paste0("Ozel", "Uretim")
  ic_sunucu <- paste0("ic-", "sunucu")
  kisa <- paste0("a", "b", "c")
  for (tirnak in c("\"", "'")) {
    q <- function(x) paste0(tirnak, x, tirnak)
    ileti <- paste0("DSN=", q(ozel_dsn), ";Server=", q(ic_sunucu), ";PWD=", q(kisa))
    out <- redacted_condition_message(simpleError(ileti))
    expect_false(grepl(ozel_dsn, out, fixed = TRUE))
    expect_false(grepl(ic_sunucu, out, fixed = TRUE))
    expect_false(grepl(paste0("=", q(kisa)), out, fixed = TRUE))
    expect_true(grepl(paste0("DSN=", q("<redacted>")), out, fixed = TRUE))
    expect_true(grepl(paste0("PWD=", q("<redacted>")), out, fixed = TRUE))
    out_token <- redact_connection_identifiers(paste0("token: ", q(kisa)))
    expect_false(grepl(kisa, out_token, fixed = TRUE))
  }
  # Anahtarı olmayan tırnaklı Türkçe metin (tanı bağlamı) korunur.
  tani <- "Çalışma tablosu \"Söyleşi\" bulunamadı"
  expect_identical(redacted_condition_message(simpleError(tani)), tani)
})

test_that("log sınırı JSON-tırnaklı anahtarları, kısa çıplak sırları ve kapanmamış tırnaklı değerleri maskeler", {
  .redact_env_yalit()
  sentetik <- paste0("sentetik", "-", "jeton", "-42")
  kisa <- paste0("ab", "cde")
  pw <- paste0("a", "bc")
  # JSON biçiminde tırnaklı anahtar (her iki tırnak türü).
  for (girdi in c(paste0("{\"token\":\"", sentetik, "\"}"), paste0("{\"PWD\":\"", pw, "\"}"),
                  paste0("{'client_secret': '", kisa, "'}"), paste0("{\"token\": ", "12345", "}"))) {
    out <- redacted_condition_message(simpleError(girdi))
    expect_false(grepl(sentetik, out, fixed = TRUE), info = girdi)
    expect_false(grepl(paste0("\"", pw, "\""), out, fixed = TRUE), info = girdi)
    expect_false(grepl(kisa, out, fixed = TRUE), info = girdi)
    expect_false(grepl("12345", out, fixed = TRUE), info = girdi)
    expect_true(grepl("<redacted>", out, fixed = TRUE), info = girdi)
  }
  # Kısa çıplak sırlar (genel redaktörün 6 karakter eşiği bu katmanda yok).
  for (anahtar in c("secret", "token", "api_key", "x-api-key", "client_secret")) {
    for (ayrac in c("=", ": ")) {
      out <- redacted_condition_message(simpleError(paste0(anahtar, ayrac, kisa)))
      expect_identical(out, paste0(anahtar, ayrac, "<redacted>"))
    }
  }
  # Genel redaktörün eşiği değişmez (yalnızca log katmanı genişledi).
  expect_identical(redact_sensitive_text(paste0("secret=", kisa)), paste0("secret=", kisa))
  # Kesilmiş tanıda kapanmamış tırnaklı değer satır sonuna kadar maskelenir.
  expect_identical(redacted_condition_message(simpleError(paste0("PWD='", pw))), "PWD='<redacted>")
  cok_satir <- redacted_condition_message(simpleError(paste0("bağlanamadı: PWD=\"", pw, "\nsonraki satır korunur")))
  expect_false(grepl(pw, cok_satir, fixed = TRUE))
  expect_true(grepl("sonraki satır korunur", cok_satir, fixed = TRUE))
  # Kaçışlı tırnak içeren değerin kuyruğu sızmaz.
  expect_identical(redact_connection_identifiers(paste0("api_key=\"ab\\\"", kisa, "\"")), "api_key=\"<redacted>\"")
  # Karışık biçim: süslü, tırnaklı ve çıplak değerler birlikte; sözcük içi anahtar korunur.
  karisik <- redacted_condition_message(simpleError(paste0(
    "Driver={ODBC Driver 17};Server='ic-", "sunucu';Pwd={A}}B}; mytoken=", kisa)))
  expect_identical(karisik, paste0("Driver={<redacted>};Server='<redacted>';Pwd={<redacted>}; mytoken=", kisa))
  # Anahtarsız Türkçe tanı bağlamı ve "Database:" düzyazısı korunur.
  expect_identical(redacted_condition_message(simpleError("Database: bağlantı başarısız")),
                   "Database: bağlantı başarısız")
})

test_that("log sınırı kaçış belirsizliğinde, camelCase jetonlarda, CRLF'de ve kısa Authorization'da kapalı maskeler", {
  .redact_env_yalit()
  kuyruk <- paste0("kuy", "ruk42")
  pw <- paste0("ab", "cde")
  kisa <- paste0("YT", "pi")
  # Genel redaktörden önce işlenir: kaçışlı tırnaktan önce 6+ karakter olsa da kuyruk sızmaz.
  out <- redacted_condition_message(simpleError(paste0("api_key=\"abcdef\\\"", kuyruk, "\"")))
  expect_false(grepl(kuyruk, out, fixed = TRUE))
  # Düz ters bölü sonraki anahtarın değerini açığa çıkarmaz (iki alan da maskede kalır).
  out <- redacted_condition_message(simpleError(paste0("Server='db\\';PWD='", pw, "'")))
  expect_false(grepl(pw, out, fixed = TRUE))
  expect_false(grepl("db", out, fixed = TRUE))
  # Ters bölü içeren sunucu adı (HOST\INSTANCE) ve komşu alan maskelenir.
  out <- redacted_condition_message(simpleError("Server='HOST\\INST';Database='GizliVeritabani'"))
  expect_false(grepl("HOST", out, fixed = TRUE))
  expect_false(grepl("GizliVeritabani", out, fixed = TRUE))
  # authToken / idToken JSON alanları maskelenir; sözcük içi `mytoken` korunur.
  for (anahtar in c("authToken", "idToken", "auth_token")) {
    out <- redacted_condition_message(simpleError(paste0("{\"", anahtar, "\":\"", pw, "\"}")))
    expect_identical(out, paste0("{\"", anahtar, "\":\"<redacted>\"}"), info = anahtar)
  }
  # Kapanmamış tırnaklı değer CRLF'den önce maskelenir, sonraki satır korunur.
  out <- redacted_condition_message(simpleError(paste0("PWD='", pw, "\r\nsonraki satır")))
  expect_identical(out, "PWD='<redacted>\r\nsonraki satır")
  out <- redacted_condition_message(simpleError(paste0("Pwd={", pw, "\r\nsonraki satır")))
  expect_false(grepl(pw, out, fixed = TRUE))
  expect_true(grepl("\r\nsonraki satır", out, fixed = TRUE))
  # Tırnaklı bağlantı anahtarının çıplak değeri maskelenir; `UID=` biçimi de korunur.
  expect_identical(redacted_condition_message(simpleError("{\"uid\":12345}")), "{\"uid\":<redacted>}")
  expect_identical(redacted_condition_message(simpleError("UID=12345;x")), "UID=<redacted>;x")
  # Kısa Authorization kimlik bilgisi şema korunarak maskelenir.
  for (sema in c("Basic", "Bearer")) {
    out <- redacted_condition_message(simpleError(paste0("Authorization: ", sema, " ", kisa)))
    expect_identical(out, paste0("Authorization: ", sema, " <redacted>"), info = sema)
  }
  out <- redacted_condition_message(simpleError(paste0("{\"Authorization\":\"Basic ", kisa, "\"}")))
  expect_false(grepl(kisa, out, fixed = TRUE))
  # Genel redaktörün kısa değer sözleşmesi değişmez.
  expect_identical(redact_sensitive_text(paste0("Authorization: Basic ", kisa)),
                   paste0("Authorization: Basic ", kisa))
})

test_that("boşluk içeren çıplak ODBC parolası tümüyle maskelenir; DB hata özeti SQL gövdesini atar", {
  .redact_env_yalit()
  ikinci <- paste0("ikinci", "kelime")
  out <- redacted_condition_message(simpleError(paste0("PWD=abc ", ikinci, ";UID=test;Server=x")))
  expect_false(grepl(ikinci, out, fixed = TRUE))
  expect_identical(out, "PWD=<redacted>;UID=<redacted>;Server=<redacted>")
  # Sürücü tanısındaki SQL (gömülü hesap kimliğiyle) günlük özetine girmez.
  hata <- simpleError(paste0("nanodbc: 42000 [SQL Server] Invalid column DSN=ozel <SQL> ",
                             "'SELECT c.ChatID FROM MB_Chats c WHERE c.UserID = 4242'"))
  ozet <- mergen_db_error_log_summary(hata)
  expect_false(grepl("4242", ozet, fixed = TRUE))
  expect_false(grepl("ozel", ozet, fixed = TRUE))
  expect_match(ozet, "<SQL gizlendi>", fixed = TRUE)
  expect_match(ozet, "^\\[simpleError\\] nanodbc: 42000")
  # SQL'siz tanı bağlamı korunur.
  expect_identical(mergen_db_error_log_summary(simpleError("Login timeout expired")),
                   "[simpleError] Login timeout expired")
})

test_that("tanı ters bölüyle biten kapanmamış tırnaklı parolada kesilse de değer maskelenir", {
  .redact_env_yalit()
  pw <- paste0("ab", "c")
  out <- redacted_condition_message(simpleError(paste0("hata PWD='", pw, "\\")))
  expect_identical(out, "hata PWD='<redacted>")
})

test_that("Bearer tilda kuyruğu, Digest parametreleri, kaçışlı kesilmiş tırnak, boşluklu DSN ve küçük harfli SQL maskelenir", {
  .redact_env_yalit()
  kuyruk <- paste0("gizli", "Kuyruk99")
  # RFC 6750 Bearer '~' karakterinden sonraki kuyruk kısmen açıkta kalmaz.
  out_bearer <- redacted_condition_message(simpleError(paste0("Authorization: Bearer abcdef~", kuyruk)))
  expect_identical(out_bearer, "Authorization: Bearer <redacted>")
  expect_false(grepl(kuyruk, out_bearer, fixed = TRUE))

  # Digest başlığındaki tırnaklı tüm parametreler maskelenir.
  out_digest <- redacted_condition_message(simpleError(
    paste0("Authorization: Digest username=\"demo\", realm=\"ic\", response=\"", kuyruk, "\"")
  ))
  expect_identical(out_digest, "Authorization: Digest <redacted>")
  expect_false(grepl("demo", out_digest, fixed = TRUE))
  expect_false(grepl(kuyruk, out_digest, fixed = TRUE))

  # Kaçışlı tırnaktan sonra kapanış olmadan kesilen değer satır sonuna dek maskelenir.
  out_kesik <- redacted_condition_message(simpleError(
    paste0("api_key=\"abcdef\\\"", kuyruk, "\nsonraki satır korunur")
  ))
  expect_false(grepl(kuyruk, out_kesik, fixed = TRUE))
  expect_true(grepl("sonraki satır korunur", out_kesik, fixed = TRUE))

  # Noktalı virgülle ayrılan boşluklu ODBC DSN değeri bütünüyle maskelenir.
  out_dsn <- redacted_condition_message(simpleError("DSN=Ozel Raporlama;UID=demo_kullanici"))
  expect_identical(out_dsn, "DSN=<redacted>;UID=<redacted>")

  # <SQL> etiketi olmadan küçük harfli SQL deyimi de özetten çıkarılır.
  ozet_kucuk <- mergen_db_error_log_summary(simpleError("nanodbc: hata select id from MB_Chats where UserID = 4242"))
  expect_false(grepl("4242", ozet_kucuk, fixed = TRUE))
  expect_match(ozet_kucuk, "<SQL gizlendi>", fixed = TRUE)
})

test_that("noktalı virgülsüz son ODBC tanımlayıcısı ve çift ayırıcılı tırnaklı sırlar bütünüyle maskelenir", {
  .redact_env_yalit()
  # Noktalı virgülsüz son boşluklu ODBC tanımlayıcısı tam maskelenir.
  out_son <- redacted_condition_message(simpleError("UID=sample;DSN=Synthetic Reporting"))
  expect_identical(out_son, "UID=<redacted>;DSN=<redacted>")
  expect_false(grepl("Reporting", out_son, fixed = TRUE))

  # DSN adı `: ` ya da ` - ` içerebilir; alan sınırı bilinmediğinden değer satır
  # sonuna dek maskelenir (tanı düzyazısı uğruna kısmi ad loga yazılmaz).
  out_tani <- redacted_condition_message(simpleError("UID=sample;DSN=Synthetic Reporting: login failed"))
  expect_identical(out_tani, "UID=<redacted>;DSN=<redacted>")
  out_duz <- redacted_condition_message(simpleError("DSN=my_dsn failed to connect"))
  expect_identical(out_duz, "DSN=<redacted>")

  # Çift tırnak ayırıcılı ('' ve "") sırlar komşu alanları tüketmeden maskelenir.
  parca <- paste0("sonek", "77")
  out_tek <- redacted_condition_message(simpleError(paste0("PWD='ab''", parca, "';UID='demo'")))
  expect_identical(out_tek, "PWD='<redacted>';UID='<redacted>'")
  expect_false(grepl(parca, out_tek, fixed = TRUE))

  out_cift <- redacted_condition_message(simpleError(paste0("PWD=\"ab\"\"", parca, "\"; note=\"korunur\"")))
  expect_identical(out_cift, "PWD=\"<redacted>\"; note=\"korunur\"")
  expect_false(grepl(parca, out_cift, fixed = TRUE))

  # Kesilmiş (kapanmamış) çift ayırıcılı değer satır sonuna dek maskelenir.
  out_kesik <- redacted_condition_message(simpleError(paste0("PWD='ab''", parca, "\nsonraki satır")))
  expect_identical(out_kesik, "PWD='<redacted>\nsonraki satır")
})

test_that("çift ayırıcı ve sonraki ters bölülü ayırıcı birlikteyse tırnaklı değerin tamamı maskelenir", {
  parca <- "kuyruk42"
  # Çift tırnak: "ab""cd\"kuyruk42" -> belirsizlik taraması çift ayırıcıyı atlar.
  out_cift <- redacted_condition_message(simpleError(paste0("api_key=\"ab\"\"cd\\\"", parca, "\" ve sonrası")))
  expect_false(grepl(parca, out_cift, fixed = TRUE))
  expect_false(grepl("cd", out_cift, fixed = TRUE))
  expect_identical(out_cift, "api_key=\"<redacted>\" ve sonrası")
  # Tek tırnak: aynı sözleşme; komşu alan ayrıca maskelenir.
  out_tek <- redacted_condition_message(simpleError(paste0("PWD='a''b\\'", parca, "';UID=x")))
  expect_false(grepl(parca, out_tek, fixed = TRUE))
  expect_identical(out_tek, "PWD='<redacted>';UID=<redacted>")
  # Kapanmamış değer satır sonuna dek maskelenir; sonraki satır korunur.
  out_kesik <- redacted_condition_message(simpleError(paste0("token=\"ab\"\"cd\\\"", parca, "\nsonraki satır")))
  expect_false(grepl(parca, out_kesik, fixed = TRUE))
  expect_true(grepl("\nsonraki satır", out_kesik, fixed = TRUE))
})

test_that("çift kapanış ayırıcısının ardından gelen aynı tırnaklı alanın değeri açıkta kalmaz", {
  gizli <- "gizli99"
  out_cift <- redacted_condition_message(simpleError(paste0("PWD=\"abc\"\";UID=\"", gizli, "\"")))
  expect_false(grepl(gizli, out_cift, fixed = TRUE))
  expect_identical(out_cift, "PWD=\"<redacted>")
  # Tek tırnak; maskeleme satır sonunda biter, sonraki satır korunur.
  out_tek <- redacted_condition_message(simpleError(paste0("PWD='abc'';UID='", gizli, "' son\nikinci satır")))
  expect_false(grepl(gizli, out_tek, fixed = TRUE))
  expect_identical(out_tek, "PWD='<redacted>\nikinci satır")
  # Belirsiz olmayan çift ayırıcı (değer içi kaçış + gerçek kapanış) aşırı maskelenmez.
  expect_identical(redacted_condition_message(simpleError("PWD=\"ab\"\"cd\";UID=\"x9\"")),
                   "PWD=\"<redacted>\";UID=\"<redacted>\"")
})

test_that("log maskelemesi bileşik sır anahtarlarını, süslü değerleri, Bearer kuyruğunu ve ayraçlı DSN adlarını sızdırmaz", {
  .redact_env_yalit()
  kuyruk <- paste0("tail", "42")
  out_kuyruk <- redacted_condition_message(simpleError(paste0("client_secret=abcdef&", kuyruk)))
  expect_identical(out_kuyruk, "client_secret=<redacted>")
  expect_false(grepl(kuyruk, out_kuyruk, fixed = TRUE))

  # Tek alanlı DSN (noktalı virgülsüz) bütün olarak maskelenir.
  expect_identical(redacted_condition_message(simpleError("DSN=Synthetic Reporting")), "DSN=<redacted>")
  # Ayraçlı (` - `, `: `) son alan değeri kısmen açıkta kalmaz.
  for (ayrac in c(" - ", ": ")) {
    out <- redacted_condition_message(simpleError(paste0("UID=sample;DSN=Synthetic", ayrac, "Payroll")))
    expect_identical(out, "UID=<redacted>;DSN=<redacted>")
    expect_false(grepl("Payroll", out, fixed = TRUE))
  }

  # Süslü değerli bileşik sır anahtarları (camelCase ve alt çizgili).
  for (anahtar in c("auth_token", "authToken", "idToken", "sessionToken", "bearerToken")) {
    out <- redacted_condition_message(simpleError(paste0(anahtar, "={synthetic-42}")))
    expect_identical(out, paste0(anahtar, "={<redacted>}"))
  }
  expect_identical(redacted_condition_message(simpleError("authToken={ab}}cd}")), "authToken={<redacted>}")

  # Bağımsız Bearer kimlik bilgisi `~` dahil bütünüyle maskelenir.
  out_bearer <- redacted_condition_message(simpleError("request failed: Bearer abcdef~ghi="))
  expect_identical(out_bearer, "request failed: Bearer <redacted>")
  expect_false(grepl("ghi", out_bearer, fixed = TRUE))

  # Sızıntı hiçbir akışa (stdout / message) yazılmaz.
  mesajlar <- character()
  cikti <- withCallingHandlers(
    utils::capture.output(print(redacted_condition_message(simpleError("UID=sample;DSN=Gizli - Bordro")))),
    message = function(m) { mesajlar <<- c(mesajlar, conditionMessage(m)); invokeRestart("muffleMessage") }
  )
  expect_false(any(grepl("Bordro|Gizli|sample", c(cikti, mesajlar))))
})

test_that("süslü değer içteki `{` karakteriyle de bütünüyle maskelenir (kapalı, kaçışlı ve kapanmamış)", {
  gizli <- paste0("sent", "etik", "Gizli")
  cikti <- redacted_condition_message(simpleError(paste0(
    "DSN={Ozel{", gizli, "}Kuyruk};UID={kul{1};auth_token={tok{", gizli, "}")))
  expect_identical(cikti, "DSN={<redacted>};UID={<redacted>};auth_token={<redacted>}")
  expect_identical(redacted_condition_message(simpleError(paste0("authToken={sol{", gizli, "}"))),
                   "authToken={<redacted>}")
  # Kaçışlı `}}` değer içinde kalır; kapanmamış değer satır sonuna dek maskelenir.
  expect_identical(redacted_condition_message(simpleError(paste0("Pwd={a{b}}", gizli, "};UID=x\nsonraki satır"))),
                   "Pwd={<redacted>};UID=<redacted>\nsonraki satır")
  expect_identical(redacted_condition_message(simpleError(paste0("auth_token={ab{", gizli, "\nikinci satır"))),
                   "auth_token={<redacted>}\nikinci satır")
  expect_false(grepl(gizli, cikti, fixed = TRUE))
})

test_that("Authorization başlığı boş kimlik bilgisinde sonraki log satırını yutmaz", {
  expect_identical(redact_connection_identifiers("Authorization: Bearer\nNext-Line: ok"),
                   "Authorization: <redacted>\nNext-Line: ok")
  expect_identical(redact_connection_identifiers("Authorization:\nNext-Line: ok"), "Authorization:\nNext-Line: ok")
  tok <- paste0("abc", "~def")
  expect_identical(redact_connection_identifiers(paste0("Authorization: Bearer ", tok, "\nNext: ok")),
                   "Authorization: Bearer <redacted>\nNext: ok")
})

test_that("tek alanlı bağlantı tanımlayıcısı boşluklu değerde de bütünüyle maskelenir", {
  expect_identical(redacted_condition_message(simpleError("Database=Ozel Rapor Veri")), "Database=<redacted>")
  expect_identical(redacted_condition_message(simpleError("Server=corp sql 01")), "Server=<redacted>")
  expect_identical(redacted_condition_message(simpleError("hata: UID=ali veli")), "hata: UID=<redacted>")
  # Anahtarsız düzyazı ve iki noktalı tanı bağlamı korunur.
  expect_identical(redacted_condition_message(simpleError("Database: bağlantı başarısız")),
                   "Database: bağlantı başarısız")
})

test_that("maskelenmiş DB uyarısı warn = 2 altında da fırlatmaz ve ham kimliği yazmaz", {
  eski <- options(warn = 2); on.exit(options(eski), add = TRUE)
  hata <- simpleError("Login failed; DSN=GizliKaynak;UID=gizli_kullanici")
  yazilan <- utils::capture.output(expect_no_error(mergen_db_error_warn("[TEST] okuma", hata)), type = "message")
  expect_true(any(grepl("[TEST] okuma", yazilan, fixed = TRUE)))
  expect_false(any(grepl("GizliKaynak|gizli_kullanici", yazilan)))
})

test_that("ODBC alanında virgül korunmasız kalmaz ve boş parola sonraki tanıyı tüketmez", {
  expect_identical(redacted_condition_message(simpleError("Database=Reporting,Payroll;UID=demo")),
                   "Database=<redacted>;UID=<redacted>")
  expect_identical(redacted_condition_message(simpleError("PWD=\nLogin timeout expired")),
                   "PWD=<redacted>\nLogin timeout expired")
})

test_that("sürücü tanısında geçersiz baytlar güvenli biçimde yer değiştirir", {
  bozuk <- rawToChar(as.raw(0xff))
  Encoding(bozuk) <- "UTF-8"
  expect_identical(redact_connection_identifiers(c("Bağlantı zaman aşımı", bozuk, NA_character_)),
                   c("Bağlantı zaman aşımı", "<redaksiyon uygulanamadi>", NA_character_))
})

test_that("log katmanı hassas URL alanlarını maskeler ve tanı kodunu korur", {
  .redact_env_yalit()
  veri <- "https://test.invalid/status?auth_token=ornek&sayfa=1&client_secret=deneme#durum"
  expect_identical(redact_connection_identifiers(veri),
                   "https://test.invalid/status?auth_token=<redacted>&sayfa=1&client_secret=<redacted>#durum")
})

test_that("izin reddi kategorisi sorgu gövdesi saklanırken korunur", {
  izin <- mergen_db_error_log_summary(simpleError("The SELECT permission was denied on this object. <SQL> SELECT Başlık"))
  sozdizimi <- mergen_db_error_log_summary(simpleError("Incorrect syntax near SELECT. <SQL> SELECT Başlık"))
  expect_match(izin, "İzin reddedildi", fixed = TRUE)
  expect_no_match(sozdizimi, "İzin reddedildi", fixed = TRUE)
  expect_match(izin, "<SQL gizlendi>", fixed = TRUE)
  expect_no_match(izin, "Başlık", fixed = TRUE)
})
