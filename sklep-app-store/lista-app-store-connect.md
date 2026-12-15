# Notuja w App Store (iPhone) i Mac App Store, lista kroków

Jedna aplikacja w App Store Connect z dwiema platformami, iOS i macOS. Obie mają ten sam identyfikator pl.notuja.app, więc to jeden zakup i jedna strona w sklepie. Wersja na Maca to ten sam projekt zbudowany jako Mac Catalyst.

Budujemy w GitHub Actions na maszynie z macOS (repo notuja-pobierz, plik .github/workflows/ios.yml). Mac ani Xcode na komputerze nie są potrzebne.

Konto deweloperskie jest na osobę prywatną. W sklepie jako sprzedawca pokaże się imię i nazwisko właściciela konta, a nie nazwa firmy. Zmiana na firmę później wymaga numeru D-U-N-S i przeniesienia konta.

## 1. Apple Developer Program

1. Zapisz się na developer.apple.com/programs jako osoba prywatna (Individual) i opłać 99 USD rocznie.
2. Poczekaj na mail z potwierdzeniem. Zwykle trwa to od kilku godzin do dwóch dni.
3. Na developer.apple.com/account w sekcji Membership details zapisz Team ID (10 znaków, litery i cyfry). To będzie sekret APPLE_TEAM_ID.

## 2. Identyfikator aplikacji

1. developer.apple.com/account → Certificates, Identifiers and Profiles → Identifiers → przycisk plus.
2. Wybierz App IDs, potem App.
3. Description wpisz Notuja. Bundle ID wybierz Explicit i wpisz pl.notuja.app.
4. Na liście możliwości niczego nie zaznaczaj. Aplikacja nie używa powiadomień push, iCloud ani logowania przez Apple.
5. Zapisz. Certyfikatów i profili nie twórz ręcznie, zrobi je Xcode w GitHub Actions przez klucz API.

## 3. Rekord aplikacji w App Store Connect

1. appstoreconnect.apple.com → Aplikacje → przycisk plus → Nowa aplikacja.
2. Platformy zaznacz iOS i macOS.
3. Nazwa wpisz Notuja: notatki AI z wykładów. Jeśli nazwa jest zajęta, użyj Notuja notatki z wykładów.
4. Język główny wybierz polski.
5. Identyfikator pakietu wybierz pl.notuja.app.
6. SKU wpisz notuja-apple.
7. Dostęp użytkowników zostaw pełny.

## 4. Klucz API i cztery sekrety w GitHub

1. App Store Connect → Użytkownicy i dostęp → Integracje → App Store Connect API → Klucze zespołu.
2. Jeśli to pierwszy klucz, kliknij prośbę o dostęp do API i zaakceptuj warunki.
3. Wygeneruj klucz o nazwie GitHub Notuja z rolą Admin. Rola Admin jest potrzebna, bo Xcode sam tworzy certyfikat dystrybucji i profile.
4. Pobierz plik AuthKey_XXXXXXXXXX.p8. Apple pozwala pobrać go tylko raz. Zapisz go w Pulpit\Klucze.
5. Zapisz Key ID (obok klucza) i Issuer ID (nad listą kluczy).
6. GitHub → repo omega-projekty/notuja-pobierz → Settings → Secrets and variables → Actions → New repository secret. Dodaj cztery sekrety.

| Sekret | Skąd |
| --- | --- |
| ASC_KEY_ID | Key ID klucza z punktu 5 |
| ASC_ISSUER_ID | Issuer ID z punktu 5 |
| ASC_KEY_P8 | cała zawartość pliku .p8 otwartego w Notatniku, razem z liniami BEGIN PRIVATE KEY i END PRIVATE KEY |
| APPLE_TEAM_ID | Team ID z kroku 1 |

Bez tych sekretów workflow buduje tylko wersje bez podpisu, do sprawdzenia, że projekt się kompiluje.

## 5. Pierwszy build do TestFlight

