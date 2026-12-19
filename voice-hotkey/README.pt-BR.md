🇺🇸 [English version](README.md)

# Skybridge · Atalho de voz

Parte do [Skybridge](../README.pt-BR.md).

Um app na barra de menus do macOS: aperte um atalho (padrão **⌥G**), fale, aperte **⌥G** de novo (ou o botão **Enviar**), e o texto transcrito é digitado no campo de mensagem do app alvo (por exemplo o chat do seu agente de IA) e enviado. **Esc** (ou **Cancelar**) descarta sem enviar. Por padrão, as respostas novas do app alvo são lidas em voz alta; **Esc** para a voz.

Foi adaptado do app GrokBot Voz, testado no macOS, e generalizado para você escolher o idioma, o atalho e o app alvo.

## Como funciona

1. O atalho é registrado de forma global pelo Carbon (`RegisterEventHotKey`), que não pede permissão. O **Esc** só fica registrado enquanto ouve ou enquanto lê uma resposta, então no resto do tempo não tira o Esc dos outros apps.
2. Um painel flutuante mostra "Ouvindo…" e a transcrição ao vivo, com os botões Enviar e Cancelar.
3. A fala é reconhecida pelo framework **Speech** da Apple, no próprio aparelho quando o idioma permite, com pontuação quando disponível.
4. Ao parar, o app espera a transcrição final (até 2,5 s).
5. A entrega usa a Acessibilidade: traz o app alvo para a frente, acha o campo de mensagem (por padrão um `AXTextArea` com descrição "Prompt"), confere que o campo está vazio, põe o foco nele, digita o texto com eventos de teclado enviados a esse app e confere que o texto chegou inteiro. Depois aperta **Return** e confere que o campo esvaziou.
   - Se o campo já tiver texto, ele não é mexido.
   - Se a entrega falhar, o texto fica copiado para você colar com ⌘V.
6. Respostas: antes de enviar, o app anota as mensagens que já estão na tela; depois observa a janela do app alvo por até 10 minutos. Uma resposta nova é lida em voz alta (voz do macOS no seu idioma) quando o texto dela para de mudar entre duas verificações.

## Compilar

Precisa do `swiftc` (Xcode Command Line Tools: `xcode-select --install`) e macOS 13 ou mais novo.

```bash
./build.sh                 # cria "./Skybridge Voice.app" aqui
open "Skybridge Voice.app"
```

O `install.sh` na raiz do repositório compila, coloca o app em `~/Applications` e faz abrir no login.

## Roteamento por voz e leitura da resposta (v0.3.0)

### Falar com outro chat

Se o app alvo tem vários chats (por exemplo vários agentes) e um atalho de troca rápida (por padrão **⌘K**), você pode dizer para qual chat vai a mensagem:

- **Nome no começo:** "Research, resume este artigo", "Support: qual o status?"
- **Com verbo:** "fala pro Research ...", "fala para o Research ...", "fala pra Research ...", "manda pro Support ...", "pergunta pro Assistant ...", "avisa o Research ...", "chama o Support ...", e em inglês "tell Research ...", "ask Support ...".
- **Só trocar de chat:** "troca pro Research", "abre o Support", "switch to Research", ou só o nome ("Research"). O chat abre e nada é enviado.
- **Linguagem livre:** antes do comando podem vir saudações e pedidos educados, sozinhos ou empilhados: "olá", "oi", "ei", "opa", "e aí", "bom dia", "boa tarde", "boa noite", "por favor", "pfv", "você", "vc", "consegue", "pode", "poderia", "quero", "queria", "preciso", "vamos", "bora", "me", "dá pra", "tem como" (e em inglês "hi", "hello", "hey", "please", "can you", "could you", "i want to"). Eles só são descartados quando vem um roteamento válido depois; senão a frase segue intacta. Ex.: "Olá, consegue trocar para o Research" troca para Research; "oi, abre o navegador" é enviado como está.
- **Verbos:** imperativo ou infinitivo, com ou sem preposição ("pro", "pra", "para o/a", "com o/a", "no", "na", "ao", "o", "a"). Conversa: "fala/falar", "conversa/conversar", "manda/mandar", "envia/enviar", "pergunta/perguntar", "avisa/avisar", "chama/chamar", "diz/dizer", "pede/pedir". Troca: "troca/trocar", "muda/mudar", "passa/passar" (aceitam nomes fora da lista se `allowDynamicTargets`), e "vai/ir", "abre/abrir", "entra/entrar", "coloca/colocar", que só roteiam para nomes da lista, para não confundir com pedidos comuns como "abre o navegador", "vai pro site" ou "coloca a música". "vai", "ir", "entra", "entrar", "coloca" e "colocar" precisam de preposição antes do nome. Em inglês: "tell", "ask", "send to", "talk to", "switch to", "go to" e "open" (estes dois só para nomes da lista).
- **Modificadores de voz** ("sem voz", "com voz"...) funcionam junto com essas aberturas e verbos, inclusive entre a abertura e o comando ("oi, sem voz, troca pro Research").

