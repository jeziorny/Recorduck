# Recorduck — wykonawcza lista implementacji

Źródło architektury: [`ARCHITECTURE.md`](ARCHITECTURE.md)  
Platforma: macOS 14.2+, Apple Silicon (`arm64`)  
Bundle ID: `pl.jakubjeziorny.Recorduck`  
Język: Swift 6  
Nazwa produktu: `Recorduck.app`; część targetów i modułów źródłowych nadal
nazywa się `Nagrywacz*` do osobnej migracji technicznej.

## Zasady pracy

- Zadania wykonujemy w kolejności etapów. Gate etapu musi przejść przed rozpoczęciem następnego.
- Każde zadanie kończy się kodem, testem lub mierzalnym artefaktem.
- Nie dodajemy funkcji spoza MVP przed zamknięciem etapu 7.
- Proces główny aplikacji nigdy nie ładuje modeli ML.
- Callback real-time nie wykonuje I/O, logowania, alokacji zależnych od bufora ani Swift Concurrency.
- Nagrywanie zawsze ma wyższy priorytet niż transkrypcja.
- Nie wykonujemy automatycznych commitów.

### Statusy

- `[ ]` — nie rozpoczęto
- `[x]` — ukończono i spełniono kryterium
- `BLOCKED:` — zadanie zablokowane; opisać konkretną przyczynę pod zadaniem

## Rygorystyczny kontrakt Test-Driven Development

Poniższe zasady obowiązują każde zadanie zmieniające zachowanie. Testy nie są osobnym etapem wykonywanym po implementacji.

### Cykl RED–GREEN–REFACTOR

1. **RED:** przed kodem produkcyjnym dodać najmniejszy test opisujący nowe zachowanie.
2. Uruchomić test i potwierdzić, że nie przechodzi z właściwego powodu. Błąd kompilacji niezwiązany z brakującym API nie jest poprawnym RED.
3. **GREEN:** napisać minimalny kod wystarczający do przejścia nowego testu.
4. Uruchomić najpierw nowy test, następnie cały fast lane.
5. **REFACTOR:** usunąć duplikację i poprawić strukturę bez zmiany zachowania.
6. Uruchomić pełny lane właściwy dla zmienionego subsystemu.

Naprawa błędu zawsze zaczyna się od testu reprodukującego regresję. Test musi zawodzić przed poprawką i pozostać w zestawie po naprawie.

### Wyjątek dla spike’a i sprzętu

Kod eksploracyjny dotykający Core Audio, TCC lub fizycznego sprzętu może powstać przed pełnym testem jednostkowym wyłącznie w Etapie 1. Nadal wymagane są:

- automatyczny harness zapisujący wejście, wynik i metryki;
- powtarzalny scenariusz manualny;
- test charakterystyki zamrażający potwierdzone zachowanie przed przeniesieniem kodu do MVP;
- usunięcie albo przepisanie kodu spike’a przed zamknięciem Gate 3.

Wyjątek nie obejmuje maszyn stanów, storage, kolejek, parsowania, timeline, ring buffera, eksportu ani kontraktów XPC — te elementy powstają bezwzględnie test-first.

### Warstwy testów

| Warstwa | Narzędzie | Zakres | Kiedy uruchamiana |
|---|---|---|---|
| Unit | Swift Testing | domena, maszyny stanów, kolejka, timeline, ring buffer, merge, formatowanie | każda iteracja GREEN |
| Contract | Swift Testing/XCTest | każda implementacja protokołu wobec wspólnego zestawu zachowań | po zmianie adaptera |
| Integration | XCTest | filesystem, AVFoundation, XPC, model cache, export | przed gate’em etapu |
| Hardware | XCTest/manual harness | Core Audio HAL, TCC, mikrofony, Chrome/Teams/Zoom | lokalnie na oznaczonym Macu |
| Performance | XCTest Metrics, Instruments, `os_signpost` | CPU, RSS, energia, RTF, dropped buffers | Gate 1, 3, 4 i 7 |
| Acceptance | manualna macierz | pełne przepływy użytkownika i dystrybucja | Gate 6 i 7 |

### Lane’y testowe

- **Fast lane:** wszystkie deterministyczne unit i contract tests; bez sieci, TCC, modeli i fizycznych urządzeń; cel czasu `< 60 s`.
- **Integration lane:** filesystem, XPC, AVFoundation na fixture’ach, export i fault injection; cel czasu `< 10 min`.
- **ML lane:** przypięte modele i lokalne fixture’y; nigdy nie pobiera modelu w trakcie testu.
- **Hardware lane:** wymaga jawnie przygotowanego Maca i uprawnień; nie jest częścią zwykłego CI.
- **Release lane:** fast + integration + ML + macierz manualna + performance + signing/notarization.

Żaden lane nie może maskować porażki automatycznym retry. Flaky test jest defektem: należy go naprawić, izolować z opisanym blockerem albo cofnąć zmianę.

### Determinizm i test doubles

- Czas, UUID, filesystem, wolne miejsce, sieć, uprawnienia, lista procesów, urządzenia audio i worker muszą być wstrzykiwane przez protokoły.
- Testy nie używają `sleep`; czekają na zdarzenie, zegar testowy albo kontrolowany scheduler.
- Testy nie zależą od kolejności wykonania i nie współdzielą mutowalnego globalnego stanu.
- Losowość używa jawnego seed zapisywanego w komunikacie błędu.
- Unit tests nie zapisują do prawdziwego Application Support; używają izolowanego katalogu tymczasowego.
- Testy sieci korzystają z `URLProtocol` stub albo lokalnego fixture servera.
- Testy audio korzystają z wersjonowanych fixture’ów PCM/CAF o znanej długości, poziomach i timestampach.
- Markdown i JSON są weryfikowane przez czytelne golden files; ich aktualizacja wymaga świadomego review różnicy.

### Obowiązkowe testy krytycznych obszarów

- **Maszyny stanów:** 100% legalnych i nielegalnych przejść.
- **Ring buffer:** wrap-around, full/empty, overrun, underrun, kolejność i współbieżność producer/consumer.
- **Timeline/DSP:** różne sample rate, luki, dryf, konwersja mono i zgodność czasu trwania.
- **Storage:** atomowy zapis, crash points, uszkodzony ostatni segment, brak miejsca, symlink/path traversal.
- **XPC:** nieznana wersja, malformed payload, cancel, crash workera, timeout i ponowienie.
- **ModelManager:** resume, hash/revision mismatch, brak miejsca, przerwana aktywacja i praca offline.
- **ASR/diarization:** przypięte fixture’y, stabilny format segmentów i tolerancja jakości zdefiniowana w benchmarku.
- **Eksport:** clipping, długość M4A, kolizje nazw, `.partial`, atomic rename i kompletność zestawu.
- **Prywatność:** sentinel zawierający treść rozmowy nie może trafić do loggera, journalu ani metadata.

### Pokrycie i Definition of Done

- `Shared`, `NagrywaczCore`, storage, kolejka, composer i export: minimum 90% line coverage.
- Maszyny stanów, walidacja ścieżek i operacje atomowe: 100% jawnie zdefiniowanej macierzy przypadków. `xccov` mierzy dodatkowo line/function coverage, ale nie zastępuje macierzy przejść i failure paths.
- Kod adapterów Apple/ML nie jest oceniany samym procentem; wymagane są contract tests, integration tests i pomiary.
- Spadek pokrycia poniżej progu blokuje gate. Podnoszenie pokrycia testami bez asercji jest niedozwolone.
- Zabronione są testy `.skip`, `.disabled`, `XCTSkip` i focused tests bez wpisu `BLOCKED:` zawierającego przyczynę oraz warunek usunięcia blokady.

Zadanie produkcyjne można oznaczyć `[x]` dopiero, gdy:

1. istnieje test, który wcześniej był RED;
2. nowy test oraz właściwy lane są GREEN;
3. nie ma nowych ostrzeżeń kompilatora, Thread Sanitizera ani Address Sanitizera;
4. testy pokrywają success, boundary i istotny failure path;
5. fixture’y i golden files nie zawierają prywatnych nagrań;
6. kryterium „Ukończone, gdy” z zadania jest spełnione.

---

## Etap 0 — fundament projektu

### F0.1 — narzędzia deweloperskie

- [x] Zainstalować XcodeGen i potwierdzić dostępność komendy `xcodegen`.
  - Zależności: brak.
  - Rezultat: reprodukowalne generowanie projektu Xcode.
  - Ukończone, gdy: `xcodegen --version` kończy się kodem `0`.
  - Konfiguracja lokalna: `project.yml` wymusza `options.xcodeVersion: "15.4"`,
    żeby wygenerowany projekt miał stabilne metadane kompatybilne z Xcode 26.6
    i dawał się listować przez `xcodebuild -project Nagrywacz.xcodeproj -list`
    po rozwiązaniu paczek SPM.

### F0.2 — definicja projektu