1. Dopóki plik ios.yml jest tylko w gałęzi claude/ios, build startuje sam po każdym wypchnięciu zmian do tej gałęzi. Po scaleniu do main uruchamiasz go ręcznie w GitHub → Actions → iPhone i Mac (Notuja) → Run workflow i podajesz wersję, np. 1.0.0.
2. Workflow wysyła dwa buildy, na iPhone'a i na Maca. Numer buildu to numer uruchomienia workflow, więc każdy kolejny jest wyższy.
3. Po 10 do 30 minutach buildy są w App Store Connect → TestFlight. Pierwszy build iOS pyta o szyfrowanie tylko wtedy, gdy brakuje wpisu w Info.plist. U nas wpis jest, odpowiedź to brak niestandardowego szyfrowania.
4. W TestFlight dodaj siebie do testerów wewnętrznych. Na iPhonie zainstaluj aplikację TestFlight z App Store i zainstaluj z niej Notuję. Na Macu tak samo, TestFlight jest też w Mac App Store.

## 6. Co sprawdzić w TestFlight przed wysłaniem do recenzji

1. Przy pierwszym nagraniu pojawia się zgoda na mikrofon z tekstem „Notuja nagrywa wykład, żeby zrobić z niego notatki.”
2. Nagraj co najmniej 30 minut. W trakcie zablokuj iPhone'a i przełącz się do innej aplikacji. Po powrocie sprawdź, czy nagranie ma całą długość. To najważniejszy test. Jeśli nagranie urywa się w tle, przed recenzją usuwamy z aplikacji tryb dźwięku w tle, bo Apple odrzuca aplikacje, które deklarują tło i go nie używają.
3. Ekran nie gaśnie sam w trakcie nagrania.
4. Wgranie pliku audio, zdjęcie tablicy aparatem, wybór zdjęcia z galerii.
5. Nigdzie nie ma cennika, planów do kupienia, przycisku doładowania punktów ani odsyłania do zakupu na notuja.pl.
6. Na ekranie logowania nie ma przycisku Google, jest tylko e-mail.
7. Strona Pobierz w aplikacji nie pokazuje Androida ani Google Play.
8. W trybie samolotowym pojawia się ekran Brak połączenia z przyciskiem Spróbuj ponownie.
9. Na Macu okno da się zmniejszać i powiększać, nagrywanie mikrofonem działa, wybór pliku do wgrania działa.

## 7. Informacje o aplikacji (wspólne dla iOS i macOS)

1. Kategoria główna Edukacja, dodatkowa Produktywność.
2. Adres polityki prywatności https://notuja.pl/prywatnosc
3. Adres pomocy https://notuja.pl
4. Prawa do treści. Aplikacja nie zawiera cudzych treści, na które trzeba mieć licencję.

## 8. Prywatność (etykiety danych)

App Store Connect → Prywatność aplikacji → Rozpocznij. Śledzenie zaznacz Nie, bo aplikacja nie śledzi użytkowników między aplikacjami ani stronami innych firm i nie ma reklam. Przed zapisaniem upewnij się, że strona otwarta w aplikacji nie ładuje pikseli reklamowych Meta, Google Ads ani TikTok. Gdyby ładowała, trzeba zmienić odpowiedź i dodać zgodę ATT.

Zbierane dane, dla każdego wybierz powiązane z tożsamością użytkownika, cel Funkcjonalność aplikacji, bez śledzenia.

| Kategoria Apple | Rodzaj | Dlaczego |
| --- | --- | --- |
| Treści użytkownika | Dane audio | nagrania wykładów i spotkań do transkrypcji |
| Treści użytkownika | Zdjęcia lub filmy | zdjęcia tablicy i notatek, wgrane wideo |
| Treści użytkownika | Inne treści użytkownika | notatki, fiszki, wgrane dokumenty |
| Dane kontaktowe | Adres e-mail | konto i logowanie |
| Dane kontaktowe | Imię i nazwisko | imię w profilu |
| Identyfikatory | Identyfikator użytkownika | konto w Notui |
| Dane o użyciu | Interakcje z produktem | własna analityka Notui, dodatkowo cel Analityka |

Danych płatniczych w aplikacji nie zbieramy, bo zakupów w niej nie ma.

## 9. Kategoria wiekowa

Wypełnij ankietę. Na wszystkie pytania o przemoc, treści dla dorosłych, hazard i podobne odpowiedz Brak. Nieograniczony dostęp do internetu odpowiedz Nie, bo aplikacja otwiera tylko notuja.pl, a inne linki otwiera w Safari. Treści generowane przez innych użytkowników odpowiedz Nie, bo materiały widzi tylko ich właściciel. Wynik powinien wynosić 4+.

