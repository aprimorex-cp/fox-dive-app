# Segurança

O Fox Dive controla o mouse, o teclado e os apps do Mac, então falhas de segurança são levadas a sério.

## Como relatar

**Não abra uma issue pública.** Use o recurso **Report a vulnerability** (aba *Security* do repositório no GitHub), que manda o relato em particular para quem mantém o projeto.

Conte:
- o que acontece e o que deveria acontecer;
- os passos para reproduzir;
- a versão do macOS e do app (commit).

## O que conta como falha de segurança

Por exemplo:
- o Fox conseguir usar o Terminal, a linha de comando ou um app da lista de proibidos;
- texto mostrado na tela (página, e-mail, documento) fazer o Fox agir como se fosse um pedido do usuário;
- o Fox enviar, apagar, comprar, pagar ou postar sem a confirmação do usuário;
- o Fox digitar senhas, códigos ou dados de cartão;
- outro programa ou usuário do Mac conseguir mandar ações pelo socket das mãos;
- áudio ou dados do usuário saindo do Mac.
