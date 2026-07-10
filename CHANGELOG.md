# Changelog

Ten plik zapisuje wykonane zmiany techniczne, wyniki walidacji i otwarte ograniczenia. Każda zmiana kodu, skryptów, testów, architektury lub konfiguracji powinna mieć tutaj albo w `TODO.md`/`Benchmarks/README.md` jawny wpis.

## 2026-07-10

### Assety identyfikacji Recorduck

- Podmieniono `NagrywaczApp/Resources/Recorduck.icns` na ikonę wygenerowaną z
  dostarczonych assetów `RecorduckIcon-*`.
- Dodano do bundle template PNG dla menu bar:
  `RecorduckMenuBar-Template.png` i `RecorduckMenuBar-Template@2x.png`.
- Dodano maskotkę identyfikacyjną do zasobów aplikacji:
  `RecorduckMascot-512.png` i `RecorduckMascot-1024.png`.
- Okno `Ustawienia...` pokazuje maskotkę `RecorduckMascot-512` w nagłówku,
  żeby asset identyfikacyjny był widoczny w aplikacji, nie tylko spakowany w
  bundle.
- `StatusItemController` ładuje ikonę menu bar z zasobu bundle zamiast
  ręcznie rysować ją w kodzie.
- Walidacja:
  - `xcodegen generate --spec project.yml --project . --project-root . --quiet`;
  - `plutil -lint NagrywaczApp/Resources/Info.plist`;
  - `iconutil -c iconset NagrywaczApp/Resources/Recorduck.icns`;
  - `rg` potwierdził obecność nowych zasobów w
    `Nagrywacz.xcodeproj/project.pbxproj`.
  - manualny build app targetu:
    `xcodebuild -project Nagrywacz.xcodeproj -scheme Debug -configuration Debug -destination 'platform=macOS' -derivedDataPath /tmp/recorduck-manual-build CODE_SIGNING_ALLOWED=NO build`
    zakończył się `BUILD SUCCEEDED`;
  - `bash scripts/test-fast` przeszedł:
    `TestResults/20260710-021927-29395-Fast.xcresult`;
  - `bash scripts/test-all` przeszedł:
    - `Fast passed (118 tests)`:
      `TestResults/20260710-024601-34937-Fast.xcresult`;
    - `Integration passed (15 tests)`:
      `TestResults/20260710-024601-34937-Integration.xcresult`;
    - `ML passed (1 tests)`:
      `TestResults/20260710-024601-34937-ML.xcresult`;
    - narzędzia Python: `Ran 8 tests ... OK`;
  - `bash scripts/smoke-app-target.sh` przeszedł:
    `Recorduck app smoke test passed`.
  - Po dodaniu maskotki do UI `bash scripts/test-fast` przeszedł:
    `TestResults/20260710-114443-45389-Fast.xcresult`.
  - Po dodaniu maskotki do UI `bash scripts/test-all` przeszedł:
    - `Fast passed (118 tests)`:
      `TestResults/20260710-123502-58673-Fast.xcresult`;
    - `Integration passed (15 tests)`:
      `TestResults/20260710-123502-58673-Integration.xcresult`;
    - `ML passed (1 tests)`:
      `TestResults/20260710-123502-58673-ML.xcresult`;
    - narzędzia Python: `Ran 8 tests ... OK`.
- Poprawiono feedback przy próbie startu bez aktywnego źródła audio: menu
  wraca do stanu `Nie rozpoczęto nagrywania`, przycisk stop pozostaje
  wyłączony, a aplikacja pokazuje alert z przyczyną błędu. README opisuje,
  że test bez aktywnego Meet/Chrome/Teams/Zoom nie tworzy sesji ani plików.
- Walidacja po poprawce feedbacku startu: `bash scripts/test-fast` przeszedł:
  `TestResults/20260710-214640-80827-Fast.xcresult`.
- `bash scripts/smoke-app-target.sh` przeszedł po poprawce feedbacku startu:
  `Recorduck app smoke test passed`.

### Ustawienia folderu transkrypcji

- Dodano okno `Ustawienia...` otwierane z menu status itemu Recorduck.
- Ustawienia pokazują aktualny folder transkrypcji, pozwalają wybrać nowy
  katalog przez `NSOpenPanel`, otworzyć folder w Finderze i przywrócić
  domyślny zapis w Application Support.
- Wybór folderu używa istniejącego `DestinationFolderBookmarkStore` i
  security-scoped bookmarka.
- `ManualRecordingController` rozwiązuje bookmark przy starcie nowej sesji i
  tworzy katalog sesji bezpośrednio pod wybranym folderem. Aktywna sesja
  zachowuje własny `FileSessionStore`, więc zmiana ustawienia nie przenosi
  trwającego nagrania.
- Dodano inicjalizator `FileSessionStore(sessionsDirectory:)` oraz test
  potwierdzający zapis sesji bezpośrednio pod wskazanym katalogiem.
- Walidacja:
  - `xcodegen generate --spec project.yml --project . --project-root . --quiet`;
  - `Fast passed (118 tests)`:
    `TestResults/20260710-024601-34937-Fast.xcresult`;
  - `Integration passed (15 tests)`:
    `TestResults/20260710-024601-34937-Integration.xcresult`;
  - `ML passed (1 tests)`:
    `TestResults/20260710-024601-34937-ML.xcresult`;
  - narzędzia Python: `Ran 8 tests ... OK`;
  - `Recorduck app smoke test passed`.

## 2026-07-09