O reconhecimento ignora maiúsculas e acentos, e o nome só vale como palavra inteira no começo ("Researchers" não aciona "Research"). O prefixo é removido: o chat recebe só a mensagem.

Para trocar, o app traz o app alvo para a frente, aperta o atalho de troca, espera `openPaletteDelayMs`, digita o `query` da rota, espera `queryDelayMs`, aperta Return, espera `selectResultDelayMs` e então entrega a mensagem do jeito normal. O painel mostra "→ Research". Se a troca falhar, a mensagem fica copiada (⌘V) e não é enviada ao chat errado.

Com `allowDynamicTargets: true`, "fala pro <nome>" e "troca pro <nome>" também funcionam para nomes fora da lista: usa o nome falado até a primeira vírgula (ou a primeira palavra, se não houver vírgula). "Abre o ..." só vale para nomes da lista, porque é comum em pedidos normais ("abre o navegador").

Sem o bloco `routing` no `voice.json`, nada disso muda: tudo vai para o chat aberto, como na v0.2.0.

### Resposta falada ou silenciosa

`replyReadMode` escolhe quando a resposta é lida em voz alta:

| valor | comportamento |
|---|---|
| `next_only` | lê só a próxima resposta e para |
| `window` | lê as respostas novas por até 10 minutos (comportamento da v0.2.0) |
| `off` | silencioso |

Se `replyReadMode` não existir, vale o comportamento da v0.2.0: `window` quando `speakReplies` é `true`, `off` quando é `false`.

O menu da barra de menus tem **Leitura da resposta** com as três opções; a escolha vale até **Recarregar configuração**.

Na hora de falar, dá para mudar só aquela resposta, no começo ou no fim da frase:

- **Silencioso:** "sem voz", "silencioso", "no mudo", "não lê", "silent", "no voice". Ex.: "qual a previsão de amanhã, sem voz".
- **Com voz:** "com voz", "lê pra mim", "em voz alta", "speak", "read aloud". Ex.: "com voz, qual a previsão de amanhã". Funciona mesmo no modo silencioso (lê só a próxima resposta).

Essas palavras são removidas antes de enviar. Uma rota pode ter `"speak": true` ou `"speak": false` como padrão daquele chat; o modificador falado vale mais que a rota, e a rota vale mais que o modo.

### Envio automático após silêncio

Com `"autoSendSilenceSeconds": 3`, depois de falar não precisa apertar o atalho de novo: o app envia sozinho quando a transcrição fica 3 segundos sem mudar. O tempo só começa a contar depois que algum texto foi reconhecido, então dá para apertar ⌥G e pensar antes de falar. Cada novo trecho reconhecido reinicia a contagem. Apertar o atalho envia na hora, e Esc cancela; nos dois casos a contagem é cancelada, então não há envio duplicado. O envio automático passa pelo mesmo fluxo do envio manual, com roteamento e modificadores de voz.

O menu da barra de menus tem **Envio automático após 3s de silêncio** (mostra os segundos configurados) para ligar ou desligar sem mexer no JSON; se o JSON não define o tempo, ligar pelo menu usa 3 segundos. A escolha vale até **Recarregar configuração**. O log de inicialização mostra `autoSend=3s` ou `autoSend=off`, e cada envio automático gera a linha `envio automático após 3s de silêncio`.

### Conversa contínua

Com `"continuousConversation": true`, aperte ⌥G uma vez e converse sem apertar de novo entre uma fala e outra. O painel mostra "Contínuo · Esc encerra". Cada fala é enviada após o silêncio (`autoSendSilenceSeconds`; se estiver desligado, 3 segundos na conversa contínua), com roteamento e modificadores de voz.

- Se só trocou de chat, o microfone reabre sozinho depois de uns 0,8 s.
- Se a resposta vai ser lida em voz alta, o microfone fica desligado enquanto o robô responde e enquanto o Mac lê; uns 0,8 s depois do fim da leitura, ele reabre. Se nenhuma resposta for lida em 120 s, reabre mesmo assim.
- Se a resposta é silenciosa ("sem voz" ou modo silencioso), o app espera a resposta chegar e parar de mudar (ou até 45 s) e então reabre o microfone.

Para encerrar: aperte **Esc** (ouvindo, esperando ou durante a leitura), fale "encerrar conversa", "encerrar voz", "parar de ouvir", "parar conversa", "desligar voz", "chega por hoje", "stop listening" ou "end conversation" (esse texto não é enviado), ou desmarque **Modo conversa contínua** no menu da barra de menus. Durante a conversa contínua, o Esc fica reservado para encerrar.

