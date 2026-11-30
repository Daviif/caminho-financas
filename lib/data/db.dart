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
}

@DataClassName('CardRow')
class Cards extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get closingDay => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Uma única linha (id = 1) com configurações do app.
@DataClassName('SettingsRow')
class Settings extends Table {
  IntColumn get id => integer()();
  IntColumn get openBalanceCents => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Transactions, Cards, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;
}