### GitHub README

- Dodano glowny `README.md` jako opis aplikacji na GitHub:
  czym jest Recorduck, jak dziala przeplyw nagrywania, jak uruchomic lokalny
  build, jak dziala Meet launcher, jak odpalic testy oraz jakie sa aktualne
  ograniczenia MVP.
- Rozszerzono `.gitignore`, zeby nie publikowac lokalnych artefaktow builda,
  paczek `.app`, logow, `.DS_Store`, `.xcresult`, modeli i cache Pythona.
- Walidacja: zmiana dokumentacyjna, bez uruchamiania testow kodu.

### Recorduck rebrand

- Zmieniono nazwę produktu użytkowego z Nagrywacz na Recorduck:
  `PRODUCT_NAME=Recorduck`, `CFBundleDisplayName=Recorduck` i bundle ID
  `pl.jakubjeziorny.Recorduck`.
- Dodano ikonę aplikacji `NagrywaczApp/Resources/Recorduck.icns` z kaczką i
  kropką nagrywania oraz zmieniono ikonę menu bar na wariant kaczka + record.
- Ustawiono `recorduck://` jako kanoniczny URL scheme. `nagrywacz://` zostaje
  obsługiwany jako alias kompatybilności dla istniejących linków.
- Domyślny katalog Application Support zmieniono na
  `~/Library/Application Support/Recorduck`.
- Zaktualizowano nazwy użytkowe w menu status itemu, opisach uprawnień,
  identyfikatorach XPC/HAL, testach i smoke scriptach.
- Rozszerzenie Chrome przeniesiono z `ChromeExtension/MeetNagrywacz` do
  `ChromeExtension/MeetRecorduck`; przycisk Meet uruchamia teraz
  `recorduck://start-meet`.
- Dokumentacja architektury i lista wykonawcza opisują nową nazwę produktu,
  przy zachowaniu technicznych nazw targetów/modułów `Nagrywacz*` do osobnej
  migracji.
- Poprawiono `FileSessionStoreTests`, żeby domyślny katalog Application
  Support oczekiwał `Recorduck`.
- Dodano osobny scheme `Fast` i zmieniono `scripts/test-lane.sh`, żeby lane
  `fast` budował tylko `NagrywaczTests` zgodnie z `Fast.xctestplan`, bez
  niepotrzebnego budowania ML/integration/hardware fixture’ów.
- Walidacja zakończona:
  - `xcodegen generate --spec project.yml --project . --project-root . --quiet`;
  - `plutil -lint NagrywaczApp/Resources/Info.plist`;
  - `python3 -m json.tool ChromeExtension/MeetRecorduck/manifest.json`;
  - `node --check ChromeExtension/MeetRecorduck/content.js`;
  - `iconutil -c iconset NagrywaczApp/Resources/Recorduck.icns`;
  - `bash -n` dla smoke scriptów i `scripts/test-lane.sh`;
  - `Fast passed (117 tests)`:
    `TestResults/20260709-213338-3209-Fast.xcresult`;
  - `Recorduck app smoke test passed`;
  - finalny smoke `/Users/jakubjeziorny/Applications/Recorduck.app` zwrócił
    marker `status-item-created`;
  - targeted `rg` nie znajduje starego user-facing brandingu w kodzie,
    skryptach i testach poza celowym aliasem `nagrywacz://`.
- Zbudowano lokalną paczkę do ręcznego testu:
  `/Users/jakubjeziorny/Applications/Recorduck.app`. Build przeszedł z
  ad-hoc signingiem, `codesign --verify --deep --strict` przeszedł,
  LaunchServices zarejestrował `pl.jakubjeziorny.Recorduck`, `recorduck://`
  i kompatybilny alias `nagrywacz://`.
- Ograniczenie: w trakcie walidacji pliki w katalogu Desktop były okresowo
  ewakuowane przez iCloud/FileProvider jako `dataless`; źródła trzeba było
  zmaterializować i część przebiegów wykonać z lokalnej kopii w `/tmp`.

### Menu bar

- Zastąpiono systemowy symbol `record.circle` własną ikoną status itemu
  rysowaną w `StatusItemController`: obrys nagrywania, fala audio w formie
  litery `N` i mały punkt record.
- Ikona pozostaje template image, więc zachowuje natywny tint menu bar i
  czerwone zabarwienie w stanie aktywnego nagrywania.
- Walidacja: `bash scripts/smoke-app-target.sh` przeszedł.

### Google Meet launcher

- Dodano URL scheme `nagrywacz://` oraz deep linki:
  - `nagrywacz://start-meet` uruchamia nagrywanie źródła Google
    Meet/Chrome;
  - `nagrywacz://stop` zatrzymuje aktywne nagranie.
- Parser deep linków umieszczono w `NagrywaczCore` i pokryto testami
  jednostkowymi wariantów start/stop oraz odrzucania obcych URL-i.
- Dodano akcję `Start Meet/Chrome` w menu status itemu.
- Start Meet/Chrome preferuje źródło `Google Chrome` i przez krótki czas
  czeka na aktywny dźwięk, żeby dało się uzbroić nagrywanie z lobby Meet
  przed dołączeniem do rozmowy.
- Dodano lokalne rozszerzenie Chrome `ChromeExtension/MeetNagrywacz`,
  które wstrzykuje przycisk `Start Nagrywacz` na `meet.google.com` i odpala
  `nagrywacz://start-meet`.