- [x] Utworzyć `project.yml`.
  - Zależności: F0.1.
  - Rezultat: projekt `Nagrywacz` z deployment target `14.2`, Swift 6, architekturą `arm64` i bundle ID `pl.jakubjeziorny.Recorduck`.
  - Ukończone, gdy: dwukrotne `xcodegen generate` daje identyczny projekt bez ręcznych zmian.

- [x] Zdefiniować target aplikacji `NagrywaczApp`.
  - Zależności: F0.2.
  - Rezultat: aplikacja typu menu-bar bez ikony w Docku.
  - Ukończone, gdy: aplikacja uruchamia się i pokazuje pusty `NSStatusItem`.

- [x] Zdefiniować target `TranscriptionWorker` typu XPC Service.
  - Zależności: F0.2.
  - Rezultat: worker osadzony w bundle aplikacji.
  - Ukończone, gdy: aplikacja otwiera połączenie XPC i otrzymuje odpowiedź `ping`.

- [x] Zdefiniować moduły `Shared`, `NagrywaczCore` i `NagrywaczAudio`.
  - Zależności: F0.2.
  - Rezultat: rozdzielone kontrakty, domena i implementacja audio.
  - Ukończone, gdy: `Shared` i `NagrywaczCore` nie importują AppKit, Core Audio ani bibliotek ML.

- [x] Zdefiniować targety `NagrywaczTests` i `NagrywaczIntegrationTests`.
  - Zależności: F0.2.
  - Rezultat: testy logiki oraz oddzielne testy wymagające macOS/audio.
  - Ukończone, gdy: oba targety uruchamiają test smoke.

### F0.3 — infrastruktura TDD

- [x] Utworzyć moduł `TestingSupport` dostępny wyłącznie dla testów.
  - Zależności: F0.2.
  - Rezultat: kontrolowany zegar, deterministyczny UUID, in-memory/fault-injecting filesystem, stub sieci, fake permissions, fake audio source i fake worker.
  - Ukończone, gdy: każdy test double ma test własnego kontraktu i nie jest linkowany do aplikacji Release.

- [x] Utworzyć wersjonowany katalog fixture’ów i golden files.
  - Zależności: F0.2.
  - Rezultat: syntetyczne PCM/CAF, payloady XPC, manifesty sesji oraz oczekiwane Markdown/JSON.
  - Ukończone, gdy: fixture’y mają źródło/licencję, sumę kontrolną i nie zawierają prywatnych nagrań.

- [x] Skonfigurować osobne test plans dla fast, integration, ML i hardware lane.
  - Zależności: F0.2.
  - Rezultat: jawne włączanie testów bez warunkowych `skip` w kodzie.
  - Ukończone, gdy: każdy lane uruchamia wyłącznie przypisane testy i zapisuje `.xcresult`.

- [x] Włączyć code coverage dla fast i integration lane.
  - Zależności: F0.2.
  - Rezultat: raport `xccov` per target.
  - Ukończone, gdy: skrypt kończy się błędem po zejściu poniżej progów z kontraktu TDD.

- [x] Dodać skrypty `test-fast`, `test-integration`, `test-ml` i `test-all`.
  - Zależności: F0.3.
  - Rezultat: te same komendy lokalnie i w CI.
  - Ukończone, gdy: skrypty propagują kod błędu, zachowują `.xcresult` i nie modyfikują źródeł.

- [x] Skonfigurować osobne przebiegi z Thread Sanitizer i Address Sanitizer.
  - Zależności: F0.2.
  - Rezultat: wykrywanie race condition i błędów pamięci poza pomiarami performance.
  - Ukończone, gdy: minimalny test współbieżny przechodzi pod TSAN, a fixture audio pod ASAN.

- [ ] Skonfigurować macOS CI dla fast i integration lane.
  - Zależności: F0.3.
  - Rezultat: testy uruchamiane automatycznie po podłączeniu repozytorium zdalnego.
  - Ukończone, gdy: czysty runner generuje projekt, buduje go, uruchamia lane’y i publikuje `.xcresult` oraz coverage.
  - BLOCKED: workflow jest gotowy i zweryfikowany lokalnie; repozytorium nie ma `git remote`, więc brakuje przebiegu na GitHub-hosted runnerze.

### F0.4 — konfiguracja bezpieczeństwa i buildów

- [x] Dodać `NSMicrophoneUsageDescription` i `NSAudioCaptureUsageDescription`.
  - Zależności: F0.2.
  - Rezultat: poprawne systemowe dialogi uprawnień w języku polskim i angielskim.
  - Ukończone, gdy: brak klucza nie może przejść testu konfiguracji targetu.

- [x] Włączyć hardened runtime bez App Sandbox.
  - Zależności: F0.2.
  - Rezultat: konfiguracja zgodna z przyszłą dystrybucją Developer ID.
  - Ukończone, gdy: build Release ma aktywny hardened runtime i nie zawiera sandbox entitlement.

- [x] Dodać pakiet `argmax-oss-swift`, przypinając zatwierdzoną stabilną wersję.
  - Zależności: F0.2.
  - Rezultat: `WhisperKit` i `SpeakerKit` są linkowane wyłącznie do workera.
  - Ukończone, gdy: aplikacja główna nie linkuje TTSKit ani umbrella `ArgmaxOSS`.

- [x] Utworzyć współdzielone schematy Debug, Release i Tests.
  - Zależności: F0.2.
  - Rezultat: jednoznaczne komendy build/test.
  - Ukończone, gdy: Debug, Release i wszystkie testy przechodzą przez `xcodebuild`.

### Gate 0

- [x] `xcodegen generate` działa od czystego checkoutu.
- [x] Aplikacja menu-bar uruchamia się.
- [x] Worker XPC odpowiada na `ping`.
- [x] Debug i Release budują się bez ostrzeżeń projektu.
- [x] Testy smoke przechodzą.
- [x] Fast i integration lane są rozdzielone oraz zapisują `.xcresult`.
- [x] Coverage gate działa przez kontrolowany test negatywny.
- [x] TSAN i ASAN mają działające schematy.

---

## Etap 1 — spike techniczny

Spike ma rozstrzygnąć ryzyka. Kod może zostać później uporządkowany, ale pomiary i wnioski muszą być zachowane.

Każdy eksperyment sprzętowy rozpoczyna się od harnessu zapisującego oczekiwany wynik. Przed ponownym użyciem kodu spike’a w Etapie 3 powstaje test charakterystyki oraz kontrakt adaptera.

### S1.1 — odkrywanie źródeł audio

- [x] Zaimplementować enumerację `AudioHardwareProcess`.
  - Zależności: Gate 0.
  - Rezultat: lista procesów aktualnie podłączonych do HAL.
  - Ukończone, gdy: testowa aplikacja odtwarzająca audio pojawia się i znika bez restartu Nagrywacza.

- [x] Zaimplementować mapowanie PID na `NSRunningApplication`.
  - Zależności: S1.1.
  - Rezultat: bundle ID, nazwa i ikona logicznej aplikacji źródłowej.
  - Ukończone, gdy: Chrome, Teams i Zoom są identyfikowane po stabilnym bundle ID.

- [x] Grupować proces główny i helpery Chrome, Teams oraz Zoom.
  - Zależności: S1.1.
  - Rezultat: jeden logiczny `AudioSource` zawierający wszystkie właściwe `AudioObjectID`.
  - Ukończone, gdy: uruchomienie nowego helpera podczas calla nie przerywa listy źródeł.

- [x] Nasłuchiwać zmian przez właściwości Core Audio zamiast krótkiego pollingu.
  - Zależności: S1.1.
  - Rezultat: zdarzeniowe odświeżanie źródeł.
  - Ukończone, gdy: idle pozostaje poniżej budżetu CPU bez timera wysokiej częstotliwości.
  - Implementacja: listener
    `kAudioHardwarePropertyProcessObjectList` publikuje snapshot początkowy
    i odświeża enumerację wyłącznie po zdarzeniu HAL. Fast lane (64 testy)
    oraz hardware lane z pojawieniem i zniknięciem procesu `afplay`
    (4 testy) przechodzą.

### S1.2 — Core Audio Process Tap

- [x] Utworzyć prywatny `CATapDescription` dla wskazanej grupy procesów.
  - Zależności: S1.1.
  - Rezultat: prywatny, niemutujący tap z `CATapUnmuted`.
  - Ukończone, gdy: dźwięk źródła jest nadal słyszalny i jednocześnie dociera do callbacku.
  - Weryfikacja: podpisany `Recorduck.app` z hardened runtime, zbudowany przez
    Xcode na Apple Development, uruchomiony jako `ProcessTapSmokeHarness`
    zwrócił `success=true`, `privateTap=true`, `muteBehavior=unmuted` i
    niezerowe próbki z procesu `afplay`. `codesign --verify --deep --strict`
    przechodzi dla app bundle oraz osadzonego `TranscriptionWorker.xpc`.
    Powtarzalny smoke: `NAGRYWACZ_APP_PATH=<ścieżka do Recorduck.app> bash
    scripts/smoke-process-tap-app.sh`. Skrypt obsługuje też automatyczne
    wykrycie Apple Development, ręczne `NAGRYWACZ_CODE_SIGN_IDENTITY` /
    `NAGRYWACZ_DEVELOPMENT_TEAM` oraz fallback ad-hoc dla diagnostyki bez TCC.

