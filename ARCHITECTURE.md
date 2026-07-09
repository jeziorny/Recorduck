# Recorduck — architektura aplikacji

Status: projekt architektury 1.0  
Platforma: macOS 14.2+, Apple Silicon (`arm64`)  
Tryb działania: lokalny, offline po pobraniu modeli  
Nazwa produktu: Recorduck. Techniczne targety i moduły źródłowe zachowują
prefiks `Nagrywacz*` do osobnej migracji nazw modułów.

## 1. Cel

Recorduck jest lekką aplikacją menu-bar, która:

- przechwytuje mikrofon oraz dźwięk wybranej aplikacji konferencyjnej;
- nie korzysta z funkcji nagrywania Meet, Teams ani Zoom;
- zapisuje nagranie lokalnie;
- po zakończeniu rozmowy wykonuje lokalną transkrypcję po polsku;
- rozdziela użytkownika od zdalnych rozmówców;
- eksportuje `nagranie.m4a`, `transkrypcja.md` i `metadata.json`;
- nie wymaga własnej biblioteki nagrań ani bazy danych.

Przeglądarka lub aplikacja konferencyjna nie otrzymuje platformowego zdarzenia „recording”. macOS nadal wymaga jawnych uprawnień do mikrofonu i przechwytywania audio systemowego. Architektura nie próbuje omijać zabezpieczeń systemu.

## 2. Cele jakościowe

Priorytety, w kolejności:

1. Brak utraty nagrania.
2. Małe zużycie zasobów podczas calla.
3. Szybki start i stop.
4. Dobra polska transkrypcja.
5. Pełne przetwarzanie lokalne.
6. Możliwość wymiany silnika ML bez zmiany aplikacji.

Poza zakresem MVP:

- nagrywanie ekranu;
- transkrypcja na żywo;
- biblioteka i wyszukiwarka nagrań;
- automatyczne streszczenia;
- synchronizacja z chmurą;
- pełny natywny host Chrome/automatyzacja przeglądarki;
- obsługa Maców z Intelem;
- Mac App Store.

## 3. Decyzje technologiczne

| Obszar | Decyzja |
|---|---|
| Język aplikacji | Swift 6 |
| UI | AppKit dla menu bar, SwiftUI dla onboardingu i ustawień |
| System audio | Core Audio Process Tap |
| Mikrofon | AVAudioEngine |
| DSP | AVAudioConverter i Accelerate/vDSP |
| Pliki robocze | segmentowane CAF, mono, PCM 16 kHz/16-bit |
| Plik końcowy | M4A/AAC mono |
| ASR | WhisperKit, domyślnie skompresowany Whisper Large v3 |
| Diarization | SpeakerKit/Pyannote Core ML |
| Izolacja ML | jednorazowy worker XPC |
| Stan trwały | manifesty JSON i pliki, bez bazy danych |
| Dystrybucja | Developer ID, hardened runtime, notarized DMG |

Rust nie jest częścią MVP. Większość pracy wykonują systemowe frameworki Apple i Core ML, więc warstwa Rust zwiększyłaby koszt integracji bez istotnego przyspieszenia. Granica `TranscriptionEngine` pozwala później podmienić WhisperKit na `whisper.cpp` przez interfejs C/C++.

## 4. Widok systemu

```mermaid
flowchart LR
    User["Użytkownik"] --> Shell["Recorduck\nNagrywaczApp menu bar"]

    Shell --> Permissions["PermissionCoordinator"]
    Shell --> Recording["RecordingCoordinator"]
    Shell --> Queue["ProcessingQueue"]

    Recording --> Resolver["AudioSourceResolver"]
    Resolver --> Tap["Core Audio Process Tap"]
    Recording --> Mic["AVAudioEngine"]
    Tap --> Timeline["AudioTimeline"]
    Mic --> Timeline
    Timeline --> Writer["SegmentWriter"]
    Writer --> Working["SessionStore\nApplication Support"]

    Queue --> Worker["TranscriptionWorker.xpc"]
    Working --> Worker
    Worker --> ASR["WhisperKit"]
    Worker --> Diarization["SpeakerKit"]
    Worker --> Composer["TranscriptComposer"]
    Composer --> Exporter["SessionExporter"]
    Exporter --> Output["Folder użytkownika"]

    Chrome["Chrome Extension"] -.-> Shell
```

