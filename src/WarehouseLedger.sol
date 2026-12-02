// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {FarmerLedger} from "./FarmerLedger.sol";

/**
 * @title WarehouseLedger
 * @notice Contrato central do RastroCafé: factory de FarmerLedger
 *         contabilidade de lastro e gerenciamento das propostas (handshake em 2 etapas).
 *
 * Invariante: warehouseOwnedCoffee <= totalStoredCoffee
 * (totalStoredCoffee - warehouseOwnedCoffee = soma do café custodiado de terceiros,
 *  incluindo saldo livre dos produtores e volumes bloqueados em propostas pendentes).
 */
contract WarehouseLedger {
    using SafeCast for uint256;

    // ============================= Tipos =============================

    enum ProposalType {
        Deposit,
        Withdraw,
        Sale
    }
    enum ProposalStatus {
        Pending,
        Approved,
        Rejected,
        Canceled
    }

    struct Proposal {
        uint256 id;
        ProposalType proposalType;
        ProposalStatus status;
        address farmer;
        uint256 amount;
        uint256 priceAtRequest; // cotação congelada (relevante em Sale)
        uint64 createdAt;
        uint64 resolvedAt;
    }

    // ============================= Estado =============================

    /// @notice Endereço do FarmerLedger molde usado para criar os clones.
    address public immutable farmerLedgerImplementation;

    /// @notice Gerente do armazém, com permissão administrativa.
    address public warehouseManager;

    /// @notice Total de sacas fisicamente no galpão (de terceiros + do armazém).
    uint256 public totalStoredCoffee;

    /// @notice Sacas de propriedade do próprio armazém, disponíveis para exportação.
    uint256 public warehouseOwnedCoffee;

    /// @notice Cotação de referência vigente da saca (em centavos de real).
    uint256 public currentPrice;

    /// @notice Quantidade de propostas criadas; também é o id da última proposta.
    uint256 public proposalCount;

    /// @notice Propostas por id (ids começam em 1).
    mapping(uint256 => Proposal) public proposals;

    /// @notice FarmerLedger de cada produtor cadastrado (produtor => ledger).
    mapping(address => address) public farmerLedgers;

    address[] private _farmers;

    // ============================= Erros =============================

    error NotManager();
    error NotRegisteredFarmer();
    error InvalidAddress();
    error AlreadyRegistered();
    error InvalidAmount();
    error InvalidPrice();
    error ProposalNotFound();
    error ProposalNotPending();
    error WrongProposalType();
    error NotProposalFarmer();
    error InsufficientFarmerBalance(uint256 available, uint256 requested);
    error InsufficientWarehouseCoffee(uint256 available, uint256 requested);

    // ============================= Eventos =============================

    event FarmerRegistered(address indexed farmer, address indexed ledger);
    event PriceUpdated(uint256 oldPrice, uint256 newPrice);
    event ManagerTransferred(address indexed oldManager, address indexed newManager);

    event ProposalCreated(
        uint256 indexed id,
        address indexed farmer,
        ProposalType indexed proposalType,
        uint256 amount,
        uint256 priceAtRequest
    );
    event DepositConfirmed(uint256 indexed id, address indexed farmer, uint256 amount);
    event WithdrawConfirmed(uint256 indexed id, address indexed farmer, uint256 amount);
    event SaleConfirmed(uint256 indexed id, address indexed farmer, uint256 amount, uint256 priceAtRequest);
    event ProposalRejected(uint256 indexed id, address indexed farmer, uint256 amount);
    event ProposalCanceled(uint256 indexed id, address indexed farmer, uint256 amount);
    event CoffeeExported(address indexed manager, uint256 amount, uint256 remainingOwned, uint256 remainingTotal);

    // ============================= Modifiers =============================

    modifier onlyManager() {
        if (msg.sender != warehouseManager) revert NotManager();
        _;
    }

    modifier onlyFarmer() {
        if (farmerLedgers[msg.sender] == address(0)) revert NotRegisteredFarmer();
        _;
    }

    /**
     * @notice Define o deployer como gerente e implanta o FarmerLedger molde.
     * @param initialPrice Cotação inicial da saca (deve ser > 0).
     */
    constructor(uint256 initialPrice) {
        if (initialPrice == 0) revert InvalidPrice();
        warehouseManager = msg.sender;
        currentPrice = initialPrice;
        emit PriceUpdated(0, initialPrice);
        farmerLedgerImplementation = address(new FarmerLedger());
    }

    /**
     * @notice Cadastra um produtor criando um clone de FarmerLedger para ele.
     * @param farmer Endereço da carteira do produtor (não pode ser zero nem já cadastrado).
     * @return ledger Endereço do FarmerLedger criado.
     */
    function registerFarmer(address farmer) external onlyManager returns (address ledger) {
        if (farmer == address(0)) revert InvalidAddress();
        if (farmerLedgers[farmer] != address(0)) revert AlreadyRegistered();

        // Clone determinístico: o endereço é previsível, permitindo emitir o evento antes de criá-lo.
        bytes32 salt = bytes32(uint256(uint160(farmer)));
        ledger = Clones.predictDeterministicAddress(farmerLedgerImplementation, salt);

        farmerLedgers[farmer] = ledger;
        _farmers.push(farmer);

        emit FarmerRegistered(farmer, ledger);

        Clones.cloneDeterministic(farmerLedgerImplementation, salt);
        FarmerLedger(ledger).initialize(address(this), farmer);
    }

    /**
     * @notice Atualiza a cotação de referência da saca.
     * @param newPrice Novo valor da saca (deve ser > 0).
     */
    function updatePrice(uint256 newPrice) external onlyManager {
        if (newPrice == 0) revert InvalidPrice();
        emit PriceUpdated(currentPrice, newPrice);
        currentPrice = newPrice;
    }

    /**
     * @notice Transfere o papel de gerente para outra carteira.
     * @param newManager Endereço do novo gerente (não pode ser zero).
     */
    function transferManager(address newManager) external onlyManager {
        if (newManager == address(0)) revert InvalidAddress();
        emit ManagerTransferred(warehouseManager, newManager);
        warehouseManager = newManager;
    }

    /**
     * @notice Etapa 1 do depósito: o gerente registra as sacas pesadas para um produtor.
     *         Nenhum saldo é alterado até o produtor confirmar.
     * @param farmer Produtor que receberá o crédito (deve estar cadastrado).
     * @param amount Quantidade de sacas pesadas (> 0).
     * @return id Id da proposta criada.
     */
    function proposeDeposit(address farmer, uint256 amount) external onlyManager returns (uint256 id) {
        if (farmerLedgers[farmer] == address(0)) revert NotRegisteredFarmer();
        if (amount == 0) revert InvalidAmount();
        id = _createProposal(ProposalType.Deposit, farmer, amount, 0);
    }

    /**
     * @notice Etapa 2 do depósito: o produtor confirma o recebimento.
     *         Credita o saldo do produtor e aumenta o estoque físico total.
     * @param id Id de uma proposta Deposit pendente destinada ao chamador.
     */
    function confirmDeposit(uint256 id) external onlyFarmer {
        Proposal storage p = _getPending(id, ProposalType.Deposit);
        if (p.farmer != msg.sender) revert NotProposalFarmer();

        p.status = ProposalStatus.Approved;
        p.resolvedAt = block.timestamp.toUint64();

        totalStoredCoffee += p.amount;

        emit DepositConfirmed(id, p.farmer, p.amount);

        FarmerLedger(farmerLedgers[p.farmer]).increaseBalance(p.amount);
    }

    /**
     * @notice Etapa 1 do resgate: o produtor solicita a retirada física.
     *         O volume é debitado do saldo imediatamente (bloqueio contra gasto duplo).
     * @param amount Sacas a retirar (> 0 e <= saldo livre do produtor).
     * @return id Id da proposta criada.
     */
    function requestWithdraw(uint256 amount) external onlyFarmer returns (uint256 id) {
        id = _createProposal(ProposalType.Withdraw, msg.sender, amount, 0);
        _lockFarmerBalance(msg.sender, amount);
    }

    /**
     * @notice Etapa 2 do resgate: o gerente confirma a entrega física.
     *         Reduz o estoque físico total do armazém.
     * @param id Id de uma proposta Withdraw pendente.
     */
    function confirmWithdraw(uint256 id) external onlyManager {
        Proposal storage p = _getPending(id, ProposalType.Withdraw);

        p.status = ProposalStatus.Approved;
        p.resolvedAt = block.timestamp.toUint64();

        // Invariante preservada: o volume pertence ao produtor, não ao armazém.
        totalStoredCoffee -= p.amount;

        emit WithdrawConfirmed(id, p.farmer, p.amount);
    }

    /**
     * @notice Etapa 1 da venda: o produtor propõe vender sacas ao armazém.
     *         Bloqueia o saldo e congela a cotação vigente na proposta.
     * @param amount Sacas a vender (> 0 e <= saldo livre do produtor).
     * @return id Id da proposta criada.
     */
    function requestSale(uint256 amount) external onlyFarmer returns (uint256 id) {
        id = _createProposal(ProposalType.Sale, msg.sender, amount, currentPrice);
        _lockFarmerBalance(msg.sender, amount);
    }

    /**
     * @notice Etapa 2 da venda: o gerente aceita a proposta.
     *         Transfere a titularidade das sacas ao armazém, sem alterar o estoque físico total.
     * @param id Id de uma proposta Sale pendente.
     */
    function confirmSale(uint256 id) external onlyManager {
        Proposal storage p = _getPending(id, ProposalType.Sale);

        p.status = ProposalStatus.Approved;
        p.resolvedAt = block.timestamp.toUint64();

        // Titularidade passa ao armazém; estoque físico total não muda.
        warehouseOwnedCoffee += p.amount;

        emit SaleConfirmed(id, p.farmer, p.amount, p.priceAtRequest);
    }

    /**
     * @notice O gerente recusa uma proposta pendente.
     *         Em Withdraw e Sale, devolve o saldo bloqueado ao produtor.
     * @param id Id da proposta pendente.
     */
    function rejectProposal(uint256 id) external onlyManager {
        Proposal storage p = _getPending(id);

        p.status = ProposalStatus.Rejected;
        p.resolvedAt = block.timestamp.toUint64();

        emit ProposalRejected(id, p.farmer, p.amount);

        _releaseLockedBalance(p);
    }

    /**
     * @notice O produtor cancela uma proposta pendente em seu nome.
     *         Em Withdraw e Sale, devolve o saldo bloqueado.
     * @param id Id da proposta pendente (o chamador deve ser o produtor dela).
     */
    function cancelProposal(uint256 id) external onlyFarmer {
        Proposal storage p = _getPending(id);
        if (p.farmer != msg.sender) revert NotProposalFarmer();

        p.status = ProposalStatus.Canceled;
        p.resolvedAt = block.timestamp.toUint64();

        emit ProposalCanceled(id, p.farmer, p.amount);

        _releaseLockedBalance(p);
    }

    /**
     * @notice Registra a saída externa de sacas do armazém (exportação ou revenda).
     *         Só pode usar café de propriedade do armazém; reverte se exceder esse saldo.
     * @param amount Sacas a exportar (> 0 e <= warehouseOwnedCoffee).
     */
    function exportCoffee(uint256 amount) external onlyManager {
        if (amount == 0) revert InvalidAmount();
        if (amount > warehouseOwnedCoffee) {
            revert InsufficientWarehouseCoffee(warehouseOwnedCoffee, amount);
        }

        warehouseOwnedCoffee -= amount;
        totalStoredCoffee -= amount;

        emit CoffeeExported(msg.sender, amount, warehouseOwnedCoffee, totalStoredCoffee);
    }

    /// @notice Lista os endereços de todos os produtores cadastrados.
    function getFarmers() external view returns (address[] memory) {
        return _farmers;
    }

    /// @notice Quantidade de produtores cadastrados.
    function farmerCount() external view returns (uint256) {
        return _farmers.length;
    }

    /**
     * @notice Saldo livre de sacas de um produtor (exclui volumes bloqueados em propostas).
     * @param farmer Endereço do produtor (deve estar cadastrado).
     */
    function farmerBalance(address farmer) external view returns (uint256) {
        address ledger = farmerLedgers[farmer];
        if (ledger == address(0)) revert NotRegisteredFarmer();
        return FarmerLedger(ledger).coffeeBalance();
    }

    /// @notice Café de terceiros sob custódia (saldo livre + bloqueado em propostas pendentes).
    function customerCoffee() external view returns (uint256) {
        return totalStoredCoffee - warehouseOwnedCoffee;
    }

    /// @dev Cria e armazena uma proposta Pending e emite ProposalCreated.
    function _createProposal(ProposalType t, address farmer, uint256 amount, uint256 price)
        private
        returns (uint256 id)
    {
        id = ++proposalCount; // ids começam em 1
        proposals[id] = Proposal({
            id: id,
            proposalType: t,
            status: ProposalStatus.Pending,
            farmer: farmer,
            amount: amount,
            priceAtRequest: price,
            createdAt: block.timestamp.toUint64(),
            resolvedAt: 0
        });
        emit ProposalCreated(id, farmer, t, amount, price);
    }

    /// @dev Retorna a proposta se existir e estiver Pending; reverte caso contrário.
    function _getPending(uint256 id) private view returns (Proposal storage p) {
        if (id == 0 || id > proposalCount) revert ProposalNotFound();
        p = proposals[id];
        if (p.status != ProposalStatus.Pending) revert ProposalNotPending();
    }

    /// @dev Igual a _getPending, mas também exige o tipo de proposta esperado.
    function _getPending(uint256 id, ProposalType expected) private view returns (Proposal storage p) {
        p = _getPending(id);
        if (p.proposalType != expected) revert WrongProposalType();
    }

    /// @dev Bloqueia saldo: debita do FarmerLedger (o volume fica retido na proposta).
    function _lockFarmerBalance(address farmer, uint256 amount) private {
        if (amount == 0) revert InvalidAmount();
        FarmerLedger ledger = FarmerLedger(farmerLedgers[farmer]);
        uint256 available = ledger.coffeeBalance();
        if (amount > available) revert InsufficientFarmerBalance(available, amount);
        ledger.decreaseBalance(amount);
    }

    /// @dev Devolve o saldo bloqueado (apenas Withdraw/Sale; Deposit não bloqueia nada).
    function _releaseLockedBalance(Proposal storage p) private {
        if (p.proposalType == ProposalType.Deposit) return;
        FarmerLedger(farmerLedgers[p.farmer]).increaseBalance(p.amount);
    }
}
