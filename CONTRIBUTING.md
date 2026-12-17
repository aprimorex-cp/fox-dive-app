# Como contribuir

Obrigado pelo interesse no Fox Dive!

## Antes de começar

- Para uma mudança grande, abra primeiro uma *issue* contando o que quer fazer. Assim dá para combinar o caminho antes de você gastar tempo.
- Para falhas de segurança, **não abra issue pública**: siga o [SECURITY.md](SECURITY.md).

## Preparar o ambiente

Siga a seção "O que você precisa" do [README](README.md). Depois:

```bash
swift build
```

```bash
swift test
```

## Regras do projeto

- **Testes primeiro.** A lógica fica em `Sources/MaosCore` e é testada em `Tests/MaosCoreTests`. Toda mudança de comportamento chega com um teste que falhava antes dela.
- **Segurança não se afrouxa sem conversa.** Mudanças em `Policy`, `Permissions`, `Prompt` ou na lista de apps proibidos precisam explicar na descrição por que continuam seguras.
- **Nada sai do Mac.** O áudio do ditado e os dados do usuário ficam no computador. Não acrescente envio para serviços externos.
- **Português do Brasil** no texto que o usuário vê, nos comentários e nas mensagens de commit.
- Mantenha as mudanças pequenas e focadas: um assunto por *pull request*.

## Pull requests

1. Faça um fork e crie um *branch* a partir do `main`.
2. Rode `swift test` e confira que tudo passa.
3. Se mudou algo que o usuário vê, teste no app instalado (`scripts/build-app.sh`) e conte no PR o que testou.
4. Descreva o que mudou e por quê.

## Conduta

Seja respeitoso e construtivo. Este projeto segue o espírito do [Contributor Covenant](https://www.contributor-covenant.org/pt-br/version/2/1/code_of_conduct/).