- Rozszerzono `scripts/smoke-app-target.sh` o walidację rejestracji URL
  scheme w bundle.
- Walidacja:
  - `Fast passed (117 tests)`:
    `TestResults/20260709-014239-39292-Fast.xcresult`;
  - `plutil -lint NagrywaczApp/Resources/Info.plist`;
  - `python3 -m json.tool ChromeExtension/MeetNagrywacz/manifest.json`;
  - `node --check ChromeExtension/MeetNagrywacz/content.js`;
  - `bash -n scripts/smoke-app-target.sh`;
  - `bash scripts/smoke-app-target.sh`.
- Zbudowano lokalną paczkę do ręcznego testu:
  `/Users/jakubjeziorny/Applications/Nagrywacz.app`.
  Build przeszedł z ad-hoc signingiem, `codesign --verify --deep --strict`
  przeszedł, `nagrywacz://` jest zarejestrowany w LaunchServices, a smoke
  status itemu utworzył marker `status-item-created`. Próba Apple Development
  signing zatrzymała się na dostępie do keychain/certyfikatu, więc ręczna
  paczka nie ma TeamIdentifier ani hardened runtime.

## 2026-07-07

### Xcode i signing

- Ustawiono `options.xcodeVersion: "15.4"` w `project.yml`, żeby projekt generowany przez XcodeGen miał stabilne metadane i poprawnie listował się w Xcode 26.6 / `xcodebuild -list`.
- Potwierdzono podpisany `Nagrywacz.app` z Apple Development i hardened runtime.
- Potwierdzono `codesign --verify --deep --strict` dla `Nagrywacz.app` oraz osadzonego `TranscriptionWorker.xpc`.

### Process Tap smoke

- Rozszerzono `scripts/smoke-process-tap-app.sh`:
  - obsługa `NAGRYWACZ_APP_PATH` do testowania aplikacji zbudowanej ręcznie w Xcode;
  - obsługa `NAGRYWACZ_PROCESS_TAP_SMOKE_RESULT_FILE` dla trwałego pliku wyniku;
  - wykrywanie Apple Development oraz opcjonalne `NAGRYWACZ_CODE_SIGN_IDENTITY` / `NAGRYWACZ_DEVELOPMENT_TEAM`;
  - fallback ad-hoc tylko do diagnostyki bez TCC.
- Podpisany `ProcessTapSmokeHarness` przeszedł dla procesu `afplay`:
  - `success=true`;
  - `privateTap=true`;
  - `muteBehavior=unmuted`;
  - `nonZeroAudio=true`.

### Meet / Chrome smoke

- Dodano tryb `meet-chrome` w `NagrywaczApp/Sources/ProcessTapSmokeHarness.swift`.
- Dodano `scripts/smoke-meet-process-tap.sh`.
- Skrypt uruchamia izolowany profil Google Chrome z lokalną stroną WebAudio imitującą Meet, grupuje aktywne procesy Chrome przez `AudioSourceGrouper` i sprawdza prywatny Process Tap.
- Test Meet/Chrome przeszedł na podpisanym `Nagrywacz.app`.
- Trwały wynik zapisano w `TestResults/Smoke/20260707-meet-process-tap-result.json`.
- Wynik:
  - `success=true`;
  - `mode=meet-chrome`;
  - `application=chrome`;
  - `privateTap=true`;
  - `muteBehavior=unmuted`;
  - `nonZeroAudio=true`;
  - `sourceProcessCount=1`;
  - `updateCount=0`.
- Ograniczenie: ten przebieg potwierdza przechwytywanie Chrome/Meet, ale nie potwierdza jeszcze dynamicznego dołączenia nowego HAL `AudioObjectID` w trakcie capture.
- Rozszerzono harness i `scripts/smoke-meet-process-tap.sh` o wariant wymuszający dynamiczną zmianę źródła:
  - `NAGRYWACZ_PROCESS_TAP_SMOKE_REQUIRE_UPDATE=1`;
  - `NAGRYWACZ_PROCESS_TAP_SMOKE_MINIMUM_DURATION_SECONDS=8`;
  - drugi niezależny profil Google Chrome startuje dopiero po rozpoczęciu capture;
  - walidacja wymaga `updateCount >= 1`, `sourceProcessCount >= 2` i co najmniej dwóch `sourceObjectIDs`.
- Realny dynamic-update smoke po ponownym podpisanym buildzie nie potwierdził zmiany źródła na Chrome 149 / Core Audio:
  - wynik: `TestResults/Smoke/20260707-meet-process-tap-dynamic-result.json`;
  - `success=false`;
  - `sourceProcessCount=1`;
  - `updateCount=0`;
  - błąd: `Process Tap did not deliver non-zero meet-chrome audio in time`.
- Rozdzielono `scripts/smoke-meet-process-tap.sh` na dwa tryby:
  - domyślny capture-only smoke, bez wymogu `updateCount`, dla stabilnego potwierdzenia Meet/Chrome;
  - opcjonalny dynamic-update smoke uruchamiany przez `NAGRYWACZ_MEET_REQUIRE_DYNAMIC_UPDATE=1`.
- Po rozdzieleniu trybów domyślny Meet/Chrome smoke ponownie przeszedł:
  - komenda: `NAGRYWACZ_MEET_PROCESS_TAP_RESULT_FILE="$PWD/TestResults/Smoke/20260707-meet-process-tap-capture-result.json" bash scripts/smoke-meet-process-tap.sh`;
  - wynik: `success=true`, `nonZeroAudio=true`, `requireUpdate=false`, `sourceProcessCount=1`;
  - plik: `TestResults/Smoke/20260707-meet-process-tap-capture-result.json`.
