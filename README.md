# V4.2 Tanılama — iOS 15+

V4.1'in geliştirilmiş sürümü, aynı bundle ID ve özgün mavi süpürge ikonu.

## Uygulamalar
- Dosyalar seçicisinden izin verilen uygulama klasörleri bookmark olarak yerel cihazda saklanır. Bir klasörü ilk kez eklemek gerekir; V4.1'de kayıtlar oturumluk olduğundan otomatik taşınamaz.
- Uygulamalar anahtarı varsayılan olarak açıktır. Kayıtlı bütün uygulamalar kategori seçimine ve hariç tutma listesine göre bir kerede taranır. Anahtarı kapatmak kayıtları veya dosyaları silmez.
- Hariç tutulacak uygulamalar listesi kalıcıdır. Bir uygulama hariç tutulursa ona ait bütün kayıtlı klasörler tarama dışında kalır.
- iOS bookmark izni geçersizleşirse log bunu bildirir; ilgili klasörü listeden çıkarıp yeniden seçmek gerekir. Klasörü listeden çıkarmak sadece uygulama içindeki kaydı siler.
- Yalnızca iOS'un Dosyalar seçicisiyle kullanıcının erişim verdiği alanlar taranır. Korunan üçüncü taraf uygulama alanları otomatik listelenmez. Kullanıcı bir Documents klasörünü önbellek olarak etiketlese bile içeriğin gerçekten önbellek olduğu varsayılmaz.

## Temizlik
- Yeni Kendi önbelleğini temizle düğmesi, sadece V4.2'nin kendi standart Caches ve tmp klasörlerindeki seçili kategorilere ait normal dosyaları önizler. Onay olmadan silme yapmaz. Dosyanın boyutu veya değişiklik tarihi değişmişse atlar. Sembolik bağlantılar ve klasörlerin kendisi silinmez.
- Kullanıcı tarafından seçilmiş klasörlerden, Documents'tan, başka uygulamaların verilerinden veya sistem alanlarından hiçbir dosya silinmez. Bu nedenle V4.1 raporunda Chrome etiketiyle görülen Documents klasörü temizleme kapsamı değildir.
- Tarama ve tamamlanan temizlik işlemleri ayrı, güncel tarihli TXT loglar oluşturur. Rapor boyutları mantıksal dosya boyutudur; fiziksel boş alan artışı farklı olabilir.
- Tamamlanamayan temizlik önizlemeleri silme işlemine dönüşmez.

## Derleme (önceki GitHub reposu)
ZIP'i çıkart, V4Diagnostic ve V4Diagnostic.xcodeproj klasörlerini repo kökünde güncelle. Önceki uygulama ikonu korunmuştur. .github/workflows/build-ipa.yml dosyasını da güncellersen Actions'ta Build V4.2 Tanilama IPA görünür. Önceki workflow da aynı scheme ve ürünü derleyebilir; yalnızca artifact adı önceki V4/V4.1 adıyla kalır.
Actions → workflow → Run workflow → main → Run workflow. Başarılı derlemenin Artifacts bölümündeki ZIP'i indir ve IPA'yı çıkar.

Xcode minimum hedef 15.0, arm64; paket imzasızdır. Yeni Swift kodu bu ortamda Xcode ile derlenmemiş veya cihazda denenmemiştir. İlk CI çalıştırması ve iPhone üzerinde küçük bir pilot tarama/temizlik doğrulaması gereklidir.
