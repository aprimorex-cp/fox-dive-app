<div align="center">

# 🦊 Fox Dive

**Peça em voz alta. O Claude faz no seu Mac.**

App nativo de macOS que deixa o Claude usar o computador por você: abre apps, clica, digita, arrasta e lê a tela sozinho, em português, sem pedir aprovação a cada passo.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Licença MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue)
![Português do Brasil](https://img.shields.io/badge/idioma-pt--BR-009739)
![241 testes](https://img.shields.io/badge/testes-241-brightgreen)

</div>

Um bichinho laranja, o Fox, fica num canto da tela, mostra o que está fazendo e responde num balão de fala. Ele usa a **sua assinatura do Claude** pelo Claude Code, ouve no próprio Mac (o áudio nunca sai do computador) e aprende com o que faz.

> **Projeto independente.** O Fox Dive não é um produto da Anthropic nem tem ligação oficial com ela. Ele usa o [Claude Code](https://code.claude.com/docs), instalado e com login feito por você, e respeita os termos de uso da sua conta.

> **Aviso:** o Fox controla de verdade o mouse, o teclado e os apps do seu Mac. Leia a seção [Segurança](#segurança) antes de usar e fique por perto enquanto ele trabalha. O software é fornecido "como está", sem garantia (veja a [licença](LICENSE)).

## Destaques

| | |
|---|---|
| 🎙️ **Voz em português, sem internet** | Modo conversa contínuo: você fala um pedido depois do outro. "Para" interrompe na hora. |
| 👁️ **Motor de visão** | Com o Fox acordado, a tela chega ao vivo na memória. Ele espera a tela parar de mudar e olha só o pedaço que mudou. |
| 🖼️ **Referências** | Guarda imagens de objetivo com nome (o modelo de um quebra-cabeça, um layout) e compara a tela com elas em vez de lembrar. |
| 🎯 **`alinhar`** | Leva uma peça ao lugar que a referência mostra, confere e se corrige sozinho, num passo só. |
| 📚 **Base de conhecimento** | Anota o que aprende, separado por assunto, e consulta antes de trabalhar. |
| 🛡️ **Limites no próprio app** | Pergunta antes de enviar, apagar, comprar ou postar. Nunca digita senhas. Esc ou mexer o mouse para tudo. |

### O teste do quebra-cabeça

Para medir o quanto o Fox enxerga e age bem, usamos um quebra-cabeça online de 25 peças, sem nenhuma ajuda humana:

| | Antes das referências | Com o motor de visão e as referências |
|---|---|---|
| Resultado | 8% montado | **100% montado** |
| Tempo | 3:38 | **2:10** |
| Ferramentas usadas | 75 | **46** |

Ele guardou o modelo do jogo como referência, localizou as 24 peças soltas numa chamada só (0,3 s), levou todas ao lugar em dois lotes de arraste e usou o `alinhar` só para acertar as que não encaixaram.

## Como funciona

- Usa a **sua assinatura do Claude** por meio do Claude Code instalado no Mac. Não precisa de chave de API.
- O Claude Code fica aberto em segundo plano, pronto para responder. O primeiro pedido costuma começar em uns 5 segundos.
- As "mãos" do Claude são um conector próprio do app. Ele tira fotos da tela, lê os botões das janelas pelos recursos de Acessibilidade do macOS e simula mouse e teclado.
- A voz é reconhecida no próprio Mac, em português. O áudio não sai do computador.

```mermaid
flowchart LR
    V["🎙️ Voz ou texto"] --> A["Fox Dive<br/>app da barra de menus"]
    A -- pedido --> C["Claude Code<br/>(sua assinatura)"]
    C -- ferramentas --> M["Mãos do Fox<br/>conector MCP local"]
    M --> T["Tela, mouse,<br/>teclado e apps"]
    E["👁️ Motor de visão<br/>tela ao vivo na RAM"] --> M
    R["🖼️ Referências"] --> M
    M -. "confirmação antes<br/>de agir" .-> A
```

## O que você precisa

- Um Mac com **macOS 15 ou mais novo**. No macOS 26 ou mais novo, o ditado usa o motor novo de fala da Apple, que acerta mais.
- Uma conta do Claude com acesso ao Claude Code (por exemplo, os planos Pro ou Max).
- **Xcode 26 ou mais novo** instalado (pela App Store). O código usa recursos do macOS 26 quando estão disponíveis, e só o Xcode 26 os conhece na hora de compilar. **Não precisa abrir o Xcode**: o script usa só o compilador que vem dentro dele, pela linha de comando. As Ferramentas de Linha de Comando sozinhas não bastam, porque não trazem uma peça que a interface do app (SwiftUI) precisa para compilar.
- **Opcional:** um certificado **Apple Development** no Acesso às Chaves. Com ele, a assinatura do app é a mesma a cada compilação, e o macOS mantém as permissões quando você atualiza. Sem ele, o script assina o app de forma provisória ("ad hoc"): funciona igual, mas a cada compilação o macOS pede as permissões de novo.
- O **Claude Code** instalado e com login feito na sua conta. O app procura o `claude` em `~/.local/bin`, `/opt/homebrew/bin` e `/usr/local/bin`.
- **Git**, para baixar o código. Ele já vem com o Xcode.

Se o Xcode acabou de ser instalado, rode uma vez, no Terminal, estes dois comandos (eles pedem a senha do Mac). O primeiro diz ao sistema para usar o compilador do Xcode; o segundo aceita a licença sem abrir o Xcode:

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

```bash
sudo xcodebuild -license accept
```

Se você ainda não tem o Claude Code, instale pelo instalador oficial (veja a [documentação](https://code.claude.com/docs) para outras formas):

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

Para conferir o Claude Code:

```bash
claude --version
```

Para fazer login na sua conta (abre o navegador):

```bash
claude auth login
```

## Instalação

1. Baixe o código:

   ```bash
   git clone https://github.com/aprimorex-cp/fox-dive-app.git
   ```

2. Compile e instale. O script compila pela linha de comando (sem abrir o Xcode) e gera e assina `~/Applications/Fox Dive.app`. A primeira compilação leva alguns minutos:

   ```bash
   cd fox-dive-app && scripts/build-app.sh
   ```

3. Abra o app:

   ```bash
   open "$HOME/Applications/Fox Dive.app"
   ```

4. Libere as permissões em **Ajustes do Sistema → Privacidade e Segurança** para **Fox Dive**:
   - **Acessibilidade:** mouse, teclado e leitura das janelas.
   - **Gravação de Tela:** para ele ver a tela.
   - **Microfone** e **Reconhecimento de Fala:** o macOS pede na primeira vez que você usar a voz.

   Depois de liberar Acessibilidade e Gravação de Tela, feche o app pelo ícone de mãozinha na barra de menus (**Sair**) e abra de novo.

5. Faça um teste: aperte **Control + Espaço**, digite "abre a Calculadora e faz 12 vezes 8" e aperte Enter.

Para atualizar, rode `git pull` na pasta do código e depois `scripts/build-app.sh` de novo. Com o certificado Apple Development, as permissões continuam valendo; sem ele, ligue de novo Acessibilidade e Gravação de Tela depois de cada atualização.

## Como usar

| Atalho | O que faz |
|---|---|
| **Control + Espaço** | Abre o campo para digitar um pedido |
| **Option + Espaço** | Liga ou desliga o modo conversa (voz) |
| Clique no bichinho | Abre o campo de pedido, ou fecha o balão |
| Arrastar o bichinho | Muda de lugar. Ele lembra a posição |
| **Esc**, mexer o mouse ou o botão ⏹ | Para tudo na hora |

**Modo conversa:** aperte Option + Espaço uma vez e vá falando, um pedido depois do outro, sem apertar mais nada. A frase termina depois de 1,8 segundo de silêncio.
- Diga **"para"** (ou "para, para", "Fox, para", "para de jogar", "chega", "espera", "cancela") para interromper o que ele está fazendo.
- Diga **"tchau"** ou **"pode parar de ouvir"** para desligar o microfone. Ele também desliga sozinho depois de 2 minutos sem fala.
- Um pedido novo no meio de uma tarefa troca a tarefa depois de 1,5 segundo; o balão mostra "Vou trocar para…". Nesse tempo, **Option + Espaço** cancela a troca e ele continua o que estava fazendo. Uma palavra solta, como "ok" ou "hum", não interrompe nada.
- **Option + Espaço** só desliga o microfone: a tarefa em andamento continua.
- O ditado usa o motor novo de reconhecimento de fala da Apple (macOS 26 ou mais novo, português já instalado no Mac), que roda sem internet e acerta mais. Sem ele, o Fox usa o motor antigo do macOS. Nenhum dos dois manda áudio para fora do Mac.
- A frase termina com 1,8 s de silêncio no microfone (medido pelo som, não pelo ditado, que atrasa). Se a frase parou no meio ("E veja se…", "manda pra…"), ele espera mais 1,2 s pelo resto. Pausas curtas no meio da fala não apagam o começo: cada trecho é guardado e a frase chega inteira. O meio segundo de áudio antes de uma frase fechar vai junto para a próxima.
- **Configurações → Sessões do Fox** mostra quanto as conversas guardadas (com os prints) ocupam, limpa sozinho acima de um limite (300 MB por padrão; 100 MB, 500 MB, 1 GB ou nunca) e tem o botão "Limpar sessões antigas agora". A sessão em uso, a base de conhecimento e o vocabulário nunca são apagados.
- Para corrigir uma palavra do ditado, peça ao Fox ("quando eu falo Nuvem Pro, o ditado escreve Nova Pro"): ele usa a ferramenta `add_voice_correction`, que só acrescenta uma regra ao vocabulário, nunca mexe em palavras de comando (sim, não, para…) e avisa no balão com 📖. A pasta do app continua fechada para ele.
- Nas perguntas de sim ou não, dá para responder com uma frase inteira: "sim, mas tira o emoji", "não, manda primeiro para a Ana" ou outro pedido. Qualquer coisa que não seja sim nunca conta como aprovação.

**O bichinho** mostra o estado:
- dorme quando está parado;
- levanta as orelhas quando está ouvindo;
- digita no notebook enquanto trabalha;
- mostra um "?" quando precisa de confirmação;
- sorri no fim, ou fica triste se deu erro.

A resposta fica no balão até você fechar no X ou fazer outro pedido, e tem um botão para copiar.

**Vocabulário da voz:** se o ditado erra uma palavra sua, ensine em **Vocabulário da voz**, no menu. Uma regra por linha, por exemplo `Claudio, Cloud => Claude`: o ditado passa a preferir "Claude" e, se ainda errar, o app troca antes de o texto chegar ao Fox. `=> Fox Dive` sozinho só ensina a palavra. Vale a partir da próxima frase.

**Base de conhecimento:** o Fox guarda o que aprende em documentos separados por assunto (navegador, WhatsApp Web, quebra-cabeça…), na pasta `~/Library/Application Support/FoxDive/conhecimento/`, um arquivo `.md` por tópico. Cada documento tem um título, uma linha "Quando usar:", uma linha "Veja também: [[outro-tópico]]" e as lições, uma por linha começando com "- ", em seções "## …".

- Em cada pedido vão só as lições de `gerais.md` e um índice curto dos outros tópicos. Antes de trabalhar num assunto, o Fox abre o tópico com `read_topic`.
- Quando resolve algo que deu trabalho, ele anota com `remember` no tópico certo (na seção "## Novas"), e o balão mostra "📝 Aprendi (tópico): …". Se nenhum tópico serve, ele cria um novo, com uma frase de quando usar.
- O Fox só acrescenta: nunca apaga nem reescreve lições. Um tópico com 60 lições recusa a próxima e avisa no balão para você organizar. A base tem no máximo 40 tópicos.
- Recusa senhas, códigos e números de cartão. As lições são só dicas: nunca mudam as regras de segurança.
- Para ler, corrigir ou apagar lições, use **Base de conhecimento do Fox…** no menu do app (abre a pasta).
- Na primeira vez, a pasta começa com algumas lições gerais em `gerais.md`.

**Motor de visão:** com o Fox acordado, o app recebe a tela principal ao vivo e guarda só os últimos segundos na memória. Com isso o Claude pega a foto na hora, espera a tela parar de mudar (`wait_still`) e vê só o pedaço que mudou desde a última olhada (`changes`).
- Só roda com o Fox acordado. Para com o Fox dormindo, depois de 2 minutos sem comando e quando você aperta Esc ou mexe no mouse. Com um app proibido na frente, apaga o que guardou.
- Nenhum quadro da tela vai para o disco: tudo fica na RAM, com teto de 200 MB.
- O consumo aparece no menu da barra de menus, na linha "Motor de visão" (ligado ou parado, memória, quadros por segundo e processador).
- Dois registros na pasta `~/Library/Application Support/FoxDive/`, cada um com no máximo 1 MB: `ferramentas-tempos.log` (quanto tempo levou cada ferramenta) e `motor-consumo.log` (o consumo do motor, a cada 10 s). Para resumir os tempos de uma tarefa: `swift scripts/resumo-tempos.swift <arquivo> <início> <fim>`.

**Referências:** uma biblioteca de imagens de objetivo (o modelo de um quebra-cabeça, a referência de um jogo, um layout) que o Fox guarda com nome para comparar com a tela, em vez de lembrar.
- Fica em `~/Library/Application Support/FoxDive/referencias/`, em JPEG, e permanece lá até você mandar apagar.
- O Fox guarda sozinho, mas o app sempre avisa no balão e no histórico: "🖼️ Guardei a referência…".
- Teto de 200 MB: o aviso aparece a partir de 80% e a linha "Referências" do menu mostra quantas há e quanto ocupam. Cheia, a biblioteca recusa novas até você apagar.
- Só você apaga: `ref_apagar` abre a confirmação e só remove com um "sim" puro. Um "sim, mas…" não apaga. O Fox nunca sobrescreve uma referência.
- As capturas de referência saem sem a seta do mouse e nunca incluem janelas de apps proibidos, nem as que estão atrás de outras.

| Ferramenta | O que faz |
|---|---|
| `ref_guardar` | Guarda uma imagem de objetivo com nome e motivo |
| `ref_lista` | Lista as referências guardadas |
| `ref_localizar` | Diz onde pedaços da tela aparecem na referência, até 30 áreas por chamada |
| `ref_achar` | Acha uma área da referência na tela e diz a semelhança |
| `ref_diferencas` | Mostra as regiões da tela que ainda diferem da referência |
| `ref_apagar` | Apaga uma referência, depois da sua confirmação |
| `alinhar` | Leva uma peça ao lugar da referência usando peças já encaixadas como régua, arrasta e corrige sozinho (conta como um passo) |

O `alinhar` serve para mais do que quebra-cabeças: montar um slide ou um diagrama a partir de um print, organizar ícones e cartões, outros jogos de arrastar. Ele precisa que a coisa tenha a mesma cara no modelo e na tela, não gira nem muda o tamanho das peças e só arrasta.

**Ligar pela Siri ou por um atalho (experimental):** abrir o endereço `foxdive://ouvir` liga o modo conversa. Dá para pôr esse endereço num atalho do app Atalhos e chamar pela Siri. O endereço só liga o microfone: nenhum endereço manda pedido ou ação ao Fox.

**Reações:** emojis saem do bichinho e sobem até sumir, de acordo com o que ele faz ou sente.

| Quando | Reação |
|---|---|
| Dormindo (parado por uns 25 segundos) | 💤 |
| Acorda com um clique | 👋 |
| Ouvindo | 👂 🎵 |
| Recebe um pedido | 💭 |
| Trabalhando | ⌨️ 💻 ✨ 🤓 |
| Pergunta antes de agir | ❓ 🤔 |
| Termina a tarefa | 👍 ✅ 🎉 |
| Você agradece ou elogia ("valeu", "obrigado", "perfeito", "mandou bem") | ❤️ 💖 🥰 |
| Você ri ("kkkk", "haha", "rsrs") | 😂 🤣 😆 |
| Você cumprimenta ("oi", "bom dia") | 👋 😊 |
| Deu erro | 😵‍💫 💦 |
| Você manda parar | ✋ |

Para ver todas as reações sem fazer pedidos, abra o app no modo demonstração:

```bash
open "$HOME/Applications/Fox Dive.app" --args --demo
```

**Exemplos:**
- "abre a Calculadora e faz 12 vezes 8"
- "abre a pasta Downloads", e depois "agora fecha ela"
- "abre o g1.globo.com no navegador"
- "monta esse quebra-cabeça" (com um quebra-cabeça online aberto)

**Menu da barra de menus:**
- **Falar** e **Digitar**: o mesmo que os atalhos.
- **Configurações…**: liga ou desliga o que o Claude pode fazer, escolhe o modelo e o nível de esforço do Fox, o microfone do ditado, os conectores, e edita a lista de apps proibidos.
- **Histórico**: os pedidos e respostas da sessão.
- **Nova conversa**: começa do zero.
- **Sair**: fecha o app e o Claude Code que ele abriu.

## Segurança

O Claude age sem pedir aprovação a cada passo, então os limites ficam no próprio app:

- **Confirmação** antes de enviar mensagem ou e-mail, apagar, comprar, pagar ou postar. Sem resposta em 50 segundos, conta como "não".
- **Nunca** digita senhas, códigos de verificação ou dados de cartão, e nunca conclui um pagamento.
- **Sem linha de comando:** as ferramentas de terminal do Claude Code ficam desligadas.
- **Apps proibidos por padrão:** Terminal, iTerm, Acesso às Chaves, Ajustes do Sistema, Editor de Scripts, Automator, Atalhos, VS Code, Xcode e o próprio app. Se um deles vier para a frente no meio de uma ação, ela é interrompida. A lista é editável em **Configurações…**.
- **Abrir arquivos:** só pastas, arquivos comuns e endereços http ou https. Scripts, programas e arquivos que abririam num app proibido são recusados.
- **Texto da tela não é ordem:** o que aparece em páginas, e-mails ou documentos é tratado como informação, nunca como instrução.
- **Conectores** do Claude Code (os de `~/.claude.json`) vêm desligados. Cada um pode ficar só leitura ou leitura e escrita.
- **Limites:** no máximo 80 passos por pedido. Uma borda laranja aparece em volta da tela enquanto o Claude está no controle.

## Para desenvolver

```bash
swift build
```

```bash
swift test
```

**Estrutura:**
- `Sources/MaosCore`: a lógica testável.
  - `Brain`: mantém o Claude Code aberto e conversa com ele.
  - `Policy` e `Permissions`: as regras de segurança.
  - `MCPServer` e `HandsSocket`: o conector das mãos.
  - `Prompt`: as instruções do Claude.
  - `FrameRing`, `FrameDiff`, `FrameFreshness`, `MotorRules`: o motor de visão (memória, mudanças, quando ligar e desligar).
  - `RefMatcher`, `RefRuler`, `RefLibrary`, `RefDiff`, `AlignGeometry`: as referências e o `alinhar`.
- `Sources/FoxDive`: o app.
  - `Hands`: tela, mouse, teclado e apps. `HandsReferences`: as ferramentas de referência.
  - `Motor`: a captura ao vivo da tela.
  - `Controller`: liga as partes.
  - `Balloon`: o bichinho e o balão.
  - `Voice`, `Hotkeys`, `Takeover`, `SettingsView`.
- `Tests/MaosCoreTests`: os testes.

O mesmo executável roda em dois modos:
- como app de barra de menus;
- com `--mcp`, como o servidor do conector das mãos que o Claude Code chama.

As duas partes conversam por um socket local, que só o seu usuário consegue abrir, protegido por um código secreto. Os dois ficam em `~/Library/Application Support/FoxDive/`.

## Onde ficam os dados

Tudo fica no seu Mac, em `~/Library/Application Support/FoxDive/`:

- `settings.json`: as configurações.
- `vocabulario.txt`: o vocabulário da voz.
- `conhecimento/`: a base de conhecimento do Fox.
- `referencias/` e `referencias.json`: a biblioteca de referências.
- `ferramentas-tempos.log` e `motor-consumo.log`: os registros de tempo e de consumo, com no máximo 1 MB cada.
- `cerebro/`: a pasta onde o Claude Code roda; as conversas dele ficam em `~/.claude/projects/`, como as de qualquer sessão do Claude Code.

## Desinstalar

1. Feche o app pelo menu (**Sair**).
2. Apague `~/Applications/Fox Dive.app`.
3. Se quiser apagar também as configurações, as referências e o que o Fox aprendeu, apague a pasta `~/Library/Application Support/FoxDive/`.
4. Em **Ajustes do Sistema → Privacidade e Segurança**, tire o Fox Dive de Acessibilidade e Gravação de Tela.

## Contribuir

Veja [CONTRIBUTING.md](CONTRIBUTING.md). Para relatar uma falha de segurança, veja [SECURITY.md](SECURITY.md).

## Licença

MIT. Veja o arquivo [LICENSE](LICENSE).
