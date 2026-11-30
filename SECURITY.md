# Segurança

## Relatar uma vulnerabilidade
Use **Security → Report a vulnerability** neste repositório (aviso privado).
Não abra *issue* pública com detalhes de uma falha explorável.

## Pontos de atenção para quem hospeda o backend da IA
- A chave da Claude API fica **só no backend** (`wrangler secret put`). Nunca a
  coloque no app, no código ou no CI.
- Tudo o que vai embutido no app (como `PHRASE_API_URL` e `PHRASE_API_TOKEN`) pode
  ser extraído do IPA. **Os artefatos do GitHub Actions de repositório público são
  baixáveis por qualquer pessoa logada**, então um token colocado como *secret*
  vazaria. Trate-o como público: ative **limite de taxa** no Cloudflare, defina um
  teto de gasto na Anthropic e troque o token se for abusado.
- Prefira gerar o seu IPA no **seu fork** (privado) se for embutir uma URL de
  backend sua.
