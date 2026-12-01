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
  // Débito feito com um cartão: qual cartão (schema v4).
  TextColumn get viaCard => text().nullable()();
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
  // Faturas que vencem antes desta data não são acompanhadas (schema v4).
  TextColumn get trackedFrom => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Baixa de fatura de cartão (schema v4).
@DataClassName('PaymentRow')
class InvoicePayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get cardId => text()();
  TextColumn get dueDate => text()(); // vencimento da fatura paga
  IntColumn get amountCents => integer()();
  TextColumn get paidDate => text()();
  TextColumn get source => text().withDefault(const Constant('acc'))();
}

@DriftDatabase(tables: [Transactions, Cards, Settings, InvoicePayments])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 4;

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
          if (from < 4) {
            await m.createTable(invoicePayments);
            await m.addColumn(transactions, transactions.viaCard);
            await m.addColumn(settings, settings.trackedFrom);
          }
        },
      );
}