- [x] Utworzyć i zniszczyć aggregate device zawierający tap.
  - Zależności: S1.2.
  - Rezultat: deterministyczny lifecycle zasobów HAL.
  - Ukończone, gdy: po 100 cyklach start/stop nie pozostają osierocone tapy ani urządzenia.
  - Weryfikacja: hardware lane wykonuje 100 rzeczywistych cykli na procesie
    `afplay`, a następnie czeka maksymalnie 10 s na asynchroniczną propagację
    destrukcji i porównuje `kAudioHardwarePropertyTapList` oraz
    `kAudioHardwarePropertyDevices` z baseline. Hardware lane: 4/4.

- [ ] Obsłużyć dynamiczną zmianę listy procesów należących do źródła.
  - Zależności: S1.1, S1.2.
  - Rezultat: aktualizacja tapu bez utraty całej sesji.
  - Ukończone, gdy: dołączenie helpera Chrome nie przerywa zapisu.
  - Stan: `PrivateProcessTapCapture.update` najpierw uruchamia zastępczy tap,
    a dopiero potem zwalnia poprzedni. Nieudane utworzenie zastępstwa
    pozostawia wcześniejszy tap aktywny; oba przebiegi mają testy RED→GREEN.
    `ProcessTapSmokeHarness` ma tryb `meet-chrome`, który grupuje aktywne
    procesy Chrome przez `AudioSourceGrouper`, trzyma monitor HAL aktywny
    podczas capture i wywołuje `PrivateProcessTapCapture.update` po zmianie
    listy `AudioObjectID`. Domyślny `scripts/smoke-meet-process-tap.sh`
    uruchamia izolowany profil Google Chrome z lokalną stroną WebAudio
    symulującą Meet i sprawdza niezerowe próbki z prywatnego Process Tap.
    Meet/Chrome smoke przeszedł
    2026-07-07 na podpisanym `Recorduck.app`; wynik:
    `TestResults/Smoke/20260707-meet-process-tap-result.json`
    (`success=true`, `mode=meet-chrome`, `application=chrome`,
    `nonZeroAudio=true`). Do zamknięcia pozostaje wymuszenie i potwierdzenie
    dynamicznej zmiany `AudioObjectID`; aktualny przebieg miał
    `sourceProcessCount=1` i `updateCount=0`.
  - Wariant dynamiczny jest teraz jawnie opcjonalny:
    `NAGRYWACZ_MEET_REQUIRE_DYNAMIC_UPDATE=1 bash
    scripts/smoke-meet-process-tap.sh`. Ten tryb uruchamia drugi niezależny
    profil Chrome już po starcie harnessa i wymaga `updateCount >= 1` oraz
    co najmniej dwóch `sourceObjectIDs`.
  - Ostatni realny wariant dynamiczny na Chrome 149 / Core Audio nie
    potwierdził nowego obiektu źródłowego: wynik
    `TestResults/Smoke/20260707-meet-process-tap-dynamic-result.json`
    zakończył się `success=false`, `sourceProcessCount=1`, `updateCount=0`
    i błędem braku niezerowego audio w wymaganym oknie. Wniosek roboczy:
    niezależny profil Chrome nie jest wystarczającym wymuszeniem nowego HAL
    `AudioObjectID` na tej konfiguracji.

### S1.3 — mikrofon i wspólna oś czasu

- [ ] Przechwycić mikrofon przez `AVAudioEngine.inputNode`.
  - Zależności: Gate 0.
  - Rezultat: próbki z wybranego urządzenia wraz z timestampami.
  - Ukończone, gdy: działają mikrofon wbudowany, AirPods i mikrofon USB.
  - Stan: produkcyjny adapter `AVAudioEngineMicrophoneCapture` jest za
    `MicrophoneCapturing`, zapisuje do prealokowanego `SPSCAudioRingBuffer`
    i ma unit testy start/duplicate start/failure/stop. Dodano
    `MicrophoneSmokeHarness` w aplikacji DEBUG oraz
    `scripts/smoke-microphone-app.sh`, który zapisuje wyłącznie prywatnościowo
    bezpieczne metryki JSON: sample rate, channel count, frame count,
    host time, byte count i liczniki ring buffera, bez treści audio.
    Fast lane: 66 testów. `scripts/smoke-app-target.sh` przechodzi.
    Realny smoke mikrofonu przeszedł 2026-07-07:
    `TestResults/Smoke/20260707-microphone-result.json`
    (`success=true`, `sampleRate=48000`, `channelCount=1`,
    `frameCount=4800`, `byteCount=19200`, `droppedBufferCount=0`).
    Skrypt domyślnie używa ad-hoc signing, bo mikrofonowy smoke nie wymaga
    development signing jak Process Tap.
  - Do zamknięcia: powtórzyć realny smoke dla AirPods oraz mikrofonu USB.

- [ ] Zdefiniować wspólny monotoniczny zegar oparty na host time.
  - Zależności: S1.2, S1.3.
  - Rezultat: obie ścieżki mają porównywalną oś czasu.
  - Ukończone, gdy: impuls nagrany na obu ścieżkach nie rozjeżdża się więcej niż ustalony próg testowy.
  - Stan: deterministyczny kursor mapuje host time i source sample time na
    wspólne ramki 16 kHz, wykrywa gap/overlap oraz mierzy dryf. Writer CAF
    zachowuje pozycję przez ciszę lub przycięcie overlapu. Dodano
    `DualTrackAudioPipeline`, który drenuje ring buffery mikrofonu i remote,
    konwertuje pakiety poza callbackiem do 16 kHz mono, umieszcza je przez
    `AudioTrackTimeline` i zapisuje osobne CAF-y przez `DualTrackCAFSegmentWriter`.
    Test integracyjny potwierdza wspólną oś czasu: remote opóźniony o 10 ms
    dostaje 160 ramek ciszy przy 16 kHz, a obie ścieżki zachowują znak
    stabilnej części sygnału. Integration lane: 13 testów.
    Do zamknięcia pozostaje realny test impulsu na mikrofonie i Process Tap.

- [ ] Zaimplementować prealokowany SPSC ring buffer dla każdego źródła.
  - Zależności: S1.2, S1.3.
  - Rezultat: callback tylko kopiuje próbki i aktualizuje indeksy.
  - Ukończone, gdy: profiler nie pokazuje I/O ani nieograniczonych alokacji w callbacku.
  - Stan: implementacja lock-free C11, adaptery AVAudioEngine/Process Tap,
    test współbieżności 20 000 pakietów i TSAN są zielone. Pipeline drenujący
    ring buffery działa poza callbackiem i ma regresję na zbyt mały bufor
    drenażu (`DualTrackAudioPipelineError.packetTooLarge`). Do zamknięcia
    pozostaje pomiar callbacku w Instruments.

- [x] Dodać liczniki dropped buffers, underrunów i maksymalnego zapełnienia.
  - Zależności: S1.3.
  - Rezultat: mierzalna kondycja ścieżki real-time.
  - Ukończone, gdy: dane są dostępne przez `os_signpost` i wynik testu.

### S1.4 — zapis dwóch ścieżek

- [x] Konwertować poza callbackiem do mono PCM 16 kHz/16-bit.
  - Zależności: S1.3.
  - Rezultat: jednakowy format mikrofonu i remote audio.
  - Ukończone, gdy: wejścia 44,1 i 48 kHz przechodzą test częstotliwości oraz czasu trwania.

- [x] Zapisywać oddzielne segmenty CAF dla mikrofonu i remote audio.
  - Zależności: S1.4.
  - Rezultat: dwa poprawnie odtwarzalne zestawy plików.
  - Ukończone, gdy: każda ścieżka ma prawidłową długość i nie zawiera buforów drugiej ścieżki.
  - Stan: `DualTrackAudioPipeline` zapisuje osobne segmenty CAF dla
    mikrofonu i remote audio po drenażu poza callbackiem. Dodano
    prywatnościowo bezpieczny `DualTrackPipelineSmokeResult`, regresje
    TDD dla wyniku smoke oraz DEBUG `DualTrackPipelineSmokeHarness`.
    Automatyczne `Fast` i `Integration` są zielone. Realny smoke obu
    ścieżek pozostaje osobnym testem hardware/TCC.

- [ ] Uruchomić realny dual-track smoke na podpisanej aplikacji.
  - Zależności: S1.4.
  - Rezultat: JSON z pakietami mikrofonu i remote audio oraz fizycznie
    istniejącymi segmentami CAF obu ścieżek.
  - Ukończone, gdy: `scripts/smoke-dual-track-app.sh` kończy się
    sukcesem dla `Recorduck.app` z poprawnym signingiem i przyznanymi
    uprawnieniami mikrofonu oraz system audio.
  - Stan: dodano skrypt smoke z trybem `NAGRYWACZ_APP_PATH`, domyślnym
    ad-hoc signingiem, opcjonalnym `development` signingiem i timeoutem
    builda. Pierwsza próba `development` z CLI buildem została przerwana,
    bo zatrzymała się na `codesign`/keychain przed uruchomieniem aplikacji.