- Wniosek roboczy: drugi niezależny profil Chrome nie wymusza na tej konfiguracji drugiego HAL `AudioObjectID`; potrzeba innego scenariusza do zamknięcia dynamic update.

### Testy

- `bash -n scripts/smoke-meet-process-tap.sh scripts/smoke-process-tap-app.sh` przechodzi po rozdzieleniu trybów Meet/Chrome.
- `NagrywaczApp smoke test passed`.
- `Fast passed (64 tests)` po wariancie dynamicznym Meet/Chrome: `TestResults/20260707-032414-16079-Fast.xcresult`.
- Dodano testy `AudioCaptureSmokeResultTests` dla prywatnościowo bezpiecznego JSON smoke mikrofonu.
- `Fast passed (66 tests)` po dodaniu wyniku smoke mikrofonu: `TestResults/20260707-121746-30251-Fast.xcresult`.
- `scripts/smoke-app-target.sh` przechodzi po dodaniu `MicrophoneSmokeHarness`.
- `bash -n scripts/smoke-microphone-app.sh` przechodzi.
- `scripts/smoke-microphone-app.sh` przechodzi realny smoke mikrofonu:
  `TestResults/Smoke/20260707-microphone-result.json`.
- Wcześniej w tej samej sesji potwierdzone:
  - `Integration passed (11 tests)`;
  - `ML passed (1 test)`;
  - `Python tools: 8 tests OK`;
  - `Hardware passed (4 tests)`;
  - `Process Tap app smoke test passed`.

### Dokumentacja i zasady pracy

- Zaktualizowano `TODO.md` dla XcodeGen, Process Tap, Meet/Chrome smoke oraz Gate 1.
- Dodano `AGENTS.md` z zasadą: każda zmiana musi być udokumentowana przed finalnym raportem.

### Domenowy model sesji

- Dodano architektoniczną maszynę `RecordingState`:
  - stany: `idle`, `preparing`, `recording`, `finalizing`,
    `finalizingPartial`, `blocked`, `queued`;
  - jawna macierz legalnych przejść;
  - API: `canTransition`, `transitioned` i mutating `transition`.
- Dodano architektoniczną maszynę `ProcessingState`:
  - stany: `pending`, `downloadingModel`, `transcribing`, `diarizing`,
    `composing`, `exporting`, `paused`, `completed`, `failed`;
  - jawne przejścia dla happy path, pause/resume i retry po błędzie.
- Dodano wersjonowane modele domenowe w `NagrywaczCore`:
  - `RecordingSession`;
  - `AudioSource`;
  - `AudioDevice`;
  - `AudioTrack`;
  - konfigurację `RecordingSession.ProcessingConfiguration`.
- Rozszerzono `ModelPreset` o stabilne właściwości lokalnego przetwarzania:
  `isLocal`, `expectedMemoryFootprintMegabytes` i `displayName`.
- Dodano testy TDD:
  - `DomainStateMachineTests`;
  - `RecordingSessionModelTests`.
- RED:
  - `Fast` najpierw nie kompilował się przez brak typów/przejść D2.1:
    `TestResults/20260707-133146-72245-Fast.xcresult`;
  - po implementacji testy funkcjonalne przeszły, ale coverage Core spadł
    do `68.66%`, więc testy kontraktowe zostały rozszerzone.
- GREEN:
  - `Fast passed (79 tests)`: `TestResults/20260707-133919-76878-Fast.xcresult`;
  - `Integration passed (13 tests)`: `TestResults/20260707-133955-77412-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`.
- Domknięto protokoły D2.1:
  - istniejące `SystemAudioCapturing` i `MicrophoneCapturing` pozostają w
    `NagrywaczAudio`, bo zależą od audio ring bufferów;
  - dodano `SessionStoring`, `ModelManaging`, `TranscriptionEngine` i
    `ProcessingQueue` w `NagrywaczCore`;
  - dodano lekkie payloady domenowe: `SessionJournalEvent`, `ModelStatus`,
    `ModelDescriptor`, `ModelDownloadProgress`, `TranscriptionRequest`,
    `TranscriptionResult`, `TranscriptionSegment`, `ProcessingRequest`,
    `ProcessingProgress` i `ProcessingResult`.
- Dodano `DomainProtocolContractTests`, które implementują wszystkie nowe
  protokoły na fake’ach/in-memory aktorach bez importów UI, Core Audio ani ML.
- RED:
  - `Fast` najpierw nie kompilował się przez brak protokołów/payloadów D2.1:
    `TestResults/20260707-134442-80432-Fast.xcresult`.

### Trwały storage sesji

- Dodano `FileSessionStore` w `NagrywaczCore`:
  - tworzy strukturę `Sessions/<UUID>/session.json`,
    `Sessions/<UUID>/journal.ndjson`, `Sessions/<UUID>/mic/` i
    `Sessions/<UUID>/remote/`;
  - zapisuje i odczytuje manifest `session.json` z `schemaVersion = 1`;
  - zgłasza kontrolowane błędy dla brakującego, uszkodzonego albo
    nieobsługiwanego manifestu;
  - skanuje odzyskiwalne sesje niebędące w stanie `idle`, sortując je po
    `startedAt` i UUID.
