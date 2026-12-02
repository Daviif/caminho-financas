# Caminho Finanças

Controle de gastos pessoal para iPhone e Android, feito em **Flutter**. Seus
dados ficam **só no aparelho** (SQLite local): sem conta, sem nuvem, sem
rastreamento.

> Projeto de código aberto, em desenvolvimento inicial (MVP). Contribuições são
> bem-vindas: veja [CONTRIBUTING.md](CONTRIBUTING.md).

## O que faz
- **Começa vazio.** Na primeira abertura aparece o guia "Comece por aqui" (saldo, cartão, primeiro gasto). O menu `⋯` do Início tem backup, configurações e apagar tudo.
- **Início:** saldo em conta (com "Ajustar"), pendências, cartões com fatura estimada, calendário
  de gastos (mapa de calor por dia) e últimos lançamentos.
- **Lançar:** saída ou entrada, teclado numérico próprio, categoria, pagamento
  (conta ou cartão), data e **lançamento por frase** ("20 café no nubank",
  "600 notebook em 3x no itaú").
- **Gastos:** navegação por mês, total e variação contra o mês anterior, gráfico
  por categoria e lista com as compras de cada uma.
- **Seus cartões:** você cadastra os seus, com dia de **fechamento** e de
  **vencimento**. A fatura é calculada por ciclo. O **limite** é opcional: com ele o app mostra quanto
  está disponível (faturas a pagar + fatura aberta + parcelas futuras), uma barra no detalhe do cartão e
  um aviso ao lançar uma compra que passa do limite.
- **Todos os lançamentos** (`Ver todos` no Início): busca por nome, categoria, cartão ou valor (sem
  diferenciar acento) e filtros por tipo, categoria, forma de pagamento e período, com o total do que
  aparece.
- **Pagar a fatura (dar baixa):** inteira ou parcial, pela conta ou com dinheiro. O Início lista as
  **faturas a pagar** de todos os cartões e diz se estão *vencendo*, *vencem hoje*, *venceram* ou já foram
  pagas. É possível desfazer um pagamento.
- **Formas de pagamento:** crédito (vai para a fatura), débito (sai do saldo na hora, com ou sem o
  cartão usado) e dinheiro (conta no mês, sem mexer no saldo da conta).
- **Compras parceladas** no crédito, de 2x a 24x, uma parcela por fatura.
- **Orçamento por categoria** (`⋯ › Orçamento por categoria`): quanto você quer gastar por mês em cada
  categoria. Em **Gastos** aparecem as barras (verde, amarela a partir de 80%, vermelha ao passar, com
  "Restam" ou "Passou"), e o **Início** avisa das categorias que já usaram 80% ou mais. Compras no crédito
  contam no mês da fatura, igual aos totais de Gastos.
- **O ano** (`Gastos › Ver o ano`): entradas e saídas mês a mês, média mensal, mês que mais gastou e as
  categorias do ano; toque num mês para ver os totais e abrir o mês.
- **Categorias próprias** (`⋯ › Minhas categorias`): crie categorias de gasto ou de entrada além das do app.
  Elas aparecem ao lançar, nos filtros e no orçamento. Ao apagar uma, os lançamentos dela passam para
  "Outros" (gastos) ou "Extra" (entradas). A frase por IA só conhece as categorias do app.
- **Mais de uma conta** (`⋯ › Contas e transferências`): além da conta principal, crie poupança, carteira etc.
  com saldo inicial. Entradas, débitos e pagamento de fatura escolhem de qual conta saem; o saldo do Início
  é a soma de todas. **Transferir** move dinheiro entre contas sem contar como gasto nem entrada. Só dá para
  apagar uma conta sem movimentações. Crédito e dinheiro em mãos não pertencem a nenhuma conta.
- **Bloqueio com Face ID** (`⋯ › Bloqueio com Face ID`): o app pede Face ID (ou o código do iPhone) ao abrir e
  sempre que voltar do segundo plano. Para ligar ou desligar, ele pede a confirmação na hora. O bloqueio
  vale só neste aparelho e não entra no backup.
- **Lembretes de fatura** (`⋯ › Lembretes de fatura`): o iPhone avisa às 9h, alguns dias antes do vencimento
  (você escolhe de 1 a 7), no dia e se passar do dia sem pagar. Os avisos são agendados no próprio aparelho,
  inclusive da fatura que ainda vai fechar, então tocam mesmo sem abrir o app. O texto não mostra valores,
  porque aparece na tela bloqueada. Pagar a fatura cancela os avisos dela.
