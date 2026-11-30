# Instalar no iPhone (sem App Store, sem conta paga)

Fluxo: o **GitHub Actions** compila o app num Mac da nuvem e gera um `.ipa`
sem assinatura. O **SideStore** (ou AltStore) assina no seu iPhone com o seu
Apple ID gratuito e instala. Você não precisa de Mac.

> Limites da conta gratuita: o app expira em **7 dias** (o SideStore renova
> sozinho com o iPhone no Wi-Fi), até 3 apps ativos. Use uma Apple ID
> secundária se preferir não expor a principal a ferramentas de terceiros.

## 1. Gerar o IPA
1. Crie um repositório no GitHub e envie este projeto (`git push`).
2. Aba **Actions → iOS → Run workflow** (ou faça um push na `main`).
3. Ao terminar, baixe os artefatos:
   - `caminho-plain-ipa`: app completo, **sem widget** (o que sempre deve funcionar);
   - `caminho-widget-ipa`: com widget (experimental). Se o job `widget` falhar,
     use o `plain`.
4. (Opcional) Frase por IA: em **Settings → Secrets**, crie `PHRASE_API_URL`
   (e `PHRASE_API_TOKEN`). Veja `backend/README.md`. Sem isso, o app usa só as
   regras locais, e funciona offline do mesmo jeito.
   **Atenção:** em repositório público os IPAs do Actions são baixáveis por
   qualquer pessoa logada no GitHub, e o token vai embutido no IPA. Para usar a IA,
   gere o IPA num fork privado seu (veja `SECURITY.md`).

## 2. Instalar com o SideStore
1. Siga o guia oficial em https://sidestore.io para instalar o SideStore
   (exige um computador só nessa primeira vez).
2. Abra o `.ipa` baixado pelo app Arquivos → compartilhar → SideStore.
3. Ajustes › Geral › VPN e Gerenciamento de Dispositivo: confie no seu Apple ID.
4. Ajustes › Privacidade e Segurança › **Modo Desenvolvedor**: ligar.

## 3. Toque nas costas (duplo toque) para lançar
O app responde ao link `caminho://app/add`. Sem código nativo extra:
1. App **Atalhos** → novo atalho → ação **Abrir URLs** → `caminho://app/add`.
   Dê o nome "Lançar gasto".
2. **Ajustes › Acessibilidade › Toque › Toque nas Costas › Toque Duplo** →
   escolha o atalho "Lançar gasto".
3. Dê dois toques atrás do iPhone: o app abre direto na aba Lançar.

Outros destinos: `caminho://app/` (Início) e `caminho://app/spending` (Gastos).
O gesto só pode ser configurado por você, nos Ajustes do iPhone.

## 4. Widget (experimental)
Instale o IPA `widget`, depois: toque longo na tela inicial → **+** → Caminho.
- **Sem App Group** (comum em conta gratuita): o widget mostra o botão
  **Lançar** (abre `caminho://app/add`).
- **Com App Group** funcionando (conta paga, ou se o SideStore conseguir criá-lo):
  mostra também saldo e gasto do mês.

Não foi possível testar o widget nem a instalação neste ambiente (sem Xcode e
sem iPhone). Se o job `widget` falhar no Actions, abra o log e me envie o erro.
