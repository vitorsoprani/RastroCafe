# RastroCafé

**Auditoria pública e garantia matemática de lastro físico para armazéns de café na blockchain Ethereum.**

O **RastroCafé** é uma aplicação descentralizada (DApp) projetada para trazer transparência e segurança às operações de armazenagem e comercialização de café *commodity*. O sistema atua como um livro-razão público, imutável e auditável *on-chain*, garantindo que um armazém nunca venda ou exporte mais café do que realmente possui.

---

## O Problema

Armazéns gerais de café costumam operar sob um modelo híbrido:
1. **Custódia:** Guardam sacas de café pertencentes a produtores e cooperativas.
2. **Comercialização:** Compram café diretamente dos produtores pela cotação do dia para exportação ou revenda futura.

A falta de transparência contábil nessa operação abre margem para a **venda a descoberto (reserva fracionária)**: o armazém comercializa sacas pertencentes aos clientes em momentos de alta no mercado, apostando que os produtores optarão por vender o saldo financeiramente no futuro em vez de solicitar a retirada física. Quando grandes produtores decidem resgatar seus lotes simultaneamente, o armazém não possui o lastro físico correspondente.

## A Solução

O **RastroCafé** separa o registro de custódia (feito na blockchain) da liquidação financeira (realizada *off-chain* pelos meios bancários tradicionais). Por meio de contratos inteligentes, o sistema impõe regras rígidas que impedem movimentações unilaterais e bloqueiam matematicamente qualquer tentativa de venda a descoberto.

### Principais Pilares

* **Trava Matemática de Lastro:** O sistema segrega o **estoque físico total** no galpão do **estoque de propriedade do armazém**. O contrato inteligente bloqueia automaticamente qualquer registro de exportação ou saída externa que ultrapasse a quantidade de sacas legitimamente adquiridas dos produtores.
* **Dupla Confirmação (*Handshake* em 2 Etapas):** Nenhuma alteração no saldo de um produtor ocorre sem o aval mútuo. Toda movimentação funciona no fluxo **Proposta $\rightarrow$ Confirmação ou Recusa**.
* **Congelamento de Cotação (*Snapshot*):** Ao propor uma venda ao armazém, o produtor trava a cotação vigente naquele exato instante, protegendo-se contra alterações unilaterais de preço durante a análise do pedido.
* **Reserva Imediata de Saldo:** Ao solicitar um resgate ou propor uma venda, as sacas ficam imediatamente reservadas em análise, evitando pedidos duplicados sobre o mesmo lote e retornando ao saldo livre caso a proposta seja cancelada ou recusada.
* **Cofres Individuais Isolados:** Cada produtor cadastrado recebe seu próprio contrato individual de custódia, orquestrado exclusivamente pelo contrato central do armazém.
* **Auditoria Pública em Tempo Real:** Qualquer pessoa pode consultar os números consolidados do galpão, o saldo de clientes sob custódia e o histórico completo de solicitações.

---

## Perfis e Fluxo de Operações

A interface web adapta-se automaticamente à carteira conectada via **MetaMask**, exibindo os controles específicos de cada papel:

### Gerente do Armazém (`warehouseManager`)
* **Gestão de Produtores e Cotação:** Cadastra novos produtores (instanciando seus cofres individuais) e atualiza a cotação de referência da saca.
* **Registro de Depósitos:** Lança a quantidade de sacas pesadas na entrada do armazém *(aguarda confirmação do produtor para efetivar o crédito)*.
* **Análise de Solicitações:** Confirma entregas físicas de resgate e aceita ou recusa propostas de venda enviadas pelos produtores.
* **Exportação / Saída Externa:** Registra a saída de café próprio do armazém para venda externa ou exportação, respeitando o limite do saldo adquirido.

### Produtor / Cooperativa (`farmer`)
* **Confirmação de Depósitos:** Valida a pesagem registrada pelo armazém para incorporar as sacas ao seu saldo livre.
* **Retirada Física:** Solicita o resgate de sacas armazenadas para retirada no galpão.
* **Venda ao Armazém:** Propõe a venda de sacas livres com base na cotação vigente no momento do pedido.
* **Gestão de Pedidos:** Pode cancelar suas próprias solicitações enquanto estiverem pendentes de análise.

---

## Arquitetura do Sistema

O backend é estruturado em dois contratos inteligentes em **Solidity**, utilizando o padrão de proxies mínimos (**EIP-1167 / OpenZeppelin Clones**) para otimizar o custo de criação de contas individuais:

```text
+-------------------------------------------------------------------+
|                          WarehouseLedger                          |
|     (Contrato Central, Factory de Clones & Regras de Lastro)      |
|                                                                   |
|  • Controla o estoque físico total e o estoque próprio do galpão  |
|  • Gerencia a cotação vigente e a fila de solicitações            |
|  • Valida permissões e executa o fluxo de dupla confirmação       |
+---------------------------------+---------------------------------+
                                  |
             Instancia e gerencia | (acesso exclusivo)
                                  v
+-------------------------------------------------------------------+
|                      FarmerLedger (Clones)                        |
|               (Cofre Individual de Cada Produtor)                 |
|                                                                   |
|  • Armazena o saldo individual custodiado do produtor             |
|  • Protegido contra alterações diretas sem aval do contrato pai   |
+-------------------------------------------------------------------+