- [ ] Uruchomić dwugodzinny soak test.
  - Zależności: S1.4.
  - Rezultat: raport CPU, RSS, dropped buffers, rozmiaru i dryfu.
  - Ukończone, gdy: dropped buffers = 0 i wyniki mieszczą się w budżecie albo architektura zostaje jawnie skorygowana.

### S1.5 — worker i modele

- [x] Uruchomić model w workerze XPC i zakończyć połączenie po zadaniu.
  - Zależności: F0.2.
  - Rezultat: pomiar peak RSS i pamięci po zakończeniu.
  - Ukończone, gdy: nieużywane modele nie pozostają w pamięci procesu głównego.
  - Pomiar: `Benchmarks/results/2026-07-06-m1-max-whisperkit-small.json`.

- [x] Zweryfikować fallback do jednorazowego helpera `Process`, jeśli XPC zachowuje model.
  - Zależności: S1.5.
  - Rezultat: zapisana decyzja XPC vs helper bez zmiany kontraktu domenowego.
  - Ukończone, gdy: wybrany wariant zwalnia pamięć po zadaniu w sposób powtarzalny.
  - Decyzja: XPC dla MVP; po warm runie proces miał ok. 1,2 MB RSS trzy
    sekundy po unieważnieniu połączenia. Helper pozostaje fallbackiem dla
    Large compressed albo M1/8 GB.

- [x] Przygotować stały zestaw polskich próbek benchmarkowych.
  - Zależności: brak.
  - Rezultat: minimum 10 legalnie używalnych plików obejmujących 1:1, wielu rozmówców, overlap, hałas i angielskie nazwy.
  - Ukończone, gdy: próbki mają opis, oczekiwany tekst i oczekiwany podział rozmówców.
  - Zestaw: 10 pochodnych FLEURS `pl_pl` dev na CC BY 4.0,
    `Tests/Fixtures/v1/benchmark/pl/manifest.json`; źródło jest przypięte
    rewizją, a format, SHA-256, scenariusze i atrybucja mają testy
    integracyjne.

- [ ] Zbenchmarkować WhisperKit Large compressed i Small.
  - Zależności: S1.5.
  - Rezultat: czas, RTF, peak RSS, energia i jakość dla obu wariantów.
  - Ukończone, gdy: wyniki są zapisane w porównywalnym formacie.
  - Stan: Small i Large compressed mają porównywalne cold/warm pomiary
    czasu, RTF, peak RSS i jakości na tym samym polskim zestawie oraz
    powtarzalny lifecycle XPC. Raporty:
    `Benchmarks/results/2026-07-06-m1-max-whisperkit-small-polish.json`
    i
    `Benchmarks/results/2026-07-06-m1-max-whisperkit-large-v3-polish.json`.
    Do zamknięcia pozostaje energia: `Power Profiler` nie działa na macOS,
    a `powermetrics` wymaga autoryzacji administratora.

- [x] Zbenchmarkować whisper.cpp Base oraz skwantyzowany Small.
  - Zależności: S1.5.
  - Rezultat: punkt odniesienia dla przyszłego profilu `light`.
  - Ukończone, gdy: decyzja o pozostawieniu go w backlogu ma dane, nie założenia.
  - Pomiar: oficjalny `whisper.cpp` v1.9.1, Base i Small Q5_1,
    `Benchmarks/results/2026-07-06-m1-max-whispercpp-base-small-q5_1-polish.json`.
    Small Q5_1 pozostaje priorytetowym eksperymentem: WER 0,368 i warm RTF
    0,039 są obiecujące, ale peak RSS ok. 509 MB wymaga integracji lifecycle,
    energii i pomiaru na M1/8 GB przed zmianą backendu MVP.

### Gate 1

- [ ] Chrome/Meet, Teams i Zoom są poprawnie identyfikowane i przechwytywane.
  - Stan: Meet/Chrome capture-only przechodzi domyślny
    `scripts/smoke-meet-process-tap.sh` na podpisanym `Recorduck.app`
    z aktualnego builda Xcode. Wyniki trwałe:
    `TestResults/Smoke/20260707-meet-process-tap-result.json` oraz
    `TestResults/Smoke/20260707-meet-process-tap-capture-result.json`.
    Opcjonalny dynamic-update smoke jest rozdzielony od podstawowego
    smoke testu, bo Chrome 149 na tej konfiguracji nadal ujawnia jeden
    `AudioObjectID`. Teams i Zoom pozostają do osobnych smoke testów.
- [ ] Dwie zsynchronizowane ścieżki zapisują się przez dwie godziny.
- [ ] Dropped buffers = 0.
- [x] Permission flow działa z hardened runtime.
- [x] Wybrano worker XPC albo jednorazowy helper na podstawie pomiaru.
- [x] Potwierdzono domyślny model dla profilu `balanced`.
- [x] Ring buffer, timeline i konwersja audio mają deterministyczne unit tests napisane test-first.
- [x] Zachowanie HAL/TCC jest zamrożone w testach charakterystyki i udokumentowanym hardware harnessie.
- [x] Baseline wydajności ma wersjonowany wynik, sprzęt, system i konfigurację.

---

## Etap 2 — model domenowy i storage

### D2.1 — kontrakty domenowe

- [x] Zdefiniować `RecordingState` i legalne przejścia maszyny stanów.
  - Zależności: Gate 1.
  - Rezultat: `idle`, `preparing`, `recording`, finalizacja, `queued` i stany błędów.
  - Ukończone, gdy: każda legalna i nielegalna tranzycja ma test.
  - Stan: `RecordingState` ma architektoniczną macierz przejść
    `idle -> preparing -> recording -> finalizing/finalizingPartial -> queued`,
    ścieżkę `preparing -> blocked -> idle`, testy wszystkich legalnych i
    nielegalnych przejść oraz API `canTransition`, `transitioned` i mutating
    `transition`.

- [x] Zdefiniować `ProcessingState`.
  - Zależności: Gate 1.
  - Rezultat: pending, download, ASR, diarization, compose, export, pause, fail i complete.
  - Ukończone, gdy: retry oraz pause/resume mają jednoznaczne przejścia.
  - Stan: `ProcessingState` ma macierz `pending`, `downloadingModel`,
    `transcribing`, `diarizing`, `composing`, `exporting`, `completed`,
    `paused` i `failed`. Testy pokrywają happy path, pause/resume,
    retry po błędzie oraz nielegalne przejścia.

- [x] Zdefiniować `RecordingSession`, `AudioSource`, `AudioDevice`, `AudioTrack` i `ModelPreset`.
  - Zależności: D2.1.
  - Rezultat: wersjonowane typy Codable bez zależności UI/ML.
  - Ukończone, gdy: round-trip JSON zachowuje wszystkie pola.
  - Stan: `RecordingSession` ma `schemaVersion = 1`, `source`,
    `microphone`, dwie ścieżki 16 kHz/mono/`pcm_s16le` i konfigurację
    przetwarzania. `AudioSource`, `AudioDevice`, `AudioTrack` oraz
    `ModelPreset` są `Codable`, `Sendable` i testowane round-tripem JSON
    oraz kontraktami identyfikatorów.

- [x] Zdefiniować protokoły `SystemAudioCapturing`, `MicrophoneCapturing`, `SessionStoring`, `ModelManaging`, `TranscriptionEngine` i `ProcessingQueue`.
  - Zależności: D2.1.
  - Rezultat: UI oraz domena zależą wyłącznie od abstrakcji.
  - Ukończone, gdy: testy używają fake’ów bez importowania frameworków systemowych.
  - Stan: `SystemAudioCapturing` i `MicrophoneCapturing` istnieją w
    `NagrywaczAudio`; brakujące domenowe `SessionStoring`,
    `ModelManaging`, `TranscriptionEngine` i `ProcessingQueue` dodano w
    `NagrywaczCore` razem z `SessionJournalEvent`, `ModelStatus`,
    `ModelDescriptor`, `ModelDownloadProgress`, `TranscriptionRequest`,
    `TranscriptionResult`, `TranscriptionSegment`, `ProcessingRequest`,
    `ProcessingProgress` i `ProcessingResult`. `DomainProtocolContractTests`
    potwierdzają implementowalność na fake’ach bez UI, Core Audio i ML.

### D2.2 — trwała sesja

- [x] Utworzyć layout katalogu sesji w Application Support.
  - Zależności: D2.1.
  - Rezultat: `session.json`, `journal.ndjson`, `mic/` i `remote/`.
  - Ukończone, gdy: nowa sesja tworzy pełną strukturę atomowo.
  - Stan: `FileSessionStore` tworzy `Sessions/<UUID>/session.json`,
    `journal.ndjson`, `mic/` i `remote/` pod katalogiem Application Support
    przekazanym w inicjalizatorze. Testy używają izolowanego katalogu
    tymczasowego, nie prawdziwego `~/Library/Application Support`.

