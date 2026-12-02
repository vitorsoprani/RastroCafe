# RastroCafé — Especificação de Requisitos e Arquitetura

## 1. Visão Geral do Projeto

O **RastroCafé** é uma aplicação descentralizada (DApp) desenvolvida na rede Ethereum para auditoria egarantia de lastro físico em armazéns gerais de café.

### O Problema
Empresas armazenadoras de café costumam operar sob um modelo híbrido:
1. **Custódia:** Guardam sacas de café pertencentes a produtores e cooperativas.
2. **Comercialização:** Compram café diretamente dos produtores pela cotação do dia para exportação ou revenda futura.

A falta de transparência contábil nessa operação abre margem para a **venda a descoberto (reserva fracionária)**: o armazém comercializa sacas pertencentes aos clientes em momentos de alta no mercado, apostando que os produtores optarão por vender o saldo financeiramente no futuro em vez de solicitar a retirada física. Quando grandes produtores decidem resgatar seus lotes simultaneamente, o armazém não possui o lastro físico correspondente.

### A Solução
O **RastroCafé** atua como uma ledger pública, imutável e auditável *on-chain* (enquanto a liquidação financeira ocorre *off-chain*). O sistema impõe **travas matemáticas de lastro** e um **fluxo de dupla confirmação (Handshake em 2 etapas)**, garantindo que:
* Nenhuma movimentação envolvendo o café de um produtor ocorra sem o consentimento de ambas as partes.
* O armazém só possa exportar ou comercializar externamente o volume de café que legitimamente adquiriu dos produtores.

---

## 2. Atores do Sistema

* **`warehouseManager` (Gerente do Armazém):** Responsável pela administração do contrato central, cadastro de produtores, atualização da cotação de referência, lançamento de pesagens de depósito, análise de solicitações de resgate/venda e execução de exportações do estoque próprio.
* **`farmer` (Produtor / Cooperativa):** Detentor de um contrato individual de custódia (*ledger* pessoal). Pode confirmar depósitos lançados pelo armazém, solicitar o resgate físico de suas sacas, propor a venda de seu estoque pela cotação vigente ou cancelar propostas pendentes.

---

## 3. Requisitos Funcionais

* **RF01 — Cadastro de Produtores:** O `warehouseManager` deve ser capaz de registrar novos produtores, instanciando automaticamente um contrato individual de custódia vinculado ao endereço da carteira do produtor.
* **RF02 — Gestão de Cotação:** O `warehouseManager` deve poder atualizar manualmente o valor de referência da saca de café (`currentPrice`) no contrato principal.
* **RF03 — Fluxo de Depósito (2 Etapas):**
  1. O `warehouseManager` registra uma proposta de depósito informando o produtor e a quantidade de sacas pesadas.
  2. O `farmer` correspondente confirma o recebimento, efetivando o crédito em seu contrato individual e incrementando o estoque físico total do armazém.
* **RF04 — Fluxo de Resgate Físico (2 Etapas):**
  1. O `farmer` solicita a retirada de uma quantidade de sacas (limitada ao seu saldo livre). O sistema bloqueia esse volume imediatamente para evitar gasto duplo.
  2. O `warehouseManager` confirma a entrega física, abatendo o estoque físico total do armazém.
* **RF05 — Fluxo de Venda ao Armazém (2 Etapas):**
  1. O `farmer` cria uma proposta de venda de $X$ sacas. O sistema bloqueia o saldo e **congela a cotação vigente** no momento da solicitação.
  2. O `warehouseManager` aceita ou recusa a proposta. Se aceita, a titularidade das sacas é transferida do produtor para o estoque próprio do armazém, sem alterar o estoque físico total no galpão.
* **RF06 — Recusa e Cancelamento de Propostas:** Propostas com status `Pendente` podem ser recusadas pelo `warehouseManager` ou canceladas pelo `farmer` solicitante, liberando imediatamente qualquer saldo previamente bloqueado.
* **RF07 — Exportação / Saída do Armazém (Unilateral):** O `warehouseManager` pode registrar a saída externa (exportação ou revenda) de sacas pertencentes exclusivamente ao armazém, desde que a quantidade seja menor ou igual ao saldo próprio (`warehouseOwnedCoffee`).

---

## 4. Requisitos Não Funcionais e Segurança

* **RNF01 — Garantia Estrita de Lastro (Invariante Contábil):** O contrato deve segregar o estoque físico total (`totalStoredCoffee`) do estoque de propriedade do armazém (`warehouseOwnedCoffee`), revertendo qualquer tentativa de exportação que exceda o saldo próprio.
* **RNF02 — Isolamento e Blindagem de Contratos Filhos:** Os contratos individuais dos produtores (`FarmerLedger`) não devem expor funções públicas de alteração de saldo diretamente ao produtor; toda mutação de estado deve ser orquestrada exclusivamente pelo contrato central (`WarehouseLedger`).
* **RNF03 — Eficiência de Gas:** A criação de contratos individuais para cada produtor deve utilizar proxies mínimos (*Clones*), reduzindo significativamente o custo de implantação na rede.
* **RNF04 — Auditabilidade Orientada a Eventos:** Todas as transições de estado (cadastros, propostas, confirmações, recusas, cancelamentos e exportações) devem emitir eventos indexados para rastreamento histórico e atualização reativa da interface web.