## 5. Granice procesów

### 5.1. `NagrywaczApp`

Proces jest stale uruchomiony w menu bar. Odpowiada za:

- UI i globalny skrót;
- uprawnienia;
- wykrywanie źródła audio;
- przechwytywanie;
- zapis bezpiecznych plików roboczych;
- kolejkę zadań;
- pobieranie i wersjonowanie modeli;
- komunikację z workerem;
- eksport gotowych plików.

Proces główny nigdy nie ładuje modelu ML.

### 5.2. `TranscriptionWorker.xpc`

Worker jest uruchamiany tylko dla zadania przetwarzania. Odpowiada za:

- walidację plików wejściowych;
- dekodowanie segmentów audio;
- ASR;
- diarization;
- połączenie wypowiedzi;
- zwrócenie strukturalnego wyniku.

Modele są ładowane sekwencyjnie:

1. WhisperKit: transkrypcja mikrofonu i dźwięku zdalnego.
2. Zwolnienie modelu Whisper.
3. SpeakerKit: diarization wyłącznie dźwięku zdalnego.
4. Zwolnienie modelu SpeakerKit.
5. Scalanie wyników.

Nie należy ładować WhisperKit i SpeakerKit jednocześnie. Zmniejsza to szczytowe użycie pamięci kosztem niewielkiego wydłużenia przetwarzania.

Po zakończeniu zadania aplikacja zamyka połączenie XPC i zwalnia wszystkie referencje. Test wydajnościowy ma potwierdzić, że pamięć workera wraca do systemu. Jeśli system utrzymuje proces XPC z zaalokowanymi modelami, implementacja workera zostanie zamieniona na podpisany, jednorazowy helper uruchamiany przez `Process`, bez zmiany kontraktu.

### 5.3. Opcjonalny `ChromeNativeHost`

Nie wchodzi do MVP. W drugim etapie cienki helper Native Messaging może przekazywać:

- rozpoczęcie i zakończenie spotkania;
- tytuł spotkania;
- komendy start/stop;
- identyfikator karty.

Nie przechwytuje audio i nie zawiera logiki nagrywania.

## 6. Moduły i zależności

```text
NagrywaczApp
├── AppShell
├── Permissions
├── SourceDiscovery
├── AudioCapture
├── SessionCore
├── SessionStorage
├── ModelManager
├── WorkerClient
└── Export

TranscriptionWorker
├── WorkerService
├── AudioPreparation
├── WhisperEngine
├── SpeakerEngine
└── TranscriptComposer

Shared
├── Contracts
├── Models
└── Utilities
```

Zależności biegną do środka:

- UI zależy od protokołów domenowych, nie od Core Audio ani ML;
- `SessionCore` nie importuje AppKit;
- `Shared` nie importuje WhisperKit ani SpeakerKit;
- worker nie ma dostępu do mikrofonu ani systemowego audio;
- `Export` otrzymuje gotowy wynik, nie zna szczegółów ML.

## 7. Maszyny stanów

Nagrywanie i przetwarzanie są oddzielnymi maszynami stanów. Dzięki temu można rozpocząć nowy call, gdy poprzedni czeka na transkrypcję.

### 7.1. Nagrywanie

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> preparing: start
    preparing --> recording: tap + mic gotowe
    preparing --> blocked: brak uprawnień lub źródła
    recording --> finalizing: stop / źródło zniknęło
    recording --> finalizingPartial: urządzenie zmienione / brak miejsca
    finalizing --> queued: manifest zapisany
    finalizingPartial --> queued: odzyskiwalny fragment
    blocked --> idle: anuluj
    queued --> idle
```

### 7.2. Przetwarzanie

```mermaid
stateDiagram-v2
    [*] --> pending
    pending --> downloadingModel: brak modelu
    downloadingModel --> pending: model gotowy
    pending --> transcribing
    transcribing --> diarizing
    diarizing --> composing
    composing --> exporting
    exporting --> completed
    transcribing --> paused: rozpoczęto nowy call
    diarizing --> paused: rozpoczęto nowy call
    paused --> pending
    transcribing --> failed
    diarizing --> failed
    exporting --> failed
    failed --> pending: retry
