# Menu de setores no WhatsApp

Quando um cliente manda mensagem pela primeira vez, ele recebe um menu numerado com os
setores (PDV, Gerencial, Fiscal...). O que ele escolhe marca a conversa com a **etiqueta**
do setor e/ou encaminha para o **time** do setor. Até ele escolher, a conversa fica
**pendente** e não aparece na fila dos atendentes.

## Time ou etiqueta?

No Chatwoot o **time não esconde a conversa de ninguém**: todo agente membro da inbox vê
todas as conversas dela, de qualquer time. O time serve para atalho na barra lateral,
filtro, relatório e **atribuição automática** (manda a conversa para um atendente online
do time).

- **Só quer saber o que o cliente quer** (caso da JS, que não usa times): use só a
  **etiqueta**. A conversa abre para todos da inbox, com a etiqueta do setor na lista, e dá
  para filtrar por ela.
- **Quer que cada setor tenha sua equipe**: use o **time**, com ou sem etiqueta.

Os dois são opcionais em cada setor.

Vale para inboxes **WhatsApp** (Evolution API, Cloud API, 360dialog). Cada inbox liga ou
desliga o menu separadamente.

## Por que desenvolvido e não feito com Automações

As Automações nativas do Chatwoot não dão conta:

| Necessidade | Automação nativa | Menu de setores |
|---|---|---|
| Marcar o setor (etiqueta) e/ou encaminhar para um time | ✅ (mas sem as linhas abaixo) | ✅ |
| Esconder a conversa até o cliente escolher | ❌ | ✅ fica pendente |
| Saber se o "1" é resposta ao menu ou fala no meio do atendimento | ❌ "1" a qualquer momento troca o time | ✅ guarda em que passo o cliente está |
| Responder "opção inválida" quando chega áudio, foto ou texto solto | ❌ | ✅ |
| Cliente que digita o nome do setor em vez do número | ❌ | ✅ |
| Horários com nome (Comercial, Fim de semana) reaproveitados entre setores | ❌ | ✅ |
| Protocolo para o cliente | ❌ | ✅ |

Um bot externo (Typebot, n8n) resolveria a lógica, mas a conversa ficaria fora do Chatwoot
até a escolha e o atendente perderia o que o cliente mandou antes, como o áudio contando o
problema.

## Como configurar

1. **Crie as etiquetas** (Configurações → Etiquetas, ex.: `pdv`, `gerencial`, `fiscal`)
   e/ou **os times** (Configurações → Times, com os atendentes de cada um). Se o time tiver
   **atribuição automática** ligada, a conversa já cai para um atendente do time. Se não,
   fica no time esperando alguém assumir.
2. **Abra a inbox**: Configurações → Caixas de entrada → escolha a inbox WhatsApp → aba
   **Menu de setores**.
3. **Ligue o menu** e preencha:
   - **Mensagem do menu**: o texto antes da lista. A lista numerada é montada sozinha.
   - **Horários de atendimento**: cadastre cada horário uma vez, com nome. Dentro dele,
     marque os dias (botões Seg…Dom, ou os atalhos **Todos** / **Seg–Sex**) e digite o
     horário **uma vez só** para todos eles. Se algum dia tiver horário diferente, use
     **"Outro horário em outros dias"** e marque só esse dia. Ex.: "Comercial" = Seg–Sex
     07:00 até 18:00 + Sáb 07:00 até 12:00. Clique em **Concluir** (ou salve) e o horário
     fica recolhido numa linha de resumo; o lápis abre de novo para editar.
   - **Setores**: nome (obrigatório), time e etiqueta (opcionais), e os **horários** que
     o setor usa, clicando nos nomes. Pode marcar mais de um (PDV = Comercial + Fim de
     semana). Nenhum marcado = 24 horas, todos os dias. A ordem define o número.
   - **Mensagem de opção inválida**: enviada quando o cliente manda algo que não é opção.
   - **Mensagem de confirmação**: enviada depois da escolha. `{{protocolo}}` vira o número
     da conversa (ex.: `#0042`) e `{{setor}}` vira o setor escolhido. Vazia = não envia.
4. **Salve.**

### Recomendações

- **Desligue a "Mensagem de saudação"** da inbox (aba Configurações) e coloque o "olá" na
  mensagem do menu. Com as duas ligadas, o cliente recebe duas mensagens seguidas.
- **Fuso horário da inbox**: os horários dos setores usam o fuso configurado na inbox (aba
  Horário de funcionamento). Confira se está `America/Sao_Paulo`.
- **Não ligue junto com Captain ou Agent Bot na mesma inbox.** Os dois respondem conversas
  pendentes e iam brigar com o menu.

## Como fica para o cliente

```
Cliente: [áudio explicando que o PDV travou]

Bot:     Olá! Para agilizar seu atendimento, escolha o setor digitando o número:

         1 — PDV/PAY (sistema dos frentistas)
         2 — Gerencial (sistema de gerência do posto)
         3 — Fiscal ⚠️ indisponível agora (atendimento seg a sex das 07:00 às 17:00; sáb das 07:00 às 12:00)

Cliente: 1

Bot:     Seu protocolo de atendimento é #0042. Aguarde, em breve o setor
         PDV/PAY (sistema dos frentistas) vai te atender.
```

