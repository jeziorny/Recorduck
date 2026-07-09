# Benchmarki Nagrywacza

Wersjonowane raporty nie zawierają audio ani tekstu transkrypcji. Surowe
wyniki workera i pobrane modele pozostają w ignorowanym katalogu `.models/`.

## Worker lifecycle

Test uruchamia aplikację, wysyła przez XPC lokalne ścieżki modelu,
tokenizera i audio, czeka na transkrypcję, wywołuje `unloadModels()`,
unieważnia połączenie i mierzy proces workera po trzech sekundach.

Próbka JFK pochodzi z test resources przypiętej wersji Argmax OSS. Jest
pobierana wyłącznie lokalnie przez `scripts/smoke-worker-model.sh` i nie jest
redystrybuowana w tym repozytorium. Ten test sprawdza lifecycle oraz
integrację, nie jakość języka polskiego.

Komendy:

```bash
bash scripts/download-spike-model.sh openai_whisper-small_216MB
bash scripts/download-spike-tokenizer.sh openai/whisper-small
bash scripts/smoke-worker-model.sh
bash scripts/smoke-worker-model.sh \
  openai_whisper-large-v3-v20240930_626MB \
  openai-whisper-large-v3 \
  en
```

## Decyzja po spike'u

XPC pozostaje domyślnym workerem MVP. W pomiarach Small i Large jego working
set spadał do około 1,2–1,5 MB trzy sekundy po unieważnieniu połączenia.
Jednorazowy helper `Process` pozostaje fallbackiem dla M1/8 GB, jeśli dalszy
pomiar wykaże utrzymywanie istotnej pamięci.

Profil `balanced` używa Small compressed. Large v3 jest profilem `accurate`:
obniżył polski micro-WER z 0,426 do 0,253, lecz warm load wzrósł z 0,92 s do
10,08 s, inference RTF z 0,104 do 0,166, a peak RSS z 161 MB do 319 MB.

## Jakość ASR

Raport polskiego zestawu powstaje z raportów JSON Argmax CLI przy pomocy
testowanego skryptu `scripts/evaluate-asr-benchmark.py`. Metryki obejmują
micro-WER, micro-CER i RTF łącznie oraz per scenariusz. Wersjonowany raport
nie zawiera tekstu referencyjnego ani hipotez modelu.

```bash
bash scripts/benchmark-whisperkit-model.sh \
  openai_whisper-small_216MB \
  openai-whisper-small
bash scripts/benchmark-whisperkit-model.sh \
  openai_whisper-large-v3-v20240930_626MB \
  openai-whisper-large-v3
```

Energia pozostaje niemierzona: szablon Instruments `Power Profiler` nie jest
obsługiwany na macOS, a `powermetrics` wymaga autoryzacji administratora.

## whisper.cpp

Punkt odniesienia używa oficjalnego `ggml-org/whisper.cpp` v1.9.1,
przypiętego do rewizji `f049fff`, z Metal, Accelerate i czterema wątkami CPU.
Adapter wyników ma testy jednostkowe i uruchamia wszystkie fixture’y w jednym
procesie, z jednym załadowaniem modelu.

```bash
bash scripts/prepare-whispercpp-spike.sh
bash scripts/benchmark-whispercpp-model.sh \
  ggml-base.bin \
  whispercpp-base
bash scripts/benchmark-whispercpp-model.sh \
  ggml-small-q5_1.bin \
  whispercpp-small-q5_1
```

Small Q5_1 pozostaje priorytetowym eksperymentem po MVP. Przed zmianą
backendu wymaga integracji lifecycle, energii i pomiaru na M1/8 GB.