```

## 8. Przechwytywanie audio

### 8.1. Źródło systemowe

`AudioSourceResolver`:

1. Odczytuje aktywne procesy audio z Core Audio HAL.
2. Grupuje proces główny i helpery po aplikacji nadrzędnej/bundle ID.
3. Preferuje aktywne źródła z listy Meet/Chrome, Teams i Zoom.
4. Przy niejednoznaczności pokazuje wybór w menu bar.
5. Przekazuje zestaw `AudioObjectID` do prywatnego, niemutującego Process Tap.

Tap musi być:

- prywatny;
- `CATapUnmuted`;
- ograniczony do wybranej grupy procesów;
- aktualizowany, jeśli aplikacja uruchomi nowy proces audio.

### 8.2. Mikrofon

`MicrophoneCapture` korzysta z `AVAudioEngine.inputNode`. Identyfikator urządzenia oraz format wejściowy są zapisane w manifeście sesji.

Zmiana urządzenia podczas calla:

1. Zatrzymuje oba źródła.
2. Oznacza sesję jako `partial`.
3. Finalizuje poprawnie zapisane segmenty.
4. Pokazuje komunikat z możliwością rozpoczęcia nowego nagrania.

Nie próbujemy automatycznie sklejać fragmentów z różnych zegarów urządzeń w MVP.

### 8.3. Ścieżka real-time

Callback audio może wyłącznie:

- odczytać timestamp;
- skopiować próbki do prealokowanego bufora pierścieniowego;
- zaktualizować licznik przepełnień.

W callbacku zabronione są:

- operacje plikowe;
- alokacje zależne od wielkości bufora;
- logowanie;
- Swift Concurrency;
- dekodowanie i ML;
- aktualizacja UI.

Dedykowana kolejka writer:

1. Pobiera bufory.
2. Normalizuje timestamp do wspólnego zegara hosta.
3. Konwertuje audio do mono 16 kHz/16-bit.
4. Uzupełnia krótkie luki ciszą.
5. Zapisuje segment CAF.

Mikrofon i dźwięk zdalny pozostają oddzielnymi ścieżkami.

## 9. Format sesji roboczej

Sesje robocze znajdują się w:

```text
~/Library/Application Support/Recorduck/Sessions/<UUID>/
├── session.json
├── journal.ndjson
├── mic/
│   ├── 000001.caf
│   └── 000002.caf
└── remote/
    ├── 000001.caf
    └── 000002.caf
```

Segment trwa maksymalnie 60 sekund. Zamknięty segment jest niemodyfikowalny. Awaria może uszkodzić najwyżej aktualnie otwarty segment.

Minimalny `session.json`:

```json
{
  "schemaVersion": 1,
  "id": "UUID",
  "state": "queued",
  "startedAt": "2026-07-06T12:30:00Z",
  "endedAt": "2026-07-06T13:15:00Z",
  "source": {
    "bundleIdentifier": "com.google.Chrome",
    "displayName": "Google Chrome"
  },
  "microphone": {
    "deviceUID": "UID",
    "displayName": "AirPods Pro"
  },
  "audio": {
    "sampleRate": 16000,
    "channelsPerTrack": 1,
    "format": "pcm_s16le"
  },
  "processing": {
    "locale": "pl-PL",
    "preset": "balanced",
    "attempt": 0
  }
}
```

`journal.ndjson` zapisuje tylko zdarzenia techniczne, bez treści audio i transkrypcji.

## 10. Kontrakt workera

Komunikacja XPC używa wersjonowanych struktur Codable zakodowanych jako `Data`. Nie przesyłamy obiektów frameworków ani buforów audio przez XPC.

```swift
@objc protocol TranscriptionWorkerProtocol {
    func process(
        request: Data,
        progress: @escaping (Data) -> Void,
        completion: @escaping (Data?, NSError?) -> Void
    )