E para o atendente, a conversa aparece com a etiqueta `pdv` (e no time PDV, se o setor
tiver time), com o áudio lá em cima, mais uma
**nota privada**: "O cliente enviou 1 mídia antes de escolher o setor. Confira acima."

## Regras do fluxo

- **Primeira mensagem**: se já for um número válido, roteia direto. Qualquer outra coisa
  (áudio, foto, "oi") recebe o menu.
- **O que conta como escolha**:
  - o número (`1`, `1.`, `1)`, `opção 1`);
  - o **nome do setor**, escrito do jeito do cliente: sem acento, maiúscula ou minúscula, só
    uma parte do nome ou dentro de uma frase curta (até 6 palavras). Com o setor
    "PDV/PAY (Sistema dos frentistas)", valem `pdv`, `PDV`, `é o pdv`, `quero falar com o
    setor do pdv`. Ganha o setor com mais palavras em comum. Se empatar (ex.: `sistema`, que
    aparece em dois setores), o cliente recebe o menu de novo. Frases longas, como o cliente
    explicando o problema, não contam como escolha.
- **Rajada de mensagens**: cliente costuma mandar várias mensagens seguidas. Por **1
  minuto** depois do menu, mensagens que não são número são ignoradas em silêncio, em vez
  de receber "opção inválida" para cada uma. Depois disso, cada mensagem fora do menu recebe
  a mensagem de opção inválida com a lista de novo. Um número errado (ex.: `9`) sempre recebe
  a resposta.
- **Setor fora do horário**: no menu ele aparece com ⚠️ "indisponível agora" e o horário
  de todos os horários marcados no setor, agrupando dias iguais ("seg a sex das 07:00 às 17:00; sáb das 07:00 às 12:00").
  Se o cliente escolher mesmo assim, recebe "*Fiscal* não está em atendimento agora
  (atendimento ...). Escolha outra opção:" e a lista.
- **Regras do horário**:
  - o setor está aberto se **qualquer** um dos horários marcados nele estiver aberto;
  - dia desmarcado = fechado o dia inteiro;
  - dia marcado com horários em branco (ou abertura igual ao fechamento) = o dia todo;
  - fechamento antes da abertura passa da meia-noite: "07:00 até 00:00" fecha à meia-noite,
    e um plantão "22:00 até 06:00" na segunda continua aberto na madrugada de terça;
  - o horário usa o fuso da inbox.
- **Depois da escolha**: a conversa vira **aberta**, com a etiqueta aplicada e o time
  atribuído (quando o setor tem). Sem time, ela fica visível para todos da inbox. Daí em diante o
  menu não interfere mais, mesmo que o cliente digite "1".
- **Atendente assumiu antes da escolha**: se alguém abrir a conversa pendente na mão
  (mudar para aberta), o menu para.
- **Cliente que volta depois**: as inboxes estão com "travar em uma conversa" desligado,
  então quando a conversa anterior foi resolvida, a mensagem nova abre outra conversa e o
  cliente recebe o menu de novo.
- **Cliente que nunca escolhe**: a conversa fica em **Pendentes**. Dá para ver pelo filtro
  de status da lista de conversas e atender manualmente.
- **Time apagado**: se o time de um setor for excluído, a escolha abre a conversa sem time
  (visível para todos). Ajuste o setor na tela.
- **Linha em branco** na lista de setores é ignorada ao salvar. Setor com time ou etiqueta
  mas sem nome não salva: a tela avisa.

## Parte técnica

- Configuração em `inboxes.menu_triage_config` (jsonb), editada na aba **Menu de setores**
  (`settingsPage/MenuTriagePage.vue`) e salva pelo `PATCH /api/v1/accounts/:id/inboxes/:id`.
- Lógica em `app/services/whatsapp/menu_triage_service.rb`, chamada no fim do
  `Whatsapp::IncomingMessageBaseService#process_messages` (vale para todos os provedores
  WhatsApp). A conversa nasce `pending` em `IncomingMessageServiceHelpers#conversation_params`.
- Horários em `schedules`: `[{ "id": "...", "name": "Comercial", "days": { "1": { "start":
  "07:00", "end": "18:00" } } }]` (0 = domingo; dia ausente = fechado). Excluir um horário na
  tela tira ele dos setores.
- O setor guarda `label` (nome no menu), `team_id`, `conversation_label` (título da
  etiqueta) e `schedule_ids`, todos opcionais menos o nome.
- Estado por conversa em `additional_attributes['menu_triage']`: `awaiting_choice` (com
  `prompted_at`) ou `completed` (com o `sector` escolhido).
- Textos fixos (lista, indisponível, nota) em `config/locales/{en,pt,pt_BR}.yml`, chave
  `conversations.menu_triage`, no idioma da conta.
- Histórico: uma versão anterior com setores fixos no código existiu entre os commits
  `30e932f99` e `efc7a2ea9` (março/2026). Esta substitui aquela, com setores e textos
  configuráveis pela tela.