- [x] Zaimplementować wersjonowany zapis i odczyt `session.json`.
  - Zależności: D2.2.
  - Rezultat: trwały manifest z `schemaVersion = 1`.
  - Ukończone, gdy: uszkodzony lub nieobsługiwany manifest daje kontrolowany błąd.
  - Stan: manifest jest kodowany `JSONEncoder.sessionManifest` z ISO-8601
    i `schemaVersion = 1`; `FileSessionStoreError.unsupportedSchemaVersion`,
    `corruptManifest` i `missingSession` mają testy.

- [x] Zaimplementować append-only `journal.ndjson`.
  - Zależności: D2.2.
  - Rezultat: zdarzenia techniczne bez treści rozmowy.
  - Ukończone, gdy: test prywatności nie znajduje audio, transkrypcji ani nazw uczestników.
  - Stan: `append` dopisuje NDJSON przez `FileHandle`, synchronizuje plik
    i redaguje wolny tekst `message` do pustego stringa przed zapisem.
    Test z sentinelami `TRANSCRIPT`, `AUDIO`, `PCM` i nazwą uczestnika
    potwierdza brak treści rozmowy w pliku.

- [x] Zaimplementować 60-sekundową rotację segmentów CAF.
  - Zależności: S1.4, D2.2.
  - Rezultat: zamknięte segmenty są niemodyfikowalne.
  - Ukończone, gdy: awaria uszkadza najwyżej aktualny segment.
  - Stan: `DualTrackCAFSegmentWriter` domyślnie rotuje po `60 * 16_000`
    ramkach, czyli dokładnie po 60 sekundach dla docelowego PCM 16 kHz.
    Segmenty mikrofonu są zapisywane do `mic/`, zgodnie z layoutem
    `FileSessionStore`; zdalne audio pozostaje w `remote/`. Test
    integracyjny potwierdza długości `960_000` i `1_000` ramek po
    przekroczeniu granicy oraz brak modyfikacji zamkniętego pierwszego
    segmentu po dalszym dopisywaniu.

- [x] Zaimplementować atomowy zapis przez plik tymczasowy, sync i rename.
  - Zależności: D2.2.
  - Rezultat: manifest nigdy nie pojawia się częściowo.
  - Ukończone, gdy: testy fault injection nie tworzą poprawnie nazwanych, uszkodzonych plików.
  - Stan: `POSIXAtomicFileWriter` zapisuje do ukrytego `.partial`,
    wykonuje `fsync`, `rename` i `fsync` katalogu. Test z wstrzykniętym
    writerem potwierdza, że awaria nie tworzy kompletnego `session.json`;
    dodatkowo testowane są błędy `open` i `rename`.

- [x] Walidować kanoniczne ścieżki i blokować wyjście poza katalog aplikacji.
  - Zależności: D2.2.
  - Rezultat: ochrona wejść workera i storage.
  - Ukończone, gdy: testy `..`, symlink escape i obcej ścieżki są odrzucane.
  - Stan: `FileSessionStore.validatedCanonicalStorageURL(_:)` zwraca
    kanoniczną ścieżkę tylko wtedy, gdy pozostaje pod `Sessions/`. Testy
    odrzucają traversal przez `..`, symlink prowadzący poza katalog sesji
    oraz obcą ścieżkę spoza storage. Kanonikalizacja rozwiązuje najgłębszy
    istniejący przodek, więc działa także dla segmentów, które mają zostać
    dopiero utworzone.

### D2.3 — recovery i folder docelowy

- [x] Zaimplementować `RecoveryCoordinator`.
  - Zależności: D2.2.
  - Rezultat: skan nieukończonych sesji przy starcie.
  - Ukończone, gdy: sesja przerwana w każdym stanie jest odzyskana albo oznaczona jako niemożliwa do odzyskania z jasnym powodem.
  - Stan: `RecoveryCoordinator.scan()` klasyfikuje sesje z
    `SessionStoring.recoverableSessions()` na `recoverable` i
    `unrecoverable` bez zależności od UI, audio ani ML. Stany
    `recording`, `finalizing`, `finalizingPartial` i `queued` dostają
    konkretne akcje recovery; `idle`, `preparing` i `blocked` dostają
    jawne powody odrzucenia. Koordynator pozostaje niemutujący, ale od D2.3
    zwraca także listę poprawnych i odrzuconych segmentów.

- [x] Walidować i pomijać uszkodzony ostatni segment.
  - Zależności: D2.3.
  - Rezultat: zachowanie wcześniejszych poprawnych segmentów.
  - Ukończone, gdy: sesja z uciętym segmentem przechodzi do `partial`.
  - Stan: dodano kontrakty `RecordingSegmentCataloging` i
    `RecordingSegmentValidating`, typy segmentów oraz wyników walidacji.
    `FileSessionStore` kataloguje pliki `.caf` w `mic/` i `remote/`,
    blokując symlink escape przez kanoniczną walidację ścieżek.
    `CAFRecordingSegmentValidator` sprawdza realne pliki CAF przez
    `AVAudioFile`. `RecoveryCoordinator` pomija tylko uszkodzony segment
    ogona danej ścieżki, partializuje akcję recovery do
    `resumePartialFinalization`, a uszkodzony zamknięty segment odrzuca jako
    `corruptClosedSegment`. Testy pokrywają oba przypadki oraz klasyfikację
    poprawnego i uszkodzonego CAF.

- [x] Zapisywać security-scoped bookmark folderu docelowego.
  - Zależności: D2.2.
  - Rezultat: trwały dostęp po restarcie aplikacji.
  - Ukończone, gdy: aplikacja zapisuje plik po ponownym uruchomieniu bez ponownego wyboru folderu.
  - Stan: `DestinationFolderBookmarkStore` zapisuje bookmark folderu
    docelowego w `Preferences/destination-folder.bookmark` pod Application
    Support, używając opcji `.withSecurityScope`. Komponent waliduje, że
    ścieżka istnieje i jest katalogiem, atomowo zastępuje poprzedni bookmark,
    odczytuje go po utworzeniu nowej instancji store, obsługuje `stale`
    oraz daje kontrolowany błąd dla uszkodzonego pliku bookmarka.

### Gate 2

- [x] Maszyny stanów i modele domenowe mają komplet testów.
- [x] Sesja jest zapisywana atomowo.
- [x] Recovery odzyskuje wszystkie zamknięte segmenty.
- [x] Folder docelowy działa po restarcie.
- [x] Maszyny stanów i walidacja ścieżek przechodzą 100% jawnie zdefiniowanej macierzy przejść oraz przypadków bezpieczeństwa.
- [x] Storage przechodzi fault injection dla każdego zdefiniowanego crash point.
- [x] Fast lane pozostaje deterministyczny i mieści się w budżecie czasu.
  - Stan Gate 2: domknięty po TDD dla bookmarków folderu docelowego.
    Ostatnia walidacja: `Fast passed (107 tests)`,
    `Integration passed (15 tests)` i `NagrywaczApp smoke test passed`.

---

## Etap 3 — recorder MVP

### R3.1 — uprawnienia i źródła

- [ ] Zaimplementować `PermissionCoordinator`.
  - Zależności: Gate 2.
  - Rezultat: status i request dla mikrofonu oraz systemowego audio.
  - Ukończone, gdy: denied, restricted, notDetermined i granted mają poprawne UI oraz testy.
  - Stan: dodano testowany `PermissionCoordinator`, `PermissionSnapshot`,
    `PermissionRemediation` oraz deterministyczne mapowanie
    `notDetermined`, `denied`, `restricted` i `authorized` na działania UI.
    Aplikacja ma `MacCapturePermissionAuthorizer` dla mikrofonu przez
    `AVAudioApplication` oraz menu bar pokazujące status uprawnień i akcję
    request. System audio pozostaje oznaczone jako sprawdzane przy starcie
    nagrania; pełny probe TCC przez Process Tap jest jeszcze do domknięcia
    przed zaznaczeniem checkboxa.

- [ ] Zaimplementować produkcyjny `AudioSourceResolver`.
  - Zależności: Gate 1, D2.1.
  - Rezultat: stabilna lista logicznych źródeł.
  - Ukończone, gdy: źródła aktualizują się bez restartu i bez wysokiego pollingu.
  - Stan: dodano testowany `AudioSourceResolver` w `NagrywaczAudioHAL`,
    który używa `AudioHardwareProcessEnumerating` i `AudioSourceGrouper`,
    filtruje aktywne procesy outputu oraz grupuje Chrome/Teams/Zoom w
    logiczne źródła. Menu bar potrafi ręcznie odświeżyć i pokazać źródła.
    Część event-driven przez `AudioHardwareProcessMonitor` nie jest jeszcze
    podpięta, więc checkbox pozostaje otwarty.