- Dodano append-only `journal.ndjson`:
  - każde zdarzenie jest zapisywane jako pojedyncza linia JSON;
  - plik jest synchronizowany po dopisaniu;
  - wolnotekstowe pole `message` jest redagowane przed zapisem, żeby log
    techniczny nie utrwalał audio, transkrypcji ani nazw uczestników.
- Dodano `POSIXAtomicFileWriter`:
  - zapisuje przez ukryty plik `.partial`;
  - wykonuje `fsync` danych, `rename` i `fsync` katalogu;
  - usuwa plik tymczasowy po błędach zapisu;
  - ma testy fault injection dla błędów `open`, `rename` i writerów
    wstrzykniętych do `FileSessionStore`.
- Dodano `FileSessionStoreTests` obejmujące:
  - layout katalogu sesji;
  - round-trip manifestu;
  - prywatnościową redakcję journala;
  - puste i uszkodzone journale;
  - brakujące, uszkodzone i nieobsługiwane manifesty;
  - odzyskiwalne sesje;
  - domyślny katalog Application Support;
  - walidację `..`, symlink escape i obcej ścieżki spoza storage.
- Dodano publiczny walidator
  `FileSessionStore.validatedCanonicalStorageURL(_:)`:
  - zwraca kanoniczny URL tylko dla ścieżek pozostających pod
    `Sessions/`;
  - odrzuca traversal przez `..`;
  - odrzuca symlinki prowadzące poza katalog sesji;
  - odrzuca ścieżki spoza storage;
  - rozwiązuje najgłębszy istniejący przodek, więc działa dla nowych
    segmentów, które jeszcze nie istnieją na dysku.
- Domknięto rotację segmentów CAF:
  - `DualTrackCAFSegmentWriter` pozostaje przy domyślnym limicie
    `60 * 16_000` ramek, czyli 60 sekund przy docelowym PCM 16 kHz;
  - ścieżka mikrofonu zapisuje segmenty do `mic/`, zgodnie z layoutem
    `FileSessionStore`;
  - zamknięty segment nie jest ponownie modyfikowany po rotacji;
  - test integracyjny sprawdza segmenty `960_000` i `1_000` ramek po
    przekroczeniu granicy 60 sekund.
- RED:
  - `Fast` najpierw nie kompilował się przez brak `FileSessionStore` i
    `AtomicFileWriting`:
    `TestResults/20260708-161807-84953-Fast.xcresult`;
  - po pierwszej implementacji testy funkcjonalne przeszły, ale coverage
    `libNagrywaczCore.a` wyniosło `89.96%` przy wymaganym progu `90%`:
    `TestResults/20260708-162010-85924-Fast.xcresult`;
  - walidacja ścieżek najpierw nie kompilowała się przez brak publicznego
    kontraktu:
    `TestResults/20260708-162839-93301-Fast.xcresult`;
  - potem test wykrył, że symlink do katalogu z nieistniejącym jeszcze
    plikiem końcowym nie był rozwiązywany:
    `TestResults/20260708-163010-93995-Fast.xcresult`;
  - rotacja CAF wykryła niespójny layout `microphone/` zamiast `mic/`
    oraz brak pliku pod oczekiwaną ścieżką sesji:
    `TestResults/20260708-163852-1988-Integration.xcresult`.
- GREEN:
  - `Fast passed (93 tests)`:
    `TestResults/20260708-162320-87925-Fast.xcresult`;
  - `Integration passed (13 tests)`:
    `TestResults/20260708-162357-88470-Integration.xcresult`;
  - `Fast passed (94 tests)` po walidacji ścieżek:
    `TestResults/20260708-163148-95404-Fast.xcresult`;
  - `Integration passed (13 tests)` po walidacji ścieżek:
    `TestResults/20260708-163411-96404-Integration.xcresult`;
  - `Integration passed (14 tests)` po rotacji CAF:
    `TestResults/20260708-164024-2953-Integration.xcresult`;
  - `Fast passed (94 tests)` po rotacji CAF:
    `TestResults/20260708-164057-3388-Fast.xcresult`;
  - `NagrywaczApp smoke test passed`.
- D2.2 nie ma już otwartych zadań checklisty; otwarte pozostają gate’y
  zależne od pełnego recovery i fault injection.

### RecoveryCoordinator

- Dodano `RecoveryCoordinator` w `NagrywaczCore`:
  - skanuje `SessionStoring.recoverableSessions()`;
  - zwraca niemutujący `RecoveryScanResult`;
  - klasyfikuje decyzje jako `RecoverableSession` albo
    `UnrecoverableSession`;
  - nie importuje UI, audio ani ML.
- Dodano jawne akcje recovery:
  - `recording` → `finalizeAsPartial`;
  - `finalizing` → `resumeFinalization`;
  - `finalizingPartial` → `resumePartialFinalization`;
  - `queued` → `resumeProcessing`.
- Dodano jawne powody odrzucenia:
  - `idle` → `notInterrupted`;
  - `preparing` → `interruptedBeforeRecordingStarted`;
  - `blocked` → `blockedBeforeRecordingStarted`.
- Dodano `RecoveryCoordinatorTests`:
  - klasyfikacja wszystkich stanów `RecordingState`;
  - pusty skan;
  - propagacja błędu storage.
- RED:
  - brak `RecoveryCoordinator` i typów decyzji:
    `TestResults/20260708-164507-7052-Fast.xcresult`;
  - poprawka testu wymagana po ograniczeniu Swift 6 dla porównywania tablic
    tuple’i:
    `TestResults/20260708-164651-7873-Fast.xcresult`.
