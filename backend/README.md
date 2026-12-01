# Backend da frase por IA (opcional)

Função mínima (Cloudflare Worker) que recebe a frase, chama a Claude API e
devolve um lançamento já validado. **A chave da API fica só aqui**, nunca no app.

## 1. Chave da API
Crie uma conta no Console da Anthropic (platform.claude.com) e gere uma chave em
**API Keys**. A API tem **cobrança própria, por uso, com créditos pré-pagos**:
uma assinatura do Claude (Pro, Max) **não inclui** uso da API.

Custo: o modelo padrão é o `claude-haiku-5-5`. Na tabela de preços consultada em
novembro de 2026, custava US$ 0,10 por milhão de tokens de entrada e US$ 0,50 por
milhão de saída. Uma frase usa algumas centenas de tokens, então fica na ordem de
**US$ 0,0001 por frase** (mil frases, cerca de US$ 0,10). Confira os preços atuais
no Console antes de depender desses números.

## 2. Publicar
```bash
cd backend
npm install
npx wrangler secret put ANTHROPIC_API_KEY
npx wrangler secret put APP_TOKEN        # recomendado: um segredo que você inventa
npx wrangler deploy
```
O `deploy` mostra o endereço, algo como `https://caminho-phrase-api.SEU-USUARIO.workers.dev`.

## 3. Ligar no app
No Caminho: menu **⋯** do Início → **Servidor de IA**. Cole o endereço e o
`APP_TOKEN`, toque em **Testar conexão** e depois **Salvar**. O endereço e o token
ficam **só no seu aparelho**: nada vai para o código nem para o GitHub, e o IPA
continua igual para todo mundo.

## Segurança
- Use **https**. O app recusa `http` fora da rede local.
- Ative **limite de taxa** no Cloudflare e um **teto de gasto** na Anthropic.
- Se o token vazar, troque-o com `wrangler secret put APP_TOKEN` e atualize no app.

## Contrato
`POST {text, cards:[{id,name}], today:"YYYY-MM-DD"}` →
`{type, amountCents, cat, pay, date, desc, installments}`. Em qualquer erro o app
usa as regras locais. Para trocar o modelo, defina a variável `MODEL`.

Testes: `npm test`.
