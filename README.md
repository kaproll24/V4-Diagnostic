# V4 Tanılama — iOS 15

Bağımsız, yeni bundle ID'li, salt okunur depolama tanılama projesi. Orijinal iCleaner binary'sini veya ayrıcalıklı yardımcı kodu içermez. Uygulamanın kendi Caches/tmp klasörlerini veya iOS Dosyalar seçicisiyle erişimine izin verilen bir klasörü tarar. Diğer uygulamaların korumalı özel alanlarını taramaz.

Her çalıştırmada iPhone'un yerel tarih/saatini, dosya ve klasör sayısını, mantıksal dosya boyutunu, hataların domain/kod/açıklamasını ve taramanın tamamlanıp tamamlanmadığını kendi Documents klasörüne benzersiz bir TXT raporu olarak kaydeder. Log paylaşılabilir. Dosya içeriğini okumaz veya dosya silmez. Sembolik bağlantıları atlar. Her kök için 100.000 öğede sınırlama ve ilk 500 hatanın ayrıntısını kaydeder. Mantıksal boyut, garanti edilen geri kazanılabilir alan değildir.

## Windows'tan GitHub Actions ile IPA
1. ZIP'i açın ve içindeki tüm dosyaları (gizli .github dizini dahil) yeni bir GitHub reposunun köküne aktarın. Bu klasörü dışarıdan iç içe aktarmayın. Özellikle .github/workflows/build-ipa.yml repo köküne göre bu konumda olmalı.
2. Actions sekmesinden **Build V4 Tanilama IPA** → **Run workflow** seçin.
3. İşlem başarılı olduktan sonra çalıştırmanın Artifacts bölümünden **V4-Diagnostic-iOS15** zip'ini indirin; içindeki .ipa, Xcode tarafından imzasız üretilen arm64 pakettir.
4. Meşru bir iOS imzalama/kurulum yolu kullanın. Bu ortamda ne Xcode derlemesi ne cihazda kurulum doğrulanmıştır. Önce derleme sonucunu kontrol edin.

macos-15 runner kullanılır. Private repo kullanımı ücretli kota tüketebilir; workflow otomatik değil, elle başlatılır.