- [ ] Zaimplementować wybór i obserwację mikrofonu.
  - Zależności: S1.3.
  - Rezultat: lista urządzeń wejściowych i wykrycie zmiany domyślnego urządzenia.
  - Ukończone, gdy: odłączenie aktywnego mikrofonu wywołuje kontrolowaną finalizację partial.

### R3.2 — koordynacja nagrywania

- [ ] Zaimplementować `RecordingCoordinator`.
  - Zależności: R3.1, Gate 2.
  - Rezultat: jedna ścieżka start/stop spinająca tap, mikrofon, timeline i storage.
  - Ukończone, gdy: powtórne start podczas nagrania i stop w idle są bezpiecznie ignorowane.
  - Stan: dodano `ManualRecordingController` dla pierwszego ręcznego testu
    aplikacji. Start wybiera pierwsze aktywne źródło audio, tworzy
    `RecordingSession`, zapisuje manifest i journal przez `FileSessionStore`,
    uruchamia mikrofon, Process Tap, ring buffery, timeline i
    `DualTrackAudioPipeline`. Stop finalizuje segmenty CAF i ustawia sesję
    jako `queued`. Powtórny start podczas nagrania i stop w idle są
    bezpieczne. Brakuje jeszcze pełnych testów koordynatora na fake’ach,
    monitorowania awarii i finalizacji partial, więc checkbox pozostaje
    otwarty.

- [ ] Przenieść kod spike’a Process Tap za `SystemAudioCapturing`.
  - Zależności: R3.2.
  - Rezultat: produkcyjna implementacja z deterministycznym cleanup.
  - Ukończone, gdy: test 100 cykli start/stop nie zostawia zasobów HAL.

- [ ] Przenieść AVAudioEngine za `MicrophoneCapturing`.
  - Zależności: R3.2.
  - Rezultat: produkcyjna implementacja mikrofonu.
  - Ukończone, gdy: błędy urządzenia są raportowane do koordynatora, nie crashują callbacku.

- [ ] Spiąć timeline, ring buffery, konwersję i segment writer.
  - Zależności: R3.2.
  - Rezultat: dwie trwałe ścieżki sesji.
  - Ukończone, gdy: nagranie ma zgodny czas obu ścieżek i zero dropped buffers w teście akceptacyjnym.
  - Stan: minimalna ścieżka jest podpięta w `ManualRecordingController`
    oraz przechodzi `smoke-dual-track-app.sh`. Naprawiono mismatch ramek po
    resamplingu: timeline przyjmuje faktyczny `converted.frameCount` z
    `AVAudioConverter`, zamiast wymagać matematycznie zaokrąglonej estymaty.
    Długi test zero dropped buffers nadal pozostaje do wykonania.

- [ ] Monitorować źródło, urządzenie i wolne miejsce.
  - Zależności: R3.2.
  - Rezultat: automatyczne przejście do finalizacji partial.
  - Ukończone, gdy: każdy warunek ma test integracyjny lub deterministyczny fake.

### R3.3 — menu bar i skrót

- [ ] Zbudować menu `NSStatusItem` dla stanu idle.
  - Zależności: R3.1.
  - Rezultat: start, źródło, mikrofon, folder, ustawienia i quit.
  - Ukończone, gdy: wszystkie pozycje odzwierciedlają stan domeny.
  - Stan: `StatusItemController` tworzy realne menu z lokalnym statusem
    „Recorduck: gotowy”, statusem uprawnień mikrofonu i system audio,
    akcją request, start/stop nagrywania, ręcznym odświeżaniem źródeł,
    listą aktywnych źródeł oraz quit. Brakuje jeszcze wyboru konkretnego
    źródła, wyboru mikrofonu, folderu i ustawień, więc checkbox pozostaje
    otwarty.

- [ ] Zbudować stan nagrywania z timerem i stop.
  - Zależności: R3.2.
  - Rezultat: jednoznaczny lokalny wskaźnik nagrywania.
  - Ukończone, gdy: timer aktualizuje się maksymalnie raz na sekundę i nie wpływa na callback.
  - Stan: podczas nagrywania menu pokazuje aktywny status, przycisk stop
    oraz czerwony tint ikony status bar. Timer sekundowy nie jest jeszcze
    zaimplementowany.

- [ ] Zaimplementować globalny skrót `⌥⌘R`.
  - Zależności: R3.2.
  - Rezultat: start/stop bez otwierania menu.
  - Ukończone, gdy: skrót ma identyczne zabezpieczenia stanów jak menu.

- [ ] Dodać status kolejki przetwarzania bez ciągłej animacji.
  - Zależności: R3.3.
  - Rezultat: informacja o pending/processing/error.
  - Ukończone, gdy: stan ML nie blokuje sterowania nagrywaniem.

### R3.4 — ręczny eksport audio

- [ ] Połączyć segmenty i zmiksować obie ścieżki.
  - Zależności: R3.2.
  - Rezultat: wspólny PCM bez clippingu.
  - Ukończone, gdy: test poziomów nie przekracza zakresu i obie strony są słyszalne.

- [ ] Zakodować M4A/AAC mono.
  - Zależności: R3.4.
  - Rezultat: odtwarzalny `nagranie.m4a`.
  - Ukończone, gdy: czas trwania odpowiada sesji, a plik otwiera się w AVFoundation i QuickTime.

### Gate 3

- [ ] Meet w Chrome, Teams i Zoom można nagrać z menu oraz skrótu.
- [ ] Zmiana urządzenia, utrata źródła i brak miejsca tworzą sesję partial.
- [ ] Powstaje poprawne M4A.
- [ ] Aplikacja podczas nagrania spełnia budżet CPU i RSS.
- [ ] Produkcyjne adaptery audio przechodzą wspólne contract tests.
- [ ] Każdy błąd wykryty podczas testów sprzętowych ma trwały test regresyjny na fixture albo fake’u.
- [ ] TSAN i ASAN nie raportują problemów w testowalnej części pipeline’u audio.

---

## Etap 4 — modele i worker ML

### M4.1 — ModelManager

- [ ] Zdefiniować manifest modeli z wersją, rewizją, rozmiarem i stanem.
  - Zależności: Gate 3.
  - Rezultat: jedno źródło prawdy dla cache modeli.
  - Ukończone, gdy: manifest przechodzi migrację i round-trip.

- [ ] Zaimplementować pobieranie z możliwością wznowienia.
  - Zależności: M4.1.
  - Rezultat: przerwane pobranie nie zaczyna się od zera.
  - Ukończone, gdy: test przerwania i resume kończy się poprawnym modelem.

- [ ] Sprawdzać wolne miejsce przed i podczas pobierania.
  - Zależności: M4.1.
  - Rezultat: kontrolowany błąd zamiast zapełnienia dysku.
  - Ukończone, gdy: symulowany brak miejsca zatrzymuje pobranie i zachowuje poprzedni model.

- [ ] Walidować pobrany model i aktywować go atomowo.
  - Zależności: M4.1.
  - Rezultat: worker nigdy nie widzi częściowo pobranego modelu.
  - Ukończone, gdy: uszkodzona paczka jest odrzucana i może zostać pobrana ponownie.

- [ ] Dodać usuwanie i ponowne pobranie.
  - Zależności: M4.1.
  - Rezultat: użytkownik może odzyskać miejsce i naprawić cache.
  - Ukończone, gdy: aktywny job nie pozwala usunąć używanego modelu.

### M4.2 — wersjonowany kontrakt workera

- [ ] Zdefiniować `ProcessingRequest`, `ProcessingProgress`, `ProcessingResult` i błędy.
  - Zależności: D2.1.
  - Rezultat: Codable z `protocolVersion = 1`.
  - Ukończone, gdy: nieobsługiwana wersja daje jawny błąd kompatybilności.

- [ ] Zaimplementować `TranscriptionWorkerProtocol` przez XPC.
  - Zależności: M4.2, decyzja z Gate 1.
  - Rezultat: process, progress, completion i cancel.
  - Ukończone, gdy: worker odrzuca niedozwolone ścieżki i nieznane wersje.

- [ ] Dodać anulowanie na bezpiecznej granicy etapu.
  - Zależności: M4.2.
  - Rezultat: przerwane zadanie wraca do pending.
  - Ukończone, gdy: cancel nie uszkadza sesji ani ukończonych checkpointów.

### M4.3 — ASR i diarization

- [ ] Zaimplementować adapter `WhisperTranscriptionEngine`.
  - Zależności: M4.1, M4.2.
  - Rezultat: transkrypcja pliku lub tablicy próbek z językiem `pl`.
  - Ukończone, gdy: wynik zawiera segmenty z wewnętrznymi timestampami.

- [ ] Transkrybować kolejno mikrofon i remote audio.
  - Zależności: M4.3.
  - Rezultat: dwie osie wypowiedzi bez jednoczesnych instancji modelu.
  - Ukończone, gdy: peak RSS odpowiada sekwencyjnemu, nie równoległemu przetwarzaniu.

- [ ] Zwolnić WhisperKit przed inicjalizacją SpeakerKit.
  - Zależności: M4.3.
  - Rezultat: ograniczony peak RSS.
  - Ukończone, gdy: pomiar potwierdza brak jednoczesnej rezydencji obu modeli.

