# Backend da frase por IA

Função mínima (Cloudflare Worker) que recebe a frase, chama a Claude API e
devolve um lançamento já validado. A chave da API fica só aqui, nunca no app.

```bash
cd backend
npm install
npx wrangler secret put ANTHROPIC_API_KEY
npx wrangler secret put APP_TOKEN        # opcional: segredo compartilhado com o app
npx wrangler deploy
```

Copie a URL gerada para o segredo `PHRASE_API_URL` do GitHub (e o mesmo
`APP_TOKEN` em `PHRASE_API_TOKEN`).

**Atenção:** qualquer valor embutido no app pode ser extraído do IPA. O
`APP_TOKEN` só dificulta o uso por terceiros; ative limite de taxa no
Cloudflare (Rate limiting) e acompanhe o gasto na Anthropic.

Contrato: `POST {text, cards:[{id,name}], today:"YYYY-MM-DD"}` →
`{type, amountCents, cat, pay, date, desc}`. Em qualquer erro o app usa as
regras locais. Modelo padrão: `claude-haiku-5-5` (troque com a variável `MODEL`).

Testes: `npm test`.
