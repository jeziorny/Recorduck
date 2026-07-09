# Instrukcje pracy w projekcie Nagrywacz

## Obowiązkowa dokumentacja zmian

Przy każdej zmianie w tym projekcie trzeba zaktualizować dokumentację przed zakończeniem pracy.

Minimalna zasada:

- zmiana implementacji, skryptu lub testu → wpis w `CHANGELOG.md`;
- zmiana statusu etapu, gate’u albo znanego ograniczenia → aktualizacja `TODO.md`;
- zmiana architektury lub decyzji technicznej → aktualizacja `ARCHITECTURE.md` albo `TODO.md`;
- zmiana benchmarku, modelu lub wyników wydajności → aktualizacja `Benchmarks/README.md` i/lub pliku wyniku w `Benchmarks/results/`;
- nowy trwały wynik smoke/testu → zapisać ścieżkę artefaktu w `CHANGELOG.md` albo `TODO.md`.

Jeśli z jakiegoś powodu dokumentacja nie może zostać zaktualizowana, trzeba jawnie powiedzieć to w finalnej odpowiedzi wraz z powodem.

## Status i walidacja

W finalnej odpowiedzi po zmianach podawać:

- co zmieniono;
- gdzie to udokumentowano;
- jakie testy/smoke testy uruchomiono;
- co nadal pozostaje otwarte.

## Git

Nie wykonywać automatycznych commitów ani stage’owania bez jawnej prośby użytkownika.

