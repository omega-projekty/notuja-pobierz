# Notuja w Google Play, lista kroków

## 1. Konto (robi właściciel firmy)
- play.google.com/console, konto typu Organizacja na OMEGA POWER Sp. z o.o., opłata 25 USD jednorazowo.
- Potrzebny numer D-U-N-S firmy (bezpłatny, wniosek przez stronę Google albo dnb.com, zwykle kilka dni).
- Konto firmowe nie wymaga testu zamkniętego z 12 testerami przez 14 dni (to dotyczy tylko nowych kont prywatnych).

## 2. Plik
- Build: tag v0.2.3 albo ręczne uruchomienie workflow „Zbuduj aplikacje Notuja”.
- W Actions, w artefaktach builda, plik `notuja-google-play-aab` (app-release.aab). Do sklepu idzie AAB, nie APK.
- Podpisywanie przez Google Play (Play App Signing) włączyć. Nasz klucz z Pulpit\Klucze zostaje kluczem przesyłania.

## 3. Dane aplikacji
- Nazwa pakietu: pl.notuja.app
- Kategoria: Edukacja
- Kontakt: kontakt@notuja.pl, strona https://notuja.pl
- Polityka prywatności: https://notuja.pl/prywatnosc
- Usuwanie konta: w aplikacji Profil, w sieci https://notuja.pl/prywatnosc (sekcja o usunięciu konta)
- Grupa docelowa: 18+ (studenci i firmy). Nie zaznaczać dzieci, wtedy nie obowiązują zasady Families.
- Reklamy: nie
- Ocena treści (kwestionariusz IARC): narzędzie edukacyjne, brak przemocy, hazardu i treści dla dorosłych; użytkownicy nie rozmawiają ze sobą.

## 4. Bezpieczeństwo danych (Data safety)
- Zbierane: adres e-mail i imię (konto), nagrania audio i pliki (funkcja aplikacji), treści tworzone przez użytkownika, identyfikatory i dane o użyciu aplikacji (analityka własna).
- Szyfrowanie w transmisji: tak. Usunięcie danych na prośbę: tak.
- Udostępnianie stronom trzecim: nie (dostawcy usług przetwarzający dane w naszym imieniu się nie liczą).

## 5. Uprawnienia wymagające deklaracji
- FOREGROUND_SERVICE_MICROPHONE: deklaracja usługi na pierwszym planie, typ „microphone”, opis: nagrywanie wykładu przy wygaszonym ekranie. Google prosi o krótki film z telefonu pokazujący nagrywanie z powiadomieniem.
- RECORD_AUDIO: uzasadnienie w opisie sklepu (nagrywanie wykładów).

## 6. Płatności, do rozstrzygnięcia przed wysłaniem
Aplikacja w sklepie, która sprzedaje subskrypcję cyfrową, musi korzystać z płatności Google Play (prowizja 15% przy subskrypcjach) albo z programu alternatywnych płatności w EOG. Płatność Stripe wewnątrz aplikacji ze sklepu jest niedozwolona.
Najprostsze wyjście: w aplikacji z Google Play (rozpoznawana po NotujaAndroid w user agent) ukryć cennik i przyciski zakupu. Użytkownik korzysta z planu, który kupił na notuja.pl. To wymaga zmiany w repo Notui.

## 7. Grafiki
- Ikona 512×512 PNG
- Grafika funkcji 1024×500
- Co najmniej 4 zrzuty z telefonu (zalecane 1080×1920 lub większe), najlepiej z podpisami: nagrywanie, notatki z minutą, fiszki, quiz.
