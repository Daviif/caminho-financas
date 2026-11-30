# Contribuindo

Obrigado por querer ajudar! Abra uma *issue* antes de uma mudança grande, para
alinharmos a ideia.

## Antes de enviar um PR
```bash
flutter pub get
dart run build_runner build
flutter analyze
flutter test                 # regras, dados e telas
(cd backend && npm test)     # se mexeu no backend
```
O CI roda tudo isso em cada PR.

## Regras do projeto
- **Dinheiro em centavos (`int`)**, nunca `double`.
- Regras de negócio ficam em `lib/domain`, sem importar Flutter, e **com teste**.
  Mudou data, fatura ou parcela? Cubra virada de mês e de ano, fevereiro e dia 31.
- Mudou o banco? Suba `schemaVersion`, escreva a migração e um teste que parte do
  esquema antigo e confere que nenhum dado se perde.
- Não coloque chaves, tokens ou dados pessoais no código nem nos testes.
- Tema escuro, âmbar `#f2b84b`, fontes Bricolage Grotesque e DM Sans. Alvos de
  toque de pelo menos 44 pt e rótulos de acessibilidade nos botões só de ícone.
- Textos da interface em português do Brasil.

## Commits e PRs
Mensagens curtas, no imperativo. Um assunto por PR, com a descrição do que mudou e
de como testou. Mudanças no iOS que você não conseguiu rodar: diga isso no PR.

## Ideias abertas
Open Finance (exige agregador regulado), metas, planejador, exportação CSV,
Android, widget com mais dados.