- GREEN:
  - `Fast passed (97 tests)`:
    `TestResults/20260708-164731-8378-Fast.xcresult`;
  - `Integration passed (14 tests)`:
    `TestResults/20260708-164810-8903-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`.
- D2.3 pozostaje domknięte funkcjonalnie po dodaniu bookmarków folderu
  docelowego w kolejnej sekcji.
- GREEN po protokołach:
  - `Fast passed (84 tests)`: `TestResults/20260707-134612-81163-Fast.xcresult`;
  - `Integration passed (13 tests)`: `TestResults/20260707-134802-82562-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`.

### Walidacja segmentów recovery

- Rozszerzono `RecoveryCoordinator` o opcjonalne zależności
  `RecordingSegmentCataloging` i `RecordingSegmentValidating`.
- Dodano typy kontraktu recovery segmentów:
  - `RecordingSegment`;
  - `RecordingSegmentValidation`;
  - `RecordingSegmentInvalidReason`;
  - `ValidatedRecordingSegment`;
  - `DiscardedRecordingSegment`.
- `RecoveryDecision`, `RecoverableSession` i `UnrecoverableSession`
  przenoszą teraz listy poprawnych oraz odrzuconych segmentów.
- `FileSessionStore` kataloguje segmenty `.caf` zapisane w katalogach
  `mic/` i `remote/`, sortuje je deterministycznie, parsuje indeksy
  `segment-000000.caf` i waliduje kanoniczne ścieżki każdego pliku.
- Dodano `CAFRecordingSegmentValidator` w `NagrywaczAudioHAL`, który
  klasyfikuje realne pliki CAF przez `AVAudioFile` jako poprawne,
  puste albo nieczytelne.
- Zachowanie recovery:
  - uszkodzony segment na ogonie ścieżki jest odrzucany, a akcja recovery
    przechodzi do trybu partial;
  - uszkodzony segment zamknięty, po którym istnieje kolejny segment tej
    samej ścieżki, odrzuca sesję jako `corruptClosedSegment`;
  - wcześniejsze poprawne segmenty zostają zachowane w `validSegments`.
- Zaktualizowano zależności XcodeGen:
  - `NagrywaczAudioHAL` linkuje bezpośrednio `NagrywaczCore`;
  - `NagrywaczHardwareTests` linkuje bezpośrednio `NagrywaczCore`, żeby
    testy HAL dostawały symbole kontraktów recovery przy statycznym linku.
- Naprawiono błąd w `POSIXAtomicFileWriter`: ścieżka błędu nie zamyka już
  ponownie deskryptora po udanym `close`, co mogło powodować wyścig między
  równoległymi testami i fałszywe błędy `close failed: 9`.
- RED:
  - brak typów walidacji segmentów:
    `TestResults/20260708-173701-21953-Fast.xcresult`;
  - brak bezpośredniego linku `NagrywaczCore` dla testów HAL:
    `TestResults/20260708-174158-23920-Fast.xcresult`;
  - coverage `libNagrywaczCore.a` spadło do `87.18%` przy progu `90%`:
    `TestResults/20260708-174428-24925-Fast.xcresult`;
  - równoległe testy ujawniły podwójne zamknięcie deskryptora w error path
    `POSIXAtomicFileWriter`:
    `TestResults/20260708-174612-26503-Fast.xcresult`.
- GREEN:
  - `Fast passed (101 tests)`:
    `TestResults/20260708-174731-27466-Fast.xcresult`;
  - `Integration passed (15 tests)`:
    `TestResults/20260708-175114-28931-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`.

### Security-scoped bookmark folderu docelowego

- Dodano `DestinationFolderBookmarkStore` w `NagrywaczCore`.
- Store zapisuje bookmark folderu docelowego do
  `Preferences/destination-folder.bookmark` pod Application Support.
- Bookmark jest tworzony z opcją `.withSecurityScope`, żeby zachować
  możliwość późniejszego App Sandboxingu bez zmiany kontraktu storage.
- Store:
  - odrzuca brakujące ścieżki jako `folderDoesNotExist`;
  - odrzuca zwykłe pliki jako `notAFolder`;
  - atomowo zapisuje i zastępuje poprzedni bookmark;
  - odczytuje bookmark po utworzeniu nowej instancji store;
  - zwraca flagę `isStale`;
  - usuwa bookmark przez `clear`;
  - zwraca kontrolowany błąd `corruptBookmark` dla uszkodzonego pliku.
- Dodano `DestinationFolderBookmarkStoreTests` dla braku bookmarka,
  restartu store, zastąpienia folderu, walidacji wejść, uszkodzonego
  bookmarka i czyszczenia.
- Gate 2 został domknięty w `TODO.md` po spełnieniu checklisty storage,
  recovery, walidacji ścieżek, fault injection i folderu docelowego.
- RED:
  - brak `DestinationFolderBookmarkStore` i błędów store:
    `TestResults/20260708-231939-69634-Fast.xcresult`.
- GREEN:
  - `Fast passed (107 tests)`:
    `TestResults/20260708-232223-70841-Fast.xcresult`;
  - `Integration passed (15 tests)`:
    `TestResults/20260708-232306-71387-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`.

### PermissionCoordinator i pierwsze menu aplikacji

- Dodano `PermissionCoordinator` w `NagrywaczCore`.
- Dodano `PermissionSnapshot` z deterministyczną listą uprawnień
  requestowalnych i blokujących.
