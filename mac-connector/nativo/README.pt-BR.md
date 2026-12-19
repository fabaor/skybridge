# macax: Acessibilidade do macOS em milissegundos

Parte do conector do Mac do [Skybridge](../README.pt-BR.md) ([English](../README.md)).

Ferramenta de linha de comando (Swift, só frameworks da Apple) que deixa uma IA ler e usar qualquer app do Mac pela árvore de Acessibilidade (AX), sem depender de print. Substitui o osascript/System Events do ui.sh, que levava segundos (ou dezenas de segundos) para ler uma janela.

- Sem daemon: abrir o programa custa cerca de 10 ms.
- Precisa da permissão de Acessibilidade (e Gravação de Tela para o ocr) para quem roda o comando (por exemplo, o Grok Bot ou o Terminal).
- Regra de uso: ler e abrir à vontade. Mudar configuração, digitar em documento real, enviar, apagar ou comprar só com o seu OK na hora.

## Compilar

~~~
cd ~/mac-conector/nativo
swiftc -O -swift-version 5 macax.swift -o macax
~~~

## Formato

Um comando JSON, por argumento ou por stdin (use - ou nada):

~~~
./macax '{"action":"apps"}'
echo '{"action":"status"}' | ./macax
./macax --pretty '{"action":"windows","app":"Finder"}'
~~~

Resposta de um passo: {"action","ok","ms","data"} ou {"action","ok":false,"ms","error"}.

Lote (batch): vários passos numa chamada só. Campos de fora (como app) valem de padrão para todos os passos. stopOnError é true por padrão e o lote para no primeiro erro.

~~~
./macax '{"action":"batch","app":"Ajustes","steps":[
  {"action":"open_app"},
  {"action":"press","role":"AXButton","title":"Geral","exact":true},
  {"action":"wait_for","role":"AXButton","title":"Sobre"},
  {"action":"press","role":"AXButton","title":"Sobre"},
  {"action":"wait_for","title":"Apple M1"},
  {"action":"find","role":"AXStaticText","limit":100}
]}'
~~~

Resposta do lote: {"action":"batch","ok","ms","stoppedAt"?,"steps":[...]}. Código de saída 0 se tudo deu certo, 1 se algo falhou, 2 se o JSON é inválido.

## Como apontar para um elemento

- app: nome (como aparece no Dock, ex.: Notas, Editor de Texto), nome do arquivo (System Settings), bundle id (com.apple.Notes) ou pid. Sem app, usa o app da frente.
- window: parte do título (sem acento e sem maiúsculas) ou o número da janela. Sem window, usa a janela em foco.
- scope: "app" para incluir barra de menus e todas as janelas.
- role / subrole: AXButton ou só Button. title: texto contido em título, descrição, valor ou id (nos Ajustes o nome do botão vem em desc). exact:true exige igualdade. index: qual resultado usar.
- path: caminho devolvido por tree/find, por exemplo w0/0/2/1. w0 é a janela 0, m é a barra de menus, a é o app; os números são posições em AXChildren. O caminho vale enquanto a tela não mudar; em roteiros prefira role/title.
- id (ex.: com.apple.systempreferences.general.about) aparece nos resultados quando o app define.

## Ações

| action | o que faz | extras |
|---|---|---|
| status | permissões (axTrusted, screenRecording) e versão (0.2.1) | |
| apps | apps abertos | all:true inclui apps de segundo plano |
| open_app | abre por nome ou bundle id e espera a janela existir | timeoutMs (10000), wait:false, activate:false. Devolve launched:true se o app não estava aberto |
| windows | janelas (título, frame, path) | app opcional (sem app, lista todos, mais lento) |
| tree | árvore AX plana com path, role, title/desc/value, enabled, selected, frame | depth (6), maxNodes (400), compact:false mostra grupos vazios |
| find | busca por role e/ou title | limit (50), depth (20) |
| press | AXPress; se o elemento não tem, tenta selecionar a linha ou subir até 4 pais | dry:true só mostra o que apertaria |
| focus | foca um elemento (com critérios) ou traz o app e a janela para a frente | |
| type | digita texto (Unicode) no app indicado ou no que está em foco; com app, minimiza o que estiver na frente e confere o texto depois (veja "Segurança de foco e conferência") | verify:false pula a conferência; checkFocus, expectWindow, allowDialog (abaixo). Só em documento rascunho que você criou |
| key | atalho: cmd+shift+n, return, escape, tab, left, f5... | app opcional (com app, minimiza o que estiver na frente antes). Devolve focusChanged; expectFocusChange:true dá erro se o foco não mudou de elemento |
| menu | sem path lista a barra; path lista o submenu | press:true executa o item (cuidado) |
| wait_for | espera um elemento aparecer | timeoutMs (5000), gone:true espera sumir |
| enable_ax | liga AXManualAccessibility no app (Electron passa a mostrar a tela inteira); já é automático em apps Electron, desligue com autoAx:false | app |
| ocr | print + Vision (pt-BR e en-US); devolve texto, frame e center de cada linha em pontos da tela | app/window, screen:true, region:[x,y,w,h], fast:true |
| click_at | clique em x,y (pontos da tela). Plano B para apps sem AX | button:"right", clicks:2 |
| numbered_screenshot | print da janela (ou da tela, com screen:true) com os elementos clicáveis numerados. Usa a árvore AX: botões, links, campos, caixas, menus pop-up, sliders, abas e outros elementos com AXPress. Deixa de fora o que está desabilitado, fora da janela, coberto ou repetido. Salva o PNG anotado em ~/.skybridge-tmp/cliques-numerados.png e o mapa em ~/.skybridge-tmp/cliques-numerados.json, e devolve a lista (number, role, text, path, cx, cy, rect) em pontos da tela | app/window, screen:true, out, map, limit (150) |
| click_number | clica no centro (cx, cy) do item number do último mapa salvo. dry:true só mostra onde clicaria | number, map, doubleClick:true ou clicks:2, button:"right", dry:true |
| sleep | espera ms | |