## Configuração

`~/.skybridge/voice.json` (veja [`voice.example.json`](voice.example.json)):

| chave | padrão | significado |
|---|---|---|
| `locale` | `"en-US"` | idioma do reconhecimento e da voz, ex.: `"pt-BR"`, `"es-ES"`, `"fr-FR"` |
| `hotkey` | `"option+g"` | modificadores `option`, `cmd`, `ctrl`, `shift` + letra, número, `space`, `return` ou `f1`–`f12` |
| `targetApp` | `""` | bundle id (preferível) ou nome do app que recebe o texto; vazio = o app da frente quando o ditado começa |
| `targetName` | `"the assistant"` | nome mostrado no painel e no menu |
| `promptRole` | `"AXTextArea"` | papel (role) de Acessibilidade do campo de mensagem |
| `promptDescription` | `"Prompt"` | descrição de Acessibilidade do campo de mensagem; vazio = qualquer elemento com `promptRole` |
| `submit` | `true` | aperta Return depois de digitar ("Enviar sozinho") |
| `speakReplies` | `true` | lê as respostas novas em voz alta (usado quando falta `replyReadMode`) |
| `replyMode` | `"auto"` | `articles`: mensagens expostas como `AXDocumentArticle` com hora no fim do título; `text`: texto visível; `auto`: articles se achar, senão text |
| `userLabels` | `["Você", "You"]` | no modo `articles`, autores que são você, não o bot |
| `userLabelPrefixes` | `["Enviou mensagem", "Mensagem de"]` | o mesmo, por prefixo |
| `uiLanguage` | `""` | idioma do painel, `pt` ou `en`; vazio = conforme o `locale` |
| `replyReadMode` | (v0.2.0) | `next_only`, `window` ou `off` (veja abaixo). Sem a chave: `window` se `speakReplies`, senão `off` |
| `routing` | (ausente) | bloco opcional de roteamento por voz (veja abaixo). Sem o bloco, o roteamento fica desligado |
| `autoSendSilenceSeconds` | `0` | envia sozinho depois desse tempo sem nova transcrição (ex.: `3` = 3 segundos). `0` ou ausente = desligado |
| `continuousConversation` | `false` | conversa contínua: depois de ⌥G, volta a ouvir sozinho após cada resposta, até Esc ou uma frase de encerramento |

Bloco `routing`:

| chave | padrão | significado |
|---|---|---|
| `enabled` | `true` | liga o roteamento (o bloco presente já liga) |
| `switchShortcut` | `"cmd+k"` | atalho de troca rápida do app alvo |
| `openPaletteDelayMs` | `260` | espera depois do atalho, antes de digitar a busca |
| `queryDelayMs` | `250` | espera depois de digitar a busca, antes do Return |
| `selectResultDelayMs` | `420` | espera depois do Return, para o chat abrir |
| `allowDynamicTargets` | `true` | aceita "fala pro <nome>" para nomes fora da lista |
| `routes` | `[]` | lista de chats: `name` (nome falado e mostrado), `query` (texto digitado na busca; vazio = `name`), `aliases` (outras formas de falar), `speak` (`true`, `false` ou `null`) |

Para conferir como uma frase seria entendida, sem mexer em nenhum app:

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --analisar "Research, resume este artigo, sem voz"
```

O menu da barra de menus tem a opção **Enviar sozinho** e o submenu **Leitura da resposta**; eles valem sobre `submit`, `speakReplies` e `replyReadMode` até você escolher **Recarregar configuração**.

Para achar o bundle id de um app: `osascript -e 'id of app "Nome do App"'`. Para ver como um app expõe o campo de mensagem e as mensagens, use o `macax` do Conector do Mac (ação `tree`).

## Modos de teste pela linha de comando

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --version
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --transcrever audio.aiff
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --entregar "texto" --limpar    # digita, confere e apaga
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --mensagens
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --analisar "texto falado"
```

`--entregar` e `--mensagens` agem no app alvo, então use só quando for a intenção.

## Permissões do macOS

O macOS pergunta na primeira vez que o app abre. Se precisar, ligue em **Ajustes do Sistema → Privacidade e Segurança**:

- **Microfone**
- **Reconhecimento de Fala**
- **Acessibilidade** (chamada *Controle do Dispositivo e Acesso a Dados* em versões recentes) — necessária para achar o campo de mensagem, digitar e enviar.

Depois de recompilar o app, o macOS pode pedir a Acessibilidade de novo.

## Logs

`~/Library/Logs/skybridge-voice.log`. O log nunca guarda o texto ditado, só o tamanho dele.

## Licença

[MIT](../LICENSE)
