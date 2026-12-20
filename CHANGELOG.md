# Mudanças

## 0.2.0

O Fox passa a enxergar ao vivo e a usar imagens de objetivo. No teste do quebra-cabeça de 25 peças, ele foi de 8% em 3:38 para o quebra-cabeça inteiro em 2:10, sem ajuda.

- **Motor de visão:** com o Fox acordado, a tela chega ao vivo e fica só na memória (até 200 MB, nunca no disco). Ferramentas novas `wait_still` (espera a tela parar) e `changes` (só o que mudou). O consumo aparece no menu.
- **Referências:** biblioteca de imagens de objetivo com nome, com as ferramentas `ref_guardar`, `ref_lista`, `ref_localizar`, `ref_achar`, `ref_diferencas` e `ref_apagar`. O app avisa sempre que o Fox guarda uma, e só apaga com um "sim" puro.
- **`alinhar`:** leva uma peça ao lugar da referência, confere e se corrige sozinho.
- **Registro de tempos** de cada ferramenta e o script `scripts/resumo-tempos.swift`.
- **`foxdive://ouvir`** liga o modo conversa por um atalho (experimental).
- Ditado: uma fala com pausas não vira mais vários pedidos.

## 0.1.0

Primeira versão pública.

- Pedidos por voz (português, reconhecido no próprio Mac) ou por texto.
- Mãos do Claude: fotos da tela, lupa, leitura de botões por Acessibilidade, mouse (inclusive arrastes em etapas), teclado e apps.
- Confirmação antes de enviar, apagar, comprar, pagar ou postar; apps proibidos; sem linha de comando.
- Base de conhecimento por tópico, que o Fox consulta e completa sozinho.
- Vocabulário da voz editável.
- O bichinho com reações.