- [ ] Zaimplementować diarization wyłącznie remote audio.
  - Zależności: M4.3.
  - Rezultat: zdalne segmenty ze stabilnymi speaker IDs.
  - Ukończone, gdy: mikrofon nigdy nie przechodzi przez SpeakerKit.

- [ ] Połączyć ASR i diarization.
  - Zależności: M4.3.
  - Rezultat: `Ja` oraz `Rozmówca 1...N` na wspólnej osi czasu.
  - Ukończone, gdy: sąsiednie wypowiedzi tego samego mówcy łączą się deterministycznie.

- [ ] Dodać lekką normalizację interpunkcji bez parafrazowania.
  - Zależności: M4.3.
  - Rezultat: czytelny tekst zachowujący treść.
  - Ukończone, gdy: testy snapshot pokazują wyłącznie dozwolone zmiany.

### Gate 4

- [ ] Modele pobierają się i działają offline po pierwszym pobraniu.
- [ ] Worker zwraca transkrypcję z rozmówcami.
- [ ] UI pozostaje responsywne.
- [ ] Modele nie są ładowane w aplikacji głównej.
- [ ] Pamięć wraca po zakończeniu workera.
- [ ] ModelManager przechodzi deterministyczne testy resume, corruption, no-space i offline.
- [ ] XPC przechodzi malformed payload, timeout, cancel, crash i retry.
- [ ] ML lane używa przypiętych modeli i fixture’ów bez pobierania z sieci.
- [ ] Zmiana wyniku ASR lub diarization poza ustaloną tolerancją blokuje gate.

---

## Etap 5 — kolejka, Markdown i finalny eksport

### Q5.1 — trwała kolejka

- [ ] Zaimplementować `ProcessingQueue` jako trwałe FIFO.
  - Zależności: Gate 4.
  - Rezultat: maksymalnie jeden aktywny worker i trwały stan jobów.
  - Ukończone, gdy: restart aplikacji zachowuje kolejność pending jobs.

- [ ] Dodać jedno automatyczne ponowienie po awarii workera.
  - Zależności: Q5.1.
  - Rezultat: transient crash nie wymaga ręcznej akcji.
  - Ukończone, gdy: druga porażka kończy się trwałym failed z komunikatem.

- [ ] Pauzować/anulować worker przy rozpoczęciu nagrywania.
  - Zależności: Q5.1, R3.2.
  - Rezultat: capture zawsze ma priorytet.
  - Ukończone, gdy: nowe nagranie spełnia budżet nawet podczas wcześniejszego ML.

- [ ] Automatycznie wznowić kolejkę po zakończeniu calla.
  - Zależności: Q5.1.
  - Rezultat: brak ręcznej obsługi typowego pause/resume.
  - Ukończone, gdy: job wraca do poprawnego checkpointu.

### Q5.2 — transkrypcja i metadata

- [ ] Zaimplementować `TranscriptComposer`.
  - Zależności: M4.3.
  - Rezultat: końcowa kolejność wypowiedzi bez widocznych timestampów.
  - Ukończone, gdy: overlap i identyczne timestampy mają deterministyczną kolejność.

- [ ] Generować `transkrypcja.md`.
  - Zależności: Q5.2.
  - Rezultat: tytuł, data, czas, źródło i wypowiedzi speakerów.
  - Ukończone, gdy: snapshot odpowiada formatowi z architektury.

- [ ] Generować wersjonowany `metadata.json`.
  - Zależności: Q5.2.
  - Rezultat: techniczne dane sesji i przetwarzania bez danych zbędnych.
  - Ukończone, gdy: schemaVersion i wymagane pola mają test.

### Q5.3 — bezpieczny eksport

- [ ] Utworzyć katalog `rok/miesiąc/dzień/spotkanie`.
  - Zależności: D2.3.
  - Rezultat: bezpieczna, sanitizowana nazwa i obsługa kolizji.
  - Ukończone, gdy: dwa spotkania o tej samej nazwie nie nadpisują danych.

- [ ] Zapisywać M4A, Markdown i JSON jako `.partial`.
  - Zależności: R3.4, Q5.2.
  - Rezultat: nieukończony eksport jest jednoznaczny.
  - Ukończone, gdy: awaria między każdym plikiem nie tworzy pozornie kompletnego zestawu.

- [ ] Synchronizować i atomowo zmieniać nazwy po pełnym sukcesie.
  - Zależności: Q5.3.
  - Rezultat: komplet pojawia się jako ukończony dopiero po walidacji.
  - Ukończone, gdy: `completed` jest zapisywane po finalnym rename.

- [ ] Usuwać pliki robocze dopiero po ukończonym eksporcie.
  - Zależności: Q5.3.
  - Rezultat: retry eksportu nie wymaga ponownego nagrania ani ASR.
  - Ukończone, gdy: każdy błąd przed complete zachowuje dane potrzebne do wznowienia.

### Gate 5

- [ ] Kolejka przeżywa restart i awarię workera.
- [ ] Nowe nagranie ma priorytet nad ML.
- [ ] Powstaje kompletny zestaw M4A/Markdown/JSON.
- [ ] Fault injection nie pozostawia fałszywie ukończonych eksportów.
- [ ] Kolejka i eksport osiągają minimum 90% line coverage.
- [ ] Golden files Markdown/JSON zostały świadomie zatwierdzone.
- [ ] Każdy punkt przerwania `.partial`/rename ma automatyczny test regresyjny.

---

## Etap 6 — onboarding i obsługa błędów

### U6.1 — onboarding

- [ ] Zbudować SwiftUI onboarding wyjaśniający działanie lokalne.
  - Zależności: Gate 5.
  - Rezultat: krótki przepływ bez żargonu technicznego.
  - Ukończone, gdy: można przejść cały onboarding klawiaturą i VoiceOver.

- [ ] Dodać kroki zgody na mikrofon i system audio.
  - Zależności: U6.1, R3.1.
  - Rezultat: kontekst przed systemowym dialogiem i link do Settings po odmowie.
  - Ukończone, gdy: każdy status uprawnienia prowadzi do właściwego kolejnego kroku.

- [ ] Dodać wybór folderu docelowego.
  - Zależności: U6.1, D2.3.
  - Rezultat: zapisany security-scoped bookmark.
  - Ukończone, gdy: onboarding nie kończy się bez testowego zapisu.

- [ ] Dodać pobranie modeli z postępem i wymaganym miejscem.
  - Zależności: U6.1, M4.1.
  - Rezultat: użytkownik wie, co i dlaczego pobiera.
  - Ukończone, gdy: przerwanie sieci nie blokuje powrotu i resume.

- [ ] Dodać test mikrofonu i systemowego audio.
  - Zależności: U6.1, R3.1.
  - Rezultat: potwierdzenie działania przed pierwszym call.
  - Ukończone, gdy: test nie zapisuje trwałego nagrania i daje jednoznaczny wynik.

### U6.2 — ustawienia

- [ ] Dodać ustawienia źródła, mikrofonu i folderu.
  - Zależności: U6.1.
  - Rezultat: możliwość zmiany konfiguracji po onboardingu.
  - Ukończone, gdy: zmiana podczas nagrania jest zablokowana lub wymaga zakończenia sesji.
  - Stan częściowy: folder transkrypcji jest dostępny w `Ustawienia...`,
    zapisuje security-scoped bookmark i wpływa na nowe sesje. Aktywna sesja
    zachowuje folder wybrany przy starcie. Źródło i mikrofon nadal wymagają
    osobnych ustawień.

- [ ] Dodać ekran zarządzania modelami.
  - Zależności: M4.1.
  - Rezultat: stan, wersja, rozmiar, usuń i pobierz ponownie.
  - Ukończone, gdy: UI odzwierciedla trwały manifest, nie stan chwilowy.

### U6.3 — błędy i logowanie

- [ ] Zdefiniować mapowanie błędów technicznych na komunikaty użytkownika.
  - Zależności: wszystkie poprzednie etapy.
  - Rezultat: komunikat zawiera problem i konkretną akcję naprawczą.
  - Ukończone, gdy: wszystkie błędy z tabeli architektury mają pokrycie.

- [ ] Dodać `OSLog` z kategoriami capture, storage, processing, export i permissions.
  - Zależności: Gate 5.
  - Rezultat: diagnostyka bez treści rozmów.
  - Ukończone, gdy: test prywatności nie znajduje transkrypcji, próbek audio ani nazw uczestników.

- [ ] Dodać bezpieczny ekran/alert recovery.
  - Zależności: D2.3.
  - Rezultat: użytkownik może wznowić, wyeksportować partial albo usunąć sesję.
  - Ukończone, gdy: żadna akcja destrukcyjna nie zachodzi bez potwierdzenia.

### Gate 6

