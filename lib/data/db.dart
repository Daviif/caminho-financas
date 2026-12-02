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
  // Lançamento gerado por uma regra recorrente (schema v5).
  IntColumn get recurrenceId => integer().nullable()();
}

@DataClassName('CardRow')
class Cards extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get closingDay => integer().nullable()();
  IntColumn get dueDay => integer().nullable()(); // schema v2
  IntColumn get color => integer().withDefault(const Constant(0xFF6FA8F2))(); // schema v2
  IntColumn get limitCents => integer().nullable()(); // limite do cartão (schema v7)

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
  // Lembretes de vencimento de fatura (schema v6).
  BoolColumn get remindersOn => boolean().withDefault(const Constant(false))();
  IntColumn get remindDays => integer().withDefault(const Constant(2))();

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

/// Lançamento que se repete todo mês (schema v5). O app cria o lançamento de
/// cada mês sozinho; `lastMonth` (YYYY-MM) é o último mês já gerado.
@DataClassName('RecurrenceRow')
class Recurrences extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => text()(); // 'in' | 'out'
  IntColumn get amountCents => integer()();
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get pay => text()(); // 'acc' | 'cash' | id do cartão
  TextColumn get viaCard => text().nullable()();
  IntColumn get day => integer()(); // dia do mês, 1–31 (cai no último dia em meses curtos)
  TextColumn get startMonth => text()(); // YYYY-MM do primeiro lançamento
  TextColumn get lastMonth => text()(); // YYYY-MM do último gerado
}

/// Orçamento mensal por categoria de gasto (schema v8).
@DataClassName('BudgetRow')
class Budgets extends Table {
  TextColumn get category => text()();
  IntColumn get limitCents => integer()();

  @override
  Set<Column> get primaryKey => {category};
}

/// Categorias criadas pelo usuário (schema v9). [type] é 'out' ou 'in'.
@DataClassName('CustomCategoryRow')
class CustomCategories extends Table {
  TextColumn get name => text()();
  TextColumn get type => text()();

  @override
  Set<Column> get primaryKey => {name};
}

@DriftDatabase(tables: [Transactions, Cards, Settings, InvoicePayments, Recurrences, Budgets, CustomCategories])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 9;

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
          if (from < 5) {
            await m.createTable(recurrences);
            await m.addColumn(transactions, transactions.recurrenceId);
          }
          if (from < 6) {
            await m.addColumn(settings, settings.remindersOn);
            await m.addColumn(settings, settings.remindDays);
          }
          if (from < 7) {
            await m.addColumn(cards, cards.limitCents);
          }
          if (from < 8) {
            await m.createTable(budgets);
          }
          if (from < 9) {
            await m.createTable(customCategories);
          }
        },
      );
}
