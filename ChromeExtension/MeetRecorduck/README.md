# Recorduck Meet Launcher

Minimalne rozszerzenie Chrome do uruchamiania Recorduck z Google Meet.

## Instalacja lokalna

1. Otwórz `chrome://extensions`.
2. Włącz `Developer mode`.
3. Wybierz `Load unpacked`.
4. Wskaż katalog `ChromeExtension/MeetRecorduck`.

## Użycie

Na `https://meet.google.com/*` rozszerzenie dodaje przycisk `Start Recorduck`.
Kliknięcie otwiera `recorduck://start-meet`, a aplikacja próbuje uruchomić
nagrywanie źródła `Google Chrome`. Jeśli rozmowa nie emituje jeszcze dźwięku,
Recorduck przez krótki czas czeka na aktywne źródło Meet/Chrome.