## Exemplos

Listar os itens de uma janela do Finder:
~~~
./macax '{"action":"find","app":"Finder","window":"Mesa","role":"AXImage","limit":50}'
~~~

Ler a barra lateral dos Ajustes:
~~~
./macax '{"action":"find","app":"Ajustes","role":"AXButton","limit":60}'
~~~

Ver o que o menu Arquivo tem, sem executar nada:
~~~
./macax '{"action":"menu","app":"Finder","path":["Arquivo"]}'
~~~

OCR de uma janela e clique no texto achado (use o center devolvido):
~~~
./macax '{"action":"ocr","app":"Ajustes"}'
./macax '{"action":"click_at","x":176,"y":429}'
~~~

Cliques numerados:
~~~
./macax --pretty '{"action":"numbered_screenshot","app":"Finder"}'
open ~/.skybridge-tmp/cliques-numerados.png
./macax '{"action":"click_number","number":3}'
~~~
O mapa vale enquanto a janela não mudar de lugar nem de conteúdo; se mudou, rode numbered_screenshot de novo. Também dá para usar pelo ui.sh: `ui.sh numerar` e `ui.sh clicar-numero 3`.

## Limites conhecidos

- Os Ajustes carregam a barra lateral sob demanda: itens fora da tela chegam com frame [0,900,0,0], mas o AXPress funciona.
- O app Notas com a folha de boas-vindas aberta esconde a barra lateral da árvore AX: só aparecem os botões da folha. Feche a folha primeiro (com o seu OK).
- Apps Electron (Claude, Obsidian, Cursor, Slack, VS Code) são detectados e ganham AXManualAccessibility sozinhos; a primeira chamada espera ~0,6 s para o app montar a árvore. No Claude isso levou de 5 para 88 elementos.
- Apps desenhados à mão podem expor pouco; use ocr + click_at.
- type e key vão para o app por pid; confira antes qual janela está em foco.
- A busca por nome do app usa o nome localizado: "Ajustes" (não "Ajustes do Sistema") e "Editor de Texto"; o bundle id sempre funciona.

## Segurança de foco e conferência (versão 0.2.1)

Sem os campos novos, o comportamento antigo continua igual, com duas exceções: type e key passam a cuidar do foco quando vem app, e type passa a conferir o texto depois de digitar (verify:false desliga).

Antes de digitar ou mandar tecla (type e key), só quando o pedido traz app, a janela da frente é minimizada e o pedido segue:

- Se outro app está na frente, ou uma janela de outro app cobre a janela do app pedido, o macax MINIMIZA essa janela (AXMinimized), traz o app pedido para a frente, confere de novo e só então digita. Nunca fecha janela, nunca clica em botão e nunca minimiza a janela do próprio app pedido. O resultado traz "minimizadas" com o que foi minimizado (ex.: "minimizei a janela \"X\" de Safari"). Para restaurar, clique no ícone da janela no Dock.
- Se a janela de outro app não tem botão de minimizar (ex.: diálogo do sistema), o passo falha sem enviar nada e diz qual janela é. Não fecha nem clica.
- Diálogo ou folha do próprio app (AXModal, AXDialog, AXSystemDialog ou AXSheet): não dá para minimizar e o macax não fecha nem clica nele. Ele tenta trazer a janela principal do app para a frente; se o diálogo continuar bloqueando, falha sem digitar e explica o que fez. Se o pedido é justamente para esse diálogo, use allowDialog:true.
- expectWindow: se vier, o macax usa a janela do app cujo título contém esse texto (sem acento e sem maiúsculas) e a traz para a frente; se não existir, falha. Serve para escolher a janela entre várias do mesmo app, como a janela de compra do XLSXEditor.
- checkFocus:false desliga tudo isso (nada é minimizado nem conferido).
- A cobertura é lida pelo CGWindowList (não precisa de Gravação de Tela). Não enxerga janelas de nível especial (painéis flutuantes, barra de menus, Dock) nem janelas em outro Espaço.
- Sem app, não há checagem de foco: a tecla vai para o app da frente, como antes.

Depois de type, o macax lê o AXValue do elemento focado e devolve:

- verified:true quando o texto aparece no valor lido (e apareceu mais vezes do que antes de digitar), com valueLength.
- verified:false e reason quando não dá para conferir: o elemento não expõe AXValue, não há elemento focado ou é campo de senha (que nunca é lido).
- ok:false (erro) quando o campo expõe o valor mas o texto não está lá, com o final do valor lido. O texto já foi enviado para o app, então confira a tela antes de repetir.

Limites: a conferência só vale para elementos com AXValue como texto ou número, e apps que atualizam o valor com atraso maior que 400 ms podem dar falso erro (use verify:false). Tab dentro do texto de type não muda de célula: para mudar de célula use key tab, de preferência com expectFocusChange:true.