---

## 5. Arquitetura do Sistema

O backend é estruturado em dois contratos inteligentes escritos em Solidity, utilizando a biblioteca **OpenZeppelin (`Clones.sol`)**:

```text
+-------------------------------------------------------------------+
|                           WarehouseLedger                         |
|  (Ponto de Entrada, Factory EIP-1167, Contabilidade & Handshakes) |
|                                                                   |
|  - warehouseManager: address                                      |
|  - totalStoredCoffee: uint256      (Físico total no galpão)       |
|  - warehouseOwnedCoffee: uint256   (Propriedade do armazém)       |
|  - currentPrice: uint256           (Cotação vigente)              |
|  - proposals[id]: Proposal         (Fila de solicitações)         |
+---------------------------------+---------------------------------+
                                  |
            Clona e inicializa    |  Chamadas exclusivas
                                  |  (onlyWarehouseLedger)
                                  v
+-------------------------------------------------------------------+
|                      FarmerLedger (Clones)                        |
|               (Cofre Individual de Cada Produtor)                 |
|                                                                   |
|  - warehouseLedger: address                                       |
|  - farmer: address                                                |
|  - coffeeBalance: uint256          (Saldo custodiado do cliente)  |
+-------------------------------------------------------------------+
```

### Responsabilidades dos Contratos

1. **`WarehouseLedger.sol` (Contrato Central & Factory):**
   * Atua como única interface de escrita para produtores e gerente.
   * Implanta clones mínimos do `FarmerLedger` via `Clones.clone(implementationAddress)` e executa a inicialização (`initialize`).
   * Mantém a máquina de estados das propostas (`Pending`, `Approved`, `Rejected`, `Canceled`).
   * Valida regras de negócio, permissões e invariantes antes de invocar alterações nos contratos filhos.

2. **`FarmerLedger.sol` (Contrato Molde & Instâncias Clonadas):**
   * Armazena o endereço do produtor e seu saldo custodiado (`coffeeBalance`).
   * Substitui o `constructor` tradicional por uma função `initialize` protegida contra reexecução (requisito estrutural do padrão de clones).
   * Protege todas as funções de incremento e decremento de saldo com o modificador `onlyWarehouseLedger`.

---

## 6. Matriz de Operações e Transições de Estado

| Operação | Ator | Validações Principais | Impacto no Estado |
| :--- | :--- | :--- | :--- |
| **`registerFarmer`** | `warehouseManager` | Endereço válido e ainda não cadastrado | Clona `FarmerLedger`, inicializa e vincula o produtor. |
| **`updatePrice`** | `warehouseManager` | `newPrice > 0` | Atualiza `currentPrice`. |
| **`proposeDeposit`** | `warehouseManager` | Produtor cadastrado e `amount > 0` | Cria proposta `Deposit` com status `Pending`. |
| **`confirmDeposit`** | `farmer` | Chamador é o produtor da proposta `Pending` | Marca `Approved`, soma `amount` no `FarmerLedger` e em `totalStoredCoffee`. |
| **`requestWithdraw`** | `farmer` | `amount <= (coffeeBalance - lockedCoffee)` | Subtrai `amount` do `FarmerLedger` e cria proposta `Withdraw` (`Pending`). |
| **`confirmWithdraw`** | `warehouseManager` | Proposta `Withdraw` está `Pending` | Marca `Approved` e subtrai de `totalStoredCoffee`. |
| **`requestSale`** | `farmer` | `amount <= coffeeBalance` | Subtrai `amount` em `coffeeBalance` e cria proposta `Sale` (`Pending`) congelando `currentPrice`. |
| **`confirmSale`** | `warehouseManager` | Proposta `Sale` está `Pending` | Marca `Approved` e soma `amount` em `warehouseOwnedCoffee`. |
| **`rejectProposal`** | `warehouseManager` | Proposta está `Pending` | Marca `Rejected` e soma `amount` em `coffeeBalance` (se aplicável). |
| **`cancelProposal`** | `farmer` | Chamador é o dono da proposta `Pending` | Marca `Canceled` e soma `amount` em `coffeeBalance` (se aplicável). |
| **`exportCoffee`** | `warehouseManager` | `amount <= warehouseOwnedCoffee` | Subtrai `amount` de `warehouseOwnedCoffee` e de `totalStoredCoffee`. |