- [ ] Nowy użytkownik przechodzi od instalacji do pierwszego nagrania bez terminala.
- [ ] Wszystkie błędy krytyczne mają ścieżkę naprawczą.
- [ ] Ustawienia nie mogą uszkodzić aktywnej sesji.
- [ ] Logi nie zawierają danych rozmowy.
- [ ] UI state jest testowany na fake’ach bez wywoływania prawdziwych dialogów TCC.
- [ ] Test prywatności z unikalnym sentinel string przechodzi dla logów, journalu i metadata.
- [ ] Automatyczne testy dostępności obejmują klawiaturę, focus i etykiety VoiceOver kluczowego przepływu.

---

## Etap 7 — QA, wydajność i dystrybucja

### QA7.1 — automatyczne testy

- [ ] Przeprowadzić końcowy audyt testów domeny w Swift Testing.
  - Zależności: Gate 6.
  - Rezultat: potwierdzenie pokrycia maszyn stanów, Codable, kolejki, merge, nazw i retry; nie dopisywanie testów dopiero po kodzie.
  - Ukończone, gdy: luki wykryte w audycie są najpierw potwierdzone kontrolowaną mutacją/regresją, a następnie zamknięte.

- [ ] Przeprowadzić końcowy audyt testów integracyjnych XCTest.
  - Zależności: Gate 6.
  - Rezultat: potwierdzenie pokrycia storage, export, XPC, AVFoundation i recovery.
  - Ukończone, gdy: testy są powtarzalne na czystym koncie użytkownika i nie zależą od kolejności.

- [ ] Przeprowadzić pełną macierz fault injection.
  - Zależności: QA7.1.
  - Rezultat: awaria zapisu, modelu, workera i eksportu.
  - Ukończone, gdy: żaden scenariusz nie traci zamkniętych segmentów.

- [ ] Zweryfikować skuteczność krytycznych testów przez kontrolowane mutacje.
  - Zależności: QA7.1.
  - Rezultat: czasowe odwrócenie przejścia stanu, pominięcie fsync/rename, zmiana kolejności kolejki i usunięcie walidacji ścieżki powodują RED.
  - Ukończone, gdy: każdy krytyczny invariant jest zabijany przez co najmniej jeden istniejący test, a mutacje są cofnięte.

- [ ] Wykonać test stabilności całego zestawu.
  - Zależności: QA7.1.
  - Rezultat: co najmniej 20 kolejnych przebiegów fast lane i 5 integration lane.
  - Ukończone, gdy: nie wystąpi żaden flaky failure, zależność od kolejności ani wyciek zasobów.

### QA7.2 — macierz manualna

- [ ] Wykonać pełną macierz manualną.
  - Zakres: Meet w Chrome, Teams desktop, Teams w Chrome i Zoom desktop.
  - Urządzenia: mikrofon wbudowany, AirPods, mikrofon USB, głośniki i słuchawki.
  - Scenariusze: 1:1, wielu rozmówców, overlap, zamknięcie źródła, zmiana urządzenia, sleep/wake i brak miejsca.
  - Zależności: Gate 6.
  - Rezultat: raport z wersją macOS, sprzętem i wynikiem.
  - Ukończone, gdy: każdy przypadek ma PASS albo jawny blocker wydania.

### QA7.3 — budżety

- [ ] Wykonać pełny pomiar budżetów wydajności.
  - Zakres: idle CPU/RSS, recording CPU/RSS/energia, dwugodzinny test, dropped buffers, start/stop, rozmiary audio, RTF i peak RSS workera.
  - Zależności: Gate 6.
  - Rezultat: raport Instruments oraz `os_signpost`.
  - Ukończone, gdy: budżety z `ARCHITECTURE.md` są spełnione albo dokument zawiera zaakceptowaną zmianę wraz z przyczyną.

### QA7.4 — wydanie

- [ ] Wykonać audyt licencji Argmax OSS, WhisperKit, SpeakerKit i modeli.
  - Zależności: Gate 6.
  - Rezultat: lista wymaganych notices i dopuszczalność dystrybucji.
  - Ukończone, gdy: wszystkie zależności mają udokumentowaną licencję i sposób atrybucji.

- [ ] Skonfigurować Developer ID oraz podpisywanie wszystkich targetów i helperów.
  - Zależności: QA7.4.
  - Rezultat: poprawnie podpisany bundle.
  - Ukończone, gdy: `codesign --verify --deep --strict` przechodzi.

- [ ] Zbudować Release archive.
  - Zależności: QA7.4.
  - Rezultat: finalny artefakt bez modeli w bundle.
  - Ukończone, gdy: czysta instalacja pobiera modele dopiero podczas onboardingu.

- [ ] Przygotować DMG.
  - Zależności: QA7.4.
  - Rezultat: instalator drag-and-drop.
  - Ukończone, gdy: instalacja na czystym koncie działa bez ręcznych kroków poza dialogami macOS.

- [ ] Wysłać DMG do notarization i przypiąć ticket.
  - Zależności: QA7.4.
  - Rezultat: notarized DMG.
  - Ukończone, gdy: `spctl --assess` akceptuje aplikację i Gatekeeper nie zgłasza niezidentyfikowanego dewelopera.

### Gate 7 — MVP gotowe

- [ ] Wszystkie automatyczne testy przechodzą.
- [ ] Fast, integration i ML lane przechodzą od czystego checkoutu.
- [ ] Progi coverage i kontrolowane mutacje krytycznych invariantów przechodzą.
- [ ] Brak skipped, disabled, focused i flaky tests.
- [ ] TSAN i ASAN są czyste.
- [ ] Macierz manualna nie ma blockerów.
- [ ] Budżety wydajności są spełnione.
- [ ] Recovery i fault injection nie tracą zamkniętych segmentów.
- [ ] Aplikacja działa offline po pobraniu modeli.
- [ ] Notarized DMG instaluje się i uruchamia na czystym koncie.

---

## Komendy akceptacyjne

Podczas RED uruchamiać pojedynczy nowy test przez `-only-testing`. Po GREEN uruchamiać właściwy lane, a przed gate’em wszystkie wymagane lane’y.

```bash
xcodegen generate

xcodebuild \
  -project Nagrywacz.xcodeproj \
  -scheme Nagrywacz \
  -configuration Debug \
  -destination 'platform=macOS' \
  build

xcodebuild \
  -project Nagrywacz.xcodeproj \
  -scheme Nagrywacz \
  -configuration Release \
  -destination 'platform=macOS' \
  build

xcodebuild \
  -project Nagrywacz.xcodeproj \
  -scheme Nagrywacz \
  -testPlan Fast \
  -destination 'platform=macOS' \
  -enableCodeCoverage YES \
  -resultBundlePath .test-results/Fast.xcresult \
  test

xcodebuild \
  -project Nagrywacz.xcodeproj \
  -scheme Nagrywacz \
  -testPlan Integration \
  -destination 'platform=macOS' \
  -enableCodeCoverage YES \
  -resultBundlePath .test-results/Integration.xcresult \
  test

xcrun xccov view \
  --report \
  .test-results/Fast.xcresult

./scripts/test-fast.sh
./scripts/test-integration.sh
./scripts/test-ml.sh
./scripts/test-all.sh
```

Przebiegi TSAN/ASAN muszą używać osobnych DerivedData i `.xcresult`. Nie wolno łączyć sanitizerów z pomiarem wydajności, ponieważ zmieniają charakterystykę wykonania.

---

## Backlog poza MVP

### B1 — rozszerzenie Chrome

- [ ] Zaimplementować opcjonalne rozszerzenie Chrome.
  - Zakres: Manifest V3 ograniczony do `meet.google.com`, wykrywanie spotkania, minimalne metadane, start/stop, service worker, Native Messaging i podpisany `ChromeNativeHost`.
  - Zależności: Gate 7.
  - Rezultat: rozszerzenie steruje aplikacją, ale nie przechwytuje audio.
  - Ukończone, gdy: wiadomości są walidowane, aplikacja może zostać uruchomiona przez host, a testy przechodzą po aktualizacji Chrome i zmianie DOM Meet.

### B2 — lekki silnik

- [ ] Zaimplementować opcjonalny profil `light`.
  - Zakres: adapter whisper.cpp za `TranscriptionEngine`, wybór modelu i niezmienny format wyników.
  - Zależności: Gate 7 oraz benchmark z S1.5.
  - Rezultat: lżejszy profil bez zmian w UI, storage i eksporcie.
  - Ukończone, gdy: WER/RTF/RSS są porównane z `balanced`, a regresja jakości jest jawnie pokazana użytkownikowi.

### B3 — późniejsze funkcje produktu

- [ ] Zaprojektować i zatwierdzić roadmapę funkcji po MVP.
  - Zakres: biblioteka nagrań, lokalne wyszukiwanie, edycja transkrypcji, lokalne podsumowania, lista zadań, rozpoznawanie znanych głosów i aktualizacje aplikacji.
  - Zależności: Gate 7 i dane z użycia MVP.
  - Rezultat: osobna, priorytetyzowana specyfikacja bez rozszerzania bieżącej architektury ad hoc.
  - Ukończone, gdy: każda wybrana funkcja ma brief, kryteria sukcesu i oddzielny plan implementacji.
