import 'package:drift/drift.dart';

part 'db.g.dart';

@DataClassName('TxRow')
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get date => text()(); // YYYY-MM-DD
  TextColumn get type => text()(); // 'in' | 'out'
  IntColumn get amountCents => integer()();
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get pay => text()(); // 'acc' | id do cartão
  // Compra parcelada: uma linha por parcela, ligadas por groupId (schema v2).
  IntColumn get installmentNo => integer().withDefault(const Constant(1))();
  IntColumn get installmentTotal => integer().withDefault(const Constant(1))();
  TextColumn get groupId => text().nullable()();
}

@DataClassName('CardRow')
class Cards extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get closingDay => integer().nullable()();
  IntColumn get dueDay => integer().nullable()(); // schema v2
  IntColumn get color => integer().withDefault(const Constant(0xFF6FA8F2))(); // schema v2

  @override
  Set<Column> get primaryKey => {id};
}

/// Uma única linha (id = 1) com configurações do app.
@DataClassName('SettingsRow')
class Settings extends Table {
  IntColumn get id => integer()();
  IntColumn get openBalanceCents => integer().withDefault(const Constant(0))();
  // Servidor de IA configurado pelo usuário, só neste aparelho (schema v3).
  TextColumn get phraseUrl => text().nullable()();
  TextColumn get phraseToken => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Transactions, Cards, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(cards, cards.dueDay);
            await m.addColumn(cards, cards.color);
            await m.addColumn(transactions, transactions.installmentNo);
            await m.addColumn(transactions, transactions.installmentTotal);
            await m.addColumn(transactions, transactions.groupId);
          }
          if (from < 3) {
            await m.addColumn(settings, settings.phraseUrl);
            await m.addColumn(settings, settings.phraseToken);
          }
        },
      );
}
