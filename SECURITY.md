# Segurança

## Relatar uma vulnerabilidade
Use **Security → Report a vulnerability** neste repositório (aviso privado).
Não abra *issue* pública com detalhes de uma falha explorável.

## Pontos de atenção para quem hospeda o backend da IA
- A chave da Claude API fica **só no backend** (`wrangler secret put`). Nunca a
  coloque no app, no código ou no CI.
- O endereço do seu servidor e o token são digitados **no app**, no aparelho, e não
  entram no IPA. Assim, os artefatos públicos do GitHub não carregam nenhum segredo.
- Ainda assim, trate o token como uma senha fraca: ative **limite de taxa** no
  Cloudflare, defina um teto de gasto na Anthropic e troque o token se for abusado.
- O app só aceita `https://` (e `http://` apenas em rede local).