## 10. Zgodność eksportowa

Aplikacja używa tylko standardowego HTTPS. W Info.plist jest ITSAppUsesNonExemptEncryption ustawione na false, więc App Store Connect nie pyta o to przy kolejnych buildach. Gdyby jednak zapytał, odpowiedź to tylko szyfrowanie zwolnione z wymogów, standardowe HTTPS.

## 11. Cena i dostępność

Cena darmowa. Dostępność wszystkie kraje albo tylko Polska na start.

## 12. Strona w sklepie

1. Teksty z pliku opis-sklepu.md, osobno dla polskiego i angielskiego. Dla macOS wklej te same teksty w zakładce macOS.
2. Zrzuty z iPhone'a 6,9 cala, rozmiar 1320 x 2868 albo 1290 x 2796, od 3 do 10 sztuk.
3. Zrzuty z Maca w proporcji 16 do 10, np. 2880 x 1800 albo 1440 x 900, od 1 do 10 sztuk.
4. Na zrzutach nie może być cen, Androida ani przycisków zakupu.

## 13. Notatki dla recenzenta (App Review Information)

1. Dane logowania. Użytkownik qa@notuja.pl, hasło w menedżerze haseł. Konto musi mieć kilka gotowych materiałów, żeby recenzent zobaczył notatki, fiszki i quiz bez czekania.
2. Kontakt. Imię, nazwisko, telefon i e-mail właściciela konta deweloperskiego.
3. Tekst notatki do wklejenia (po angielsku, recenzenci czytają po angielsku)

```
Notuja is a study app for Polish students. It records lectures with the microphone and turns them into a transcript, notes, flashcards and quizzes.

Test account is provided above. To test the main feature, tap Nagraj (Record), allow the microphone and speak for a minute, then stop. The notes appear a few minutes later. Ready made examples are already in the test account library.

Native features: microphone recording that continues when the app is in the background or the phone is locked (UIBackgroundModes audio, used only while a recording is running), the screen is kept awake during recording, camera and photo picker to turn photos of a whiteboard or notebook into text, file import, an offline screen, haptic feedback when recording starts and stops.

The app has no in app purchases and no links to buy anything. Accounts can be deleted in the app under Profil, Usuń konto.

The same build runs on Mac (Mac Catalyst), with the microphone and user selected files in the App Sandbox.
```

## 14. Wysłanie do recenzji

1. W wersji iOS wybierz build z TestFlight, uzupełnij pola i kliknij Dodaj do recenzji.
2. To samo w wersji macOS, z buildem na Maca.
3. Recenzja trwa zwykle od jednego do trzech dni. Odpowiedź przychodzi mailem i w Centrum rozwiązań w App Store Connect.

## Najczęstsze powody odrzucenia i co z nimi zrobić

1. Zasada 4.2, aplikacja jest tylko opakowaniem strony. Odpowiadamy, że nagrywanie działa w tle i przy zablokowanym ekranie, ekran nie gaśnie w trakcie wykładu, jest aparat i import plików. Jeśli to nie wystarczy, następny krok to powiadomienia o gotowych notatkach i udostępnianie pliku audio do Notui z innych aplikacji.
2. Zasada 2.5.4, tryb dźwięku w tle bez potrzeby. Dlatego test z punktu 6.2 jest obowiązkowy.
3. Zasada 3.1.1, zakupy poza App Store. W aplikacji cennik jest ukryty dzięki dopiskowi NotujaIOS i NotujaMac w przeglądarce aplikacji. Ta zmiana jest w gałęzi claude/ios-sklep repo Notuja i musi być opublikowana na notuja.pl przed wysłaniem do recenzji.
4. Zasada 4.8, logowanie przez Apple. W aplikacjach Apple nie ma logowania Google, więc logowanie przez Apple nie jest wymagane. Kto założył konto przez Google, loguje się w aplikacji e-mailem po ustawieniu hasła opcją Nie pamiętasz hasła na ekranie logowania.
5. Zasada 5.1.1, usuwanie konta. Jest w Profilu, opcja Usuń konto.
