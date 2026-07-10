# Recorduck

Recorduck to lokalny nagrywacz rozmow dla macOS. Aplikacja dziala w menu bar,
przechwytuje mikrofon oraz dzwiek wybranej aplikacji konferencyjnej i zapisuje
material lokalnie, bez korzystania z natywnych funkcji nagrywania Google Meet,
Teams ani Zoom.

Projekt jest w fazie MVP. Nazwa produktu to Recorduck, ale czesc targetow i
modulow w kodzie nadal uzywa historycznego prefiksu `Nagrywacz*`.

## Co robi aplikacja

- nagrywa glos uzytkownika z mikrofonu;
- przechwytuje dzwiek z wybranej aplikacji, np. Google Chrome z rozmowa Meet;
- rozdziela sciezke mikrofonu i sciezke zdalnych rozmowcow;
- zapisuje robocze segmenty audio lokalnie w Application Support;
- przygotowuje dane do lokalnego przetwarzania/transkrypcji;
- dziala jako aplikacja menu bar, bez okna w Docku;
- pozwala wybrac folder docelowy transkrypcji w `Ustawienia...`;
- udostepnia deep linki `recorduck://start-meet` i `recorduck://stop`;
- zachowuje kompatybilny alias `nagrywacz://` dla starszych linkow.

Docelowy eksport sesji obejmuje:

- `nagranie.m4a`;
- `transkrypcja.md`;
- `metadata.json`.

## Jak dziala Recorduck

1. Uzytkownik uruchamia Recorduck z menu bar.
2. Aplikacja prosi macOS o uprawnienia do mikrofonu i przechwytywania dzwieku
   systemowego.
3. Recorduck wykrywa aktywne zrodla audio i grupuje procesy nalezace do
   aplikacji konferencyjnej.
4. Mikrofon jest przechwytywany przez `AVAudioEngine`.
5. Dzwiek rozmowcow jest przechwytywany przez prywatny Core Audio Process Tap.
6. Obie sciezki trafiaja do osobnych ring bufferow i segmentow CAF.
7. Dane sesji, dziennik i segmenty sa zapisywane lokalnie pod:
   `~/Library/Application Support/Recorduck/`.
8. Folder docelowy transkrypcji mozna zmienic w `Ustawienia...`; wybor jest
   zapisywany jako security-scoped bookmark.
9. Po zakonczeniu nagrania sesja moze zostac przekazana do lokalnego workera
   transkrypcji.

Przegladarka ani aplikacja konferencyjna nie dostaje platformowego zdarzenia
„recording”, bo Recorduck nie uzywa ich wbudowanych funkcji nagrywania. macOS
nadal pokazuje systemowe zgody dla mikrofonu i audio capture.

Start nagrywania wymaga aktywnego zrodla audio po stronie aplikacji
konferencyjnej lub przegladarki. Test „na sucho”, bez Meet/Chrome/Teams/Zoom z
odtwarzanym dzwiekiem, nie tworzy sesji ani plikow nagrania; aplikacja pokazuje
wtedy komunikat, ze nagrywanie nie zostalo rozpoczęte.

## Google Meet launcher

Repo zawiera lokalne rozszerzenie Chrome:

`ChromeExtension/MeetRecorduck`

Po zaladowaniu rozszerzenia na `https://meet.google.com/*` pojawia sie przycisk
`Start Recorduck`. Klikniecie otwiera:

```text
recorduck://start-meet
```

Recorduck probuje wtedy uruchomic nagrywanie z preferowanym zrodlem
Google Chrome/Meet i przez krotki czas czeka na aktywne audio, zeby mozna bylo
uzbroic nagrywanie juz z lobby Meet.

## Identyfikacja wizualna

Recorduck uzywa dedykowanych assetow graficznych:

- `Recorduck.icns` jako ikona aplikacji;
- `RecorduckMenuBar-Template` jako natywna template icon w menu bar;
- `RecorduckMascot` w oknie ustawien.

Zrodla assetow znajduja sie w `NagrywaczApp/Resources/`.

## Prywatnosc

- nagrania i metadane sa zapisywane lokalnie;
- MVP nie wymaga bazy danych ani chmury;
- modele transkrypcji sa projektowane jako lokalne;
- dziennik sesji redaguje wolny tekst, zeby nie utrwalac tresci rozmowy;
- aplikacja nie probuje omijac zabezpieczen macOS ani TCC.

## Wymagania

- macOS 14.2+;
- Apple Silicon (`arm64`);
- Xcode z toolchainem Swift 6;
- XcodeGen;
- uprawnienia macOS do mikrofonu i przechwytywania dzwieku systemowego.

## Uruchomienie lokalnego builda

Gotowa lokalna paczka testowa moze byc uruchomiona poleceniem:

```bash
open /Users/jakubjeziorny/Applications/Recorduck.app
```

Aplikacja pojawia sie w menu bar, nie w Docku.

Po zmianie bundle ID na `pl.jakubjeziorny.Recorduck` macOS moze ponownie
poprosic o uprawnienia.

## Build z repozytorium

Wygeneruj projekt Xcode:

```bash
xcodegen generate --spec project.yml --project . --project-root .
```

Zbuduj aplikacje Debug:

```bash
xcodebuild \
  -project Nagrywacz.xcodeproj \
  -scheme Debug \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

## Testy

Szybki lane unit/contract:

```bash
bash scripts/test-fast
```

Aktualny zweryfikowany wynik:

```text
Fast passed (118 tests)
Integration passed (15 tests)
ML passed (1 tests)
Ran 8 tests ... OK
```

Smoke aplikacji:

```bash
bash scripts/smoke-app-target.sh
```

## Struktura repozytorium

- `NagrywaczApp/` - aplikacja menu bar i kontrolery uruchomieniowe;
- `NagrywaczCore/` - modele domenowe, storage, deep linki i koordynacja;
- `NagrywaczAudio/` - kontrakty audio, timeline i ring buffery;
- `NagrywaczAudioHAL/` - integracja Core Audio Process Tap i segment writer;
- `Shared/` - wspolne kontrakty XPC;
- `TranscriptionWorker/` - worker XPC dla przetwarzania/transkrypcji;
- `ChromeExtension/MeetRecorduck/` - rozszerzenie Chrome dla Google Meet;
- `Tests/` - testy unit, integration, ML i hardware;
- `TestPlans/` - plany testow Xcode;
- `scripts/` - smoke testy, lane'y i narzedzia pomocnicze.

## Aktualne ograniczenia

- paczka testowa jest podpisana ad-hoc, nie Developer ID/notarized;
- pelna dystrybucja wymaga podpisu Developer ID i notarization;
- techniczne nazwy targetow `Nagrywacz*` nie zostaly jeszcze przemianowane;
- integration/ML/hardware lane'y wymagaja dodatkowych fixture'ow, modeli albo
  przygotowanego Maca z uprawnieniami audio;
- projekt byl rozwijany w katalogu Desktop synchronizowanym przez iCloud, co
  potrafi oznaczac pliki jako `dataless`; dla stabilnych buildow warto trzymac
  repo poza iCloud Drive.

## Dalsza dokumentacja

- [`ARCHITECTURE.md`](ARCHITECTURE.md) - decyzje techniczne i architektura;
- [`TODO.md`](TODO.md) - wykonawcza lista etapow MVP;
- [`CHANGELOG.md`](CHANGELOG.md) - historia zmian i wyniki walidacji;
- [`ChromeExtension/MeetRecorduck/README.md`](ChromeExtension/MeetRecorduck/README.md)
  - instrukcja rozszerzenia Meet.