- Dodano `PermissionRemediation` oraz mapowanie:
  - `notDetermined` → `requestInApp`;
  - `denied` → `openSystemSettings`;
  - `restricted` → `unavailable`;
  - `authorized` → `none`.
- Dodano `PermissionCoordinatorTests` dla agregacji statusów, mapowania UI,
  requestowania wyłącznie statusu `notDetermined` oraz warunku pełnej
  autoryzacji.
- Dodano `MacCapturePermissionAuthorizer` w aplikacji:
  - mikrofon używa `AVAudioApplication.shared.recordPermission`;
  - request mikrofonu używa `AVAudioApplication.requestRecordPermission`;
  - system audio jest tymczasowo raportowane jako sprawdzane przy starcie
    nagrania, bo publiczne API statusu TCC dla Process Tap nie jest
    równoważne mikrofonowi.
- Rozbudowano `StatusItemController`:
  - realne menu `NSStatusItem`;
  - status gotowości;
  - status mikrofonu;
  - opis statusu dźwięku systemowego;
  - akcja request uprawnień;
  - quit.
- RED:
  - brak `PermissionCoordinator`, `PermissionSnapshot` i `remediation`:
    `TestResults/20260708-232630-76059-Fast.xcresult`;
  - app smoke wykrył błąd Swift 6: zbędne `await` przy MainActor w
    `StatusItemController`.
- GREEN:
  - `Fast passed (111 tests)`:
    `TestResults/20260708-232748-76773-Fast.xcresult`;
  - `Fast passed (111 tests)` po podpięciu menu:
    `TestResults/20260708-233006-79543-Fast.xcresult`;
  - `NagrywaczApp smoke test passed`.

### AudioSourceResolver, ręczny Start/Stop i poprawka pipeline

- Dodano `AudioSourceResolver` w `NagrywaczAudioHAL`.
- Resolver:
  - używa `AudioHardwareProcessEnumerating`;
  - grupuje aktywne procesy przez `AudioSourceGrouper`;
  - propaguje błędy enumeracji;
  - ma testy dla Chrome helperów, Zoom oraz błędów HAL.
- Rozbudowano menu `NSStatusItem`:
  - `Start nagrywania`;
  - `Stop nagrywania`;
  - ręczne `Odśwież źródła`;
  - lista aktywnych źródeł audio;
  - czerwony tint ikony podczas nagrywania.
- Dodano `ManualRecordingController` w aplikacji.
- Minimalny manualny przepływ:
  - wybiera pierwsze aktywne źródło audio;
  - tworzy `RecordingSession` w `FileSessionStore`;
  - zapisuje `recordingStarted`, `recordingStopped` i `processingQueued`
    w journalu;
  - uruchamia `AVAudioEngineMicrophoneCapture`;
  - uruchamia prywatny `PrivateProcessTapCapture`;
  - spina dwa `SPSCAudioRingBuffer`;
  - drenuje do `DualTrackAudioPipeline`;
  - finalizuje segmenty CAF w `mic/` i `remote/`;
  - kończy sesję w stanie `queued`.
- `smoke-dual-track-app.sh` wykrył realny błąd
  `placementFrameCountMismatch` przy przepływie mikrofon + Process Tap.
- Przyczyna: `AudioTrackTimeline` liczył długość pakietu po resamplingu
  matematycznie, a `AVAudioConverter` może zwrócić faktycznie inną liczbę
  ramek dla danego pakietu.
- Poprawka:
  - `AudioTrackTimeline.place` dostał overload `outputFrameCount`;
  - `DualTrackAudioPipeline` przekazuje faktyczny `converted.frameCount`;
  - test `explicitConvertedFrameCountDrivesPlacementLength` pilnuje, że
    timeline używa realnej długości po konwersji.
- RED:
  - brak `AudioSourceResolver`:
    `TestResults/20260708-233404-82990-Fast.xcresult`;
  - `smoke-dual-track-app.sh` przed poprawką kończył się błędem
    `placementFrameCountMismatch`.
- GREEN:
  - `Fast passed (113 tests)` po resolverze:
    `TestResults/20260708-233604-83894-Fast.xcresult`;
  - `Fast passed (113 tests)` po ręcznym Start/Stop:
    `TestResults/20260708-234132-87882-Fast.xcresult`;
  - `Fast passed (114 tests)` po poprawce timeline/pipeline:
    `TestResults/20260708-234744-92458-Fast.xcresult`;
  - `Integration passed (15 tests)`:
    `TestResults/20260708-234955-93973-Integration.xcresult`;
  - `NagrywaczApp smoke test passed`;
  - `Dual-track app smoke test passed`.

### Mikrofon smoke

- Dodano `AudioCaptureSmokeResult` w `NagrywaczAudio`:
  - wynik jest `Codable`, `Equatable`, `Sendable`;
  - zawiera tylko metryki i timestampy;
  - nie zawiera PCM ani treści audio.
- Dodano `MicrophoneSmokeHarness` w aplikacji DEBUG:
  - aktywowany przez `NAGRYWACZ_MICROPHONE_SMOKE_RESULT`;
  - korzysta z `AVAudioEngineMicrophoneCapture`;
  - czyta z `SPSCAudioRingBuffer`;
  - zapisuje JSON z pierwszym poprawnym pakietem i metrykami.
