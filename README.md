# Caminho Finanças

App de controle de gastos em Flutter (iPhone/Android), SQLite local via Drift.

- `lib/domain`: regras puras (saldo, fatura, variação, parser de frase). Valores em centavos.
- `lib/data`: Drift (SQLite), repositório e seed de exemplo.
- `lib/features`: telas Início, Lançar e Gastos.
- `backend/`: função da frase por IA (opcional).
- `ios/CaminhoWidget` + `tools/add_widget_target.rb`: widget (experimental).
- `IOS.md`: como instalar no iPhone sem App Store e configurar o Toque nas Costas.

```bash
flutter pub get
dart run build_runner build   # gera lib/data/db.g.dart
flutter test
flutter run
```
