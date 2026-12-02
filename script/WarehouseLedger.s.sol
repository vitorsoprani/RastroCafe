// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {WarehouseLedger} from "../src/WarehouseLedger.sol";

/**
 * @notice Deploy do RastroCafé. O FarmerLedger molde é implantado pelo próprio
 *         constructor do WarehouseLedger, e quem faz o broadcast vira o warehouseManager.
 *
 * Exemplo (keystore criado com `cast wallet import`):
 *   INITIAL_PRICE=100000 forge script script/DeployWarehouseLedger.s.sol:DeployWarehouseLedger \
 *     --rpc-url $RPC_URL --account deployer --broadcast --verify
 */
contract WarehouseLedgerScript is Script {
    function run() external returns (WarehouseLedger warehouse) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);
        warehouse = new WarehouseLedger(1);
        vm.stopBroadcast();

        console.log("Chain ID:                 ", block.chainid);
        console.log("WarehouseLedger:          ", address(warehouse));
        console.log("FarmerLedger (molde):     ", warehouse.farmerLedgerImplementation());
        console.log("warehouseManager:         ", warehouse.warehouseManager());
        console.log("Cotacao inicial:          ", warehouse.currentPrice());
    }
}
