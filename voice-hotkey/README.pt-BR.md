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
| `speakReplies` | `true` | lê as respostas novas em voz alta ("Ler a resposta em voz") |
| `replyMode` | `"auto"` | `articles`: mensagens expostas como `AXDocumentArticle` com hora no fim do título; `text`: texto visível; `auto`: articles se achar, senão text |
| `userLabels` | `["Você", "You"]` | no modo `articles`, autores que são você, não o bot |
| `userLabelPrefixes` | `["Enviou mensagem", "Mensagem de"]` | o mesmo, por prefixo |
| `uiLanguage` | `""` | idioma do painel, `pt` ou `en`; vazio = conforme o `locale` |

O menu da barra de menus tem as opções **Enviar sozinho** e **Ler a resposta em voz**; elas valem sobre `submit` e `speakReplies` até você escolher **Recarregar configuração**.

Para achar o bundle id de um app: `osascript -e 'id of app "Nome do App"'`. Para ver como um app expõe o campo de mensagem e as mensagens, use o `macax` do Conector do Mac (ação `tree`).

## Modos de teste pela linha de comando

```bash
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --version
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --transcrever audio.aiff
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --entregar "texto" --limpar    # digita, confere e apaga
"Skybridge Voice.app/Contents/MacOS/SkybridgeVoice" --mensagens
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
