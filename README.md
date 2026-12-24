# V4.1 Tanılama — iOS 15

V4'ün çalışan salt okunur tarama mantığının geliştirilmiş sürümü.

## Yenilikler

- Depolama veri birimi göstergesi
- Önbellek, geçici dosyalar, günlük dosyaları ve diğer seçilen klasörler kategorileri
- Kullanıcının Dosyalar seçicisi üzerinden erişim verdiği klasörleri isim ve kategori ile ekleme
- Birden fazla seçili klasörü aynı taramada işleme ve kullanıcı tarafından girilmiş uygulama adına göre özetleme
- Güncel tarih/saatli TXT raporu, hata ayrıntıları ve paylaşma
- Mavi zemin üzerinde özgün süpürge uygulama ikonu

Uygulamanın kendi Caches/tmp klasörleri taranabilir. Diğer uygulamalar için yalnızca Dosyalar seçicisinden açıkça seçilebilen klasörler taranabilir. Örneğin bir uygulamadan dışa aktardığın cache klasörüne uygulama adı ve kategori vererek ekleyebilirsin. Otomatik olarak yüklü uygulamalar listelenmez ve uygulamaların korumalı özel alanlarına erişilmez. Kategori ve uygulama adları birer kullanıcı etiketi; klasörün gerçekten tümüyle önbellek olduğu iddia edilmez. Seçimler yalnızca açık oturum boyunca saklanır. Listeden çıkarma sadece seçimi kaldırır, dosyaya dokunmaz.

Sembolik bağlantıları atlar. Her kök için 100.000 öğe ve en fazla 500 ayrıntılı hata kaydı sınırı vardır. Seçilen klasörlerin aynı veya iç içe standart dosya yolu olup olmadığı kontrol edilir; farklı dosya sağlayıcı takma adları üzerinden aynı içerik yeniden sayılabilir. Ölçüm mantıksal dosya boyutudur, garanti edilen boşaltılabilir alan değildir. Dosya içeriğini okumaz ve hiçbir dosya silmez. TXT raporu kendi Documents alanında oluşturulur.

## Önceki GitHub reposunda güncelleme

ZIP'i aç. İçeriğindeki V4Diagnostic ve V4Diagnostic.xcodeproj klasörlerini repo köküne yükle; mevcut dosyaları güncelle. Yeni Assets.xcassets klasörünün ve içindeki bütün PNG/JSON dosyalarının yüklendiğini kontrol et. README.md ve .github/workflows/build-ipa.yml dosyalarını da güncelleyebilirsin. Web yükleme .github klasörünü atlıyorsa mevcut workflow dosyası da çalışır; sadece artifact adı eski V4 adıyla kalır.

Actions → Build V4.1 Tanilama IPA (veya mevcut Build V4 Tanilama IPA) → Run workflow → main → Run workflow. Başarılı işin Artifacts bölümünden ZIP'i indir ve içindeki IPA'yı çıkar.

Proje önceki V4 ile aynı scheme, ürün ve bundle identifier değerlerini kullanır. Versiyon 4.1, build 2, minimum iOS 15.0. Derleme macos-15 üzerinde arm64 için yapılır; IPA imzasızdır. Meşru bir iOS imzalama/kurulum yolu kullan. Bu ortamda yeni SwiftUI kaynakları Xcode ile derlenememiştir; ilk CI çalıştırması derleme doğrulamasıdır.