- **Lançamentos recorrentes:** ao lançar, ligue **Repetir todo mês** (aluguel, assinatura, salário). O app
  lança o primeiro na hora e os próximos sozinhos, no mesmo dia (dia 31 cai no último dia dos meses curtos),
  ao abrir ou voltar ao app; se ficar dias sem abrir, completa os meses que passaram. Quem lança no cartão
  cai na fatura certa. Em `⋯ › Lançamentos recorrentes` dá para ver o próximo, **editar** (valor, nome, categoria, forma de
  pagamento e dia, valendo a partir do próximo lançamento) e parar; o que já foi lançado fica. Um mês apagado à mão não volta.
- **Backup e exportação** (menu `⋯`): *Fazer backup* gera um arquivo `.json` que você guarda em Arquivos, iCloud
  ou AirDrop; *Restaurar backup* troca tudo pelos dados do arquivo (valida antes, e se algo estiver errado nada
  muda). *Exportar planilha (CSV)* abre no Excel/Numbers. O backup **não** inclui o servidor de IA nem o token.
- **Frase por IA (opcional):** um backend próprio chama a Claude API; sem ele, o
  app usa regras locais e funciona offline do mesmo jeito.

## Regras de negócio
- Valores sempre em **centavos (inteiros)**.
- Saldo = saldo inicial + entradas − saídas pagas na conta. Compra no cartão **não**
  abate o saldo.
- Fatura = saídas no cartão do dia do fechamento anterior até a véspera do fechamento.
  **A compra feita NO dia do fechamento já vai para a fatura seguinte** (o "melhor dia de compra").
  O fechamento vai de 1 a 31 (em mês curto vale o último dia) e o vencimento também.
- **Compra no cartão pesa no mês do vencimento da fatura em que cai.** Ex.: com
  vencimento dia 7, uma compra de 25/07 (antes do fechamento) vence em 07/08, então a
  1ª parcela conta em agosto, a 2ª em setembro, e assim por diante. Isso vale para
  Gastos, totais e calendário; a data da compra continua visível nos detalhes.
- **Débito** (pagamento pela conta) sai do saldo na hora e conta no mês da compra.
  **Crédito**, até em 1x, conta no mês do vencimento da fatura em que cai.
- **Pagar a fatura não é um gasto novo** (a compra já contou): só tira dinheiro da conta. Faturas que vencem
  antes de você começar a usar o acompanhamento não viram "atrasadas".
- **Dinheiro** não mexe no saldo da conta.
- Parcelas: os centavos que sobram da divisão vão para a primeira parcela.

## Estrutura
```
lib/domain     regras puras (saldo, fatura, parcelas, parser de frase), sem Flutter
lib/data       SQLite com Drift, repositório, migrações
lib/features   telas: Início, Lançar, Gastos, cartões
lib/core       tema, formatação de moeda e datas, widgets comuns
backend/       função da frase por IA (Cloudflare Worker, TypeScript)
ios/CaminhoWidget + tools/   widget de tela inicial (experimental)
```

## Rodando
```bash
flutter pub get
dart run build_runner build   # gera lib/data/db.g.dart
flutter test
flutter run
```
Frase por IA: configurada **dentro do app** (menu ⋯ → Servidor de IA), sem
segredos no build. Veja [backend/README.md](backend/README.md).

## Instalar no iPhone sem App Store
Veja [IOS.md](IOS.md): o GitHub Actions gera um IPA sem assinatura e o
SideStore/AltStore assina no seu aparelho com o seu Apple ID. Cada versão também vira um Release com uma
**fonte do SideStore**, então as atualizações chegam no próprio SideStore (veja a seção 2b).

## Privacidade e segurança
- Nenhum dado financeiro sai do aparelho. A única chamada de rede é a frase por
  IA, **desligada por padrão**; quando ligada, só o texto da frase e os nomes dos
  seus cartões são enviados ao seu backend.
- O arquivo de backup tem seus dados financeiros em texto puro: guarde-o em um lugar seu e não o
  publique. O app não deixa cópia dele no aparelho depois de compartilhar.
- Relatar vulnerabilidades: [SECURITY.md](SECURITY.md).

## Créditos
Fontes [Bricolage Grotesque](https://fonts.google.com/specimen/Bricolage+Grotesque)
e [DM Sans](https://fonts.google.com/specimen/DM+Sans), ambas sob a SIL Open Font
License. Nome, visual e ícones são originais deste projeto.

## Licença
[MIT](LICENSE).