    func cancel(jobID: NSUUID, completion: @escaping () -> Void)
}
```

Logiczne typy:

```swift
struct ProcessingRequest: Codable {
    let protocolVersion: Int
    let jobID: UUID
    let sessionID: UUID
    let sessionDirectory: URL
    let modelDirectory: URL
    let locale: String
    let preset: ModelPreset
}

enum ProcessingStage: String, Codable {
    case preparing
    case transcribingMicrophone
    case transcribingRemote
    case diarizing
    case composing
    case completed
}
```

Worker akceptuje wyłącznie kanoniczne ścieżki znajdujące się w katalogach aplikacji. Wszystkie dane wejściowe są walidowane.

## 11. Pipeline ML

### 11.1. Profil `balanced`

- ASR: `large-v3-v20240930_626MB`;
- język wymuszony na `pl`;
- dekodowanie deterministyczne;
- diarization: SpeakerKit/Pyannote;
- automatyczna liczba zdalnych rozmówców;
- brak widocznych timestampów w Markdown.

### 11.2. Profil `light`

Opcjonalny po MVP:

- `whisper.cpp` z modelem `base` lub skwantyzowanym `small`;
- SpeakerKit pozostaje bez zmian;
- mniejszy model i RAM kosztem dokładności.

### 11.3. Kolejność

1. Walidacja i logiczne połączenie segmentów.
2. Transkrypcja mikrofonu jako `self`.
3. Transkrypcja ścieżki zdalnej.
4. Diarization ścieżki zdalnej.
5. Przypisanie speakerów do segmentów ASR.
6. Połączenie obu osi czasu.
7. Łączenie sąsiednich wypowiedzi tego samego mówcy.
8. Lekka normalizacja interpunkcji bez zmiany treści.

Użytkownik mikrofonu zawsze otrzymuje etykietę `Ja`. Zdalni rozmówcy otrzymują stabilne w ramach sesji etykiety `Rozmówca 1`, `Rozmówca 2` itd.

## 12. ModelManager

Modele nie są częścią aplikacji.

```text
~/Library/Application Support/Recorduck/Models/
├── manifest.json
├── whisper/
│   └── large-v3-v20240930_626MB/
└── speakerkit/
    └── <wersja>/
```

Wymagania:

- pobieranie przez HTTPS;
- wznawianie transferu;
- weryfikacja SHA-256;
- sprawdzenie wolnego miejsca przed pobraniem;
- zapis do katalogu tymczasowego i atomowa zmiana nazwy;
- wersja aktywna wskazywana przez manifest;
- możliwość usunięcia i ponownego pobrania;
- działanie offline po ukończeniu pobrania;
- opcjonalny import lokalnego `modelpack` w przyszłości.

Do targetu aplikacji dodajemy tylko produkty `WhisperKit` i `SpeakerKit`, bez `ArgmaxOSS` umbrella i bez TTSKit.

## 13. Kolejka i priorytety

`ProcessingQueue` jest trwałą kolejką FIFO zapisaną w Application Support.

Zasady:

- maksymalnie jeden worker;
- nagrywanie zawsze ma priorytet;
- rozpoczęcie nowego nagrania prosi worker o anulowanie na granicy bieżącego kroku;
- wynik każdego ukończonego etapu/chunka jest zapisywany atomowo;
- przerwane zadanie wraca do `pending`;
- po zakończeniu calla kolejka wznawia pracę;
- worker ma QoS `utility`, capture ma QoS `userInitiated`.

MVP może początkowo wznawiać cały etap, zamiast pojedynczego chunka. Kontrakt i layout plików nie mogą jednak blokować checkpointów.

## 14. Eksport

Domyślny układ:

```text
<wybrany folder>/
└── 2026/
    └── 07/
        └── 06/
            └── 2026-07-06_14-30_Spotkanie/
                ├── nagranie.m4a
                ├── transkrypcja.md
                └── metadata.json
```

Tytuł jest opcjonalny i sanitizowany. Bez rozszerzenia Chrome domyślna nazwa to data, godzina i nazwa aplikacji.

Eksport:

1. Miksuje obie ścieżki z ogranicznikiem poziomu.
2. Koduje AAC mono.
3. Tworzy Markdown.
4. Tworzy techniczny JSON.
5. Zapisuje pliki z sufiksem `.partial`.
6. Synchronizuje i atomowo zmienia nazwy.
7. Dopiero wtedy oznacza zadanie jako `completed`.
8. Usuwa pliki robocze zgodnie z polityką retencji.

Przykładowy Markdown:

```markdown
# Spotkanie

