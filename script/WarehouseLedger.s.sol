// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {WarehouseLedger} from "../src/WarehouseLedger.sol";

/**
 * @notice Deploy do RastroCafé. O FarmerLedger molde é implantado pelo próprio
 *         constructor do WarehouseLedger, e quem faz o broadcast vira o warehouseManager.
 *
 * A conta que assina vem da linha de comando (--account / --private-key / --ledger),
 * nunca do código. A cotação inicial vem da variável de ambiente INITIAL_PRICE
 * (inteiro; com 2 casas decimais, 100000 = R$ 1.000,00).
 *
 * Exemplo (keystore criado com `cast wallet import deployer --interactive`):
 *   INITIAL_PRICE=100000 forge script script/WarehouseLedger.s.sol:WarehouseLedgerScript \
 *     --rpc-url sepolia --account deployer --broadcast
 */
contract WarehouseLedgerScript is Script {
    function run() external returns (WarehouseLedger warehouse) {
        uint256 initialPrice = vm.envUint("INITIAL_PRICE");

        vm.startBroadcast();
        warehouse = new WarehouseLedger(initialPrice);
        vm.stopBroadcast();

        console.log("Chain ID:                 ", block.chainid);
        console.log("WarehouseLedger:          ", address(warehouse));
        console.log("FarmerLedger (molde):     ", warehouse.farmerLedgerImplementation());
        console.log("warehouseManager:         ", warehouse.warehouseManager());
        console.log("Cotacao inicial:          ", warehouse.currentPrice());
    }
}