- Dodano `scripts/smoke-microphone-app.sh`:
  - buduje albo uruchamia podpisany `Nagrywacz.app`;
  - obsługuje `NAGRYWACZ_APP_PATH`, `NAGRYWACZ_MICROPHONE_SMOKE_RESULT_FILE`, `NAGRYWACZ_MICROPHONE_SMOKE_DURATION_SECONDS` i `NAGRYWACZ_MICROPHONE_SMOKE_DEVICE_ID`;
  - domyślnie używa `NAGRYWACZ_MICROPHONE_SMOKE_SIGNING=ad-hoc`, z opcjonalnym `development`;
  - waliduje `success=true`, dodatni sample rate, channel count, frame count, host time, byte count i `writtenBufferCount`.
- Pierwsza próba realnego smoke zatrzymała się na development signing:
  Xcode nie znalazł certyfikatu `Mac Development` z kluczem prywatnym dla
  team ID `VNTJFJM92H`. Skrypt został poprawiony tak, żeby mikrofonowy smoke
  nie był blokowany przez development signing.
- Realny smoke mikrofonu przeszedł po poprawce:
  - komenda: `NAGRYWACZ_MICROPHONE_SMOKE_RESULT_FILE="$PWD/TestResults/Smoke/20260707-microphone-result.json" bash scripts/smoke-microphone-app.sh`;
  - wynik: `success=true`, `sampleRate=48000`, `channelCount=1`, `frameCount=4800`, `byteCount=19200`, `droppedBufferCount=0`;
  - plik: `TestResults/Smoke/20260707-microphone-result.json`.
- Do zamknięcia zadania mikrofonu pozostaje powtórzenie smoke dla AirPods oraz mikrofonu USB.

### Dual-track audio pipeline

- Dodano `DualTrackAudioPipeline` w `NagrywaczAudioHAL`:
  - drenuje osobne `SPSCAudioRingBuffer` dla mikrofonu i remote audio;
  - konwertuje pakiety poza callbackiem przez `PCM16kMonoConverter`;
  - mapuje pakiety na wspólną oś przez `AudioTrackTimeline`;
  - zapisuje osobne segmenty CAF przez `DualTrackCAFSegmentWriter`;
  - raportuje metryki ring bufferów po drenażu.
- Dodano `DualTrackAudioPipelineIntegrationTests`:
  - potwierdza, że mikrofon i remote trafiają na jedną oś 16 kHz;
  - potwierdza wypełnienie ciszą ścieżki spóźnionej o 10 ms;
  - potwierdza błąd `DualTrackAudioPipelineError.packetTooLarge` przy zbyt małym buforze drenażu.
- RED: integration lane najpierw nie kompilował się przez brak `DualTrackAudioPipeline`.
- GREEN:
  - `Integration passed (13 tests)`: `TestResults/20260707-125752-48888-Integration.xcresult`;
  - `Fast passed (66 tests)`: `TestResults/20260707-125822-49345-Fast.xcresult`.
- Dodano `DualTrackPipelineSmokeResult`:
  - JSON smoke zawiera tylko metryki, ścieżki segmentów i status;
  - nie zawiera PCM, audio ani transkrypcji;
  - sukces wymaga pakietów i segmentów dla mikrofonu oraz remote audio,
    bez dropped buffers.
- Dodano regresje TDD `DualTrackPipelineSmokeResultTests`:
  - potwierdzają pozytywny wynik dla obu ścieżek;
  - potwierdzają bezpieczny prywatnościowo JSON;
  - potwierdzają błąd, gdy remote track nie powstaje.
- Dodano DEBUG `DualTrackPipelineSmokeHarness` w aplikacji:
  - aktywowany przez `NAGRYWACZ_DUAL_TRACK_SMOKE_RESULT`;
  - przechwytuje mikrofon przez `AVAudioEngineMicrophoneCapture`;
  - uruchamia kontrolowany proces `afplay` i próbuje przechwycić go przez
    prywatny Process Tap;
  - drenuje oba ring buffery przez `DualTrackAudioPipeline`;
  - zapisuje osobne segmenty CAF oraz wynik JSON.
- Dodano `scripts/smoke-dual-track-app.sh`:
  - obsługuje `NAGRYWACZ_APP_PATH` dla aplikacji zbudowanej ręcznie w Xcode;
  - domyślnie używa `NAGRYWACZ_DUAL_TRACK_SMOKE_SIGNING=ad-hoc`;
  - obsługuje opcjonalny `development` signing przez
    `NAGRYWACZ_CODE_SIGN_IDENTITY` i `NAGRYWACZ_DEVELOPMENT_TEAM`;
  - ma timeout builda przez
    `NAGRYWACZ_DUAL_TRACK_SMOKE_BUILD_TIMEOUT_SECONDS`;
  - waliduje dodatnie pakiety obu ścieżek, brak dropped buffers i istnienie
    segmentów CAF.
- Pierwsza próba realnego dual-track smoke w trybie `development` została
  przerwana przed uruchomieniem aplikacji: CLI build zatrzymał się na
  `codesign`/keychain. To nie potwierdza błędu pipeline’u audio; następny
  realny przebieg powinien użyć `NAGRYWACZ_APP_PATH` do appki zbudowanej
  w Xcode albo odblokowanego development signing.
- Walidacja po dodaniu dual-track smoke:
  - `bash -n scripts/smoke-dual-track-app.sh` przechodzi;
  - `NagrywaczApp smoke test passed`;
  - `Fast passed (68 tests)`: `TestResults/20260707-131833-62887-Fast.xcresult`;
  - `Integration passed (13 tests)`: `TestResults/20260707-131833-62889-Integration.xcresult`.
