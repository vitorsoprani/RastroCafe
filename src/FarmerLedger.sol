// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title FarmerLedger
 * @notice Cofre individual de custódia de um produtor. Usado como molde de
 *         clones criados pelo WarehouseLedger.
 * @dev Nenhuma função de mutação é acessível ao produtor: apenas o WarehouseLedger
 *      pode alterar o saldo.
 */
contract FarmerLedger {
    address public warehouseLedger;
    address public farmer;
    uint256 public coffeeBalance; // saldo livre custodiado (em sacas)

    bool private _initialized;

    error AlreadyInitialized();
    error NotWarehouseLedger();
    error InvalidAddress();
    error InsufficientBalance(uint256 available, uint256 requested);

    event Initialized(address indexed warehouseLedger, address indexed farmer);
    event BalanceIncreased(uint256 amount, uint256 newBalance);
    event BalanceDecreased(uint256 amount, uint256 newBalance);

    modifier onlyWarehouseLedger() {
        if (msg.sender != warehouseLedger) revert NotWarehouseLedger();
        _;
    }

    /// @dev Trava o contrato molde.
    constructor() {
        _initialized = true;
    }

    /// @notice Substitui o constructor nos clones. Executável uma única vez.
    function initialize(address _warehouseLedger, address _farmer) external {
        if (_initialized) revert AlreadyInitialized();
        if (_warehouseLedger == address(0) || _farmer == address(0)) revert InvalidAddress();

        _initialized = true;
        warehouseLedger = _warehouseLedger;
        farmer = _farmer;

        emit Initialized(_warehouseLedger, _farmer);
    }

    function increaseBalance(uint256 amount) external onlyWarehouseLedger {
        coffeeBalance += amount;
        emit BalanceIncreased(amount, coffeeBalance);
    }

    function decreaseBalance(uint256 amount) external onlyWarehouseLedger {
        if (amount > coffeeBalance) revert InsufficientBalance(coffeeBalance, amount);
        coffeeBalance -= amount;
        emit BalanceDecreased(amount, coffeeBalance);
    }
}