- Data: 6 lipca 2026, 14:30
- Czas trwania: 45 min
- Źródło: Google Chrome

## Transkrypcja

**Ja:** Zaczynajmy.

**Rozmówca 1:** Jasne, mam trzy tematy.
```

## 15. UI

Stan bez nagrywania:

```text
Rozpocznij nagrywanie       ⌥⌘R
Źródło: Google Chrome        >
Mikrofon: AirPods Pro        >
──────────────────────────────
Otwórz folder nagrań
Ustawienia…
Zakończ
```

Stan nagrywania:

```text
● Nagrywanie 00:23:14
Zatrzymaj                   ⌥⌘R
──────────────────────────────
Źródło: Google Chrome
Mikrofon: AirPods Pro
```

Stan przetwarzania nie blokuje startu kolejnego nagrania. Ikona może pokazywać mały wtórny stan, ale bez animacji ciągłej.

Jednorazowy onboarding:

1. Wyjaśnienie działania lokalnego.
2. Zgoda na mikrofon.
3. Zgoda na systemowe audio.
4. Wybór folderu docelowego.
5. Pobranie modeli.
6. Krótki test mikrofonu i system audio.

## 16. Uprawnienia i bezpieczeństwo

Wymagane klucze:

- `NSMicrophoneUsageDescription`;
- `NSAudioCaptureUsageDescription`.

MVP będzie dystrybuowane poza Mac App Store:

- Developer ID;
- hardened runtime;
- notarization;
- bez App Sandbox do czasu potwierdzenia zgodności Process Tap w spike'u.

Kod dostępu do folderu docelowego od początku korzysta z security-scoped bookmark, żeby pozostawić możliwość późniejszego sandboxingu.

Zasady prywatności:

- brak telemetrii w MVP;
- brak uploadu audio i transkrypcji;
- logi nie zawierają treści ani nazw uczestników;
- cała komunikacja sieciowa jest ograniczona do jawnego pobierania modeli;
- aplikacja pokazuje lokalny, jednoznaczny stan nagrywania;
- użytkownik odpowiada za uzyskanie wymaganych zgód na nagrywanie.

## 17. Obsługa błędów

| Zdarzenie | Zachowanie |
|---|---|
| Brak uprawnienia | start zablokowany, link do ustawień systemowych |
| Brak aktywnego źródła | wybór źródła lub anulowanie |
| Proces źródłowy zniknął | bezpieczne zakończenie jako partial |
| Zmiana urządzenia audio | zatrzymanie i finalizacja partial |
| Przepełnienie ring buffera | licznik błędów, sesja oznaczona degraded |
| Mało miejsca | ostrzeżenie przed startem |
| Brak miejsca w trakcie | stop i finalizacja dostępnych segmentów |
| Awaria aplikacji | odzyskanie zamkniętych segmentów przy starcie |
| Awaria workera | jedno automatyczne ponowienie |
| Brak modelu/sieci | nagranie pozostaje w kolejce |
| Błąd eksportu | zachowanie sesji roboczej, ponowienie eksportu |

Przy każdym uruchomieniu `RecoveryCoordinator` skanuje sesje inne niż `completed`, waliduje segmenty i proponuje ich dokończenie.

## 18. Budżety wydajności

Budżety są kryteriami akceptacji na bazowym MacBooku M1/8 GB:

| Metryka | Cel |
|---|---|
| CPU w idle | średnio < 1% |
| RSS w idle | < 60 MB |
| CPU podczas nagrywania | średnio < 5% |
| RSS podczas nagrywania | < 120 MB |
| Start po nadaniu uprawnień | < 1 s |
| Reakcja UI na stop | < 200 ms |
| Utrata po awarii | najwyżej bieżący segment, maks. 60 s |
| Tymczasowe audio | około 230 MB/h dla dwóch ścieżek |
| Końcowe M4A | cel 30–60 MB/h |
| Dropped buffers w teście 2 h | 0 |
| Szybkość ASR | RTF ≤ 0,5 na M1, do potwierdzenia |

Wyniki muszą być mierzone Instruments i `os_signpost`. Nie optymalizujemy na podstawie intuicji.

## 19. Testy

### Jednostkowe

- maszyny stanów;
- sanitizacja nazw;
- manifesty i migracje schematu;
- łączenie osi czasu;
- scalanie wypowiedzi;
- retry i recovery;
- walidacja komunikatów XPC.

### Integracyjne

- Process Tap na kontrolowanym źródle audio;
- mikrofon + system audio z różnymi sample rate;
- eksport M4A;
- przerwanie workera;
- brak miejsca;
- uszkodzony segment;
- utrata uprawnień.

### Macierz manualna

- Meet w Chrome;
- Teams desktop i Teams w Chrome;
- Zoom desktop;
- głośniki wbudowane;
- AirPods;
- mikrofon USB;
- 1:1 oraz wielu rozmówców;
- rozmowa dwugodzinna;
- uśpienie i wybudzenie;
- zamknięcie źródłowej aplikacji;
- zmiana urządzenia audio.

### Benchmark ML

Zestaw co najmniej dziesięciu polskich nagrań:

- czysta rozmowa 1:1;
- kilku rozmówców;
- nakładające się wypowiedzi;
- słaby mikrofon;
- polski z angielskimi nazwami;
- szum tła.

Porównujemy:

- WhisperKit Large v3 compressed;
- WhisperKit Small;
- whisper.cpp Base/Small quantized;
- czas;
- peak RSS;
- energię;
- subiektywną jakość transkrypcji;
- błędy przypisania rozmówców.

## 20. Etapy realizacji

### Etap 0 — spike techniczny

Warunki przejścia:

- stabilne przechwycenie Chrome, Teams i Zoom;
- dwie zsynchronizowane ścieżki;
- brak dropped buffers przez dwie godziny;
- poprawne permission flow;
- benchmark modeli na M1/8 GB;
- potwierdzony cykl życia i pamięć workera XPC.

### Etap 1 — recorder MVP

- menu bar;
- skrót;
- wybór źródła i mikrofonu;
- segmentowany zapis;
- recovery;
- ręczny eksport audio.

### Etap 2 — lokalna transkrypcja

- ModelManager;
- worker;
- WhisperKit;
- SpeakerKit;
- Markdown i JSON;
- trwała kolejka.

### Etap 3 — dystrybucja

- podpisywanie;
- notarization;
- aktualizacje;
- pełne testy uprawnień;
- audyt licencji modeli.

### Etap 4 — Chrome

- Manifest V3;
- wykrywanie Meet;
- Native Messaging;
- tytuł spotkania;
- sterowanie start/stop.

## 21. Ryzyka wymagające spike'u

1. Mapowanie wszystkich procesów pomocniczych Chrome na jeden logiczny tap.
2. Zachowanie Process Tap w aplikacji z hardened runtime i ewentualnym sandboxem.
3. Faktyczne zwalnianie pamięci modeli przez worker XPC.
4. Dokładność SpeakerKit dla skompresowanego audio konferencyjnego.
5. Duplikowanie zdalnego audio w mikrofonie przy pracy bez słuchawek.
6. Jakość polskiego WhisperKit Large compressed względem lżejszego whisper.cpp.

Żadnego z tych punktów nie należy rozwiązywać przez rozbudowę UI. Najpierw potrzebny jest mierzalny spike techniczny.

## 22. Źródła

- Apple: [Capturing system audio with Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)
- Apple: [NSAudioCaptureUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsaudiocaptureusagedescription)
- Apple: [MLModelConfiguration](https://developer.apple.com/documentation/coreml/mlmodelconfiguration)
- Apple: [Accelerate](https://developer.apple.com/documentation/accelerate)
- Apple: [Accessing files from the macOS App Sandbox](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
- Argmax: [Argmax OSS — WhisperKit and SpeakerKit](https://github.com/argmaxinc/argmax-oss-swift)
- ggml-org: [whisper.cpp](https://github.com/ggml-org/whisper.cpp)
- Chrome: [Native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)
