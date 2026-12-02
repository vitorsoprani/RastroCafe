// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {FarmerLedger} from "../src/FarmerLedger.sol";

contract FarmerLedgerTest is Test {
    FarmerLedger internal implementation; // molde (travado)
    FarmerLedger internal ledger; // clone inicializado

    address internal warehouse = makeAddr("warehouse");
    address internal farmer = makeAddr("farmer");
    address internal stranger = makeAddr("stranger");

    uint256 internal constant BALANCE = 100;

    function setUp() public {
        implementation = new FarmerLedger();
        ledger = _freshClone();
        ledger.initialize(warehouse, farmer);
    }

    // ───────────────────────────── Helpers ─────────────────────────────

    /// Clone ainda não inicializado.
    function _freshClone() internal returns (FarmerLedger) {
        return FarmerLedger(Clones.clone(address(implementation)));
    }

    function _credit(uint256 amount) internal {
        vm.prank(warehouse);
        ledger.increaseBalance(amount);
    }

    // ───────────────────────────── Molde (implementation) ─────────────────────────────

    function test_Implementation_RevertsWhen_Initialized() public {
        vm.expectRevert(FarmerLedger.AlreadyInitialized.selector);
        implementation.initialize(warehouse, farmer);
    }

    function test_Implementation_HasNoStateAfterDeploy() public view {
        assertEq(implementation.warehouseLedger(), address(0));
        assertEq(implementation.farmer(), address(0));
        assertEq(implementation.coffeeBalance(), 0);
    }

    // ───────────────────────────── initialize ─────────────────────────────

    function test_Initialize_SetsWarehouseLedger() public view {
        assertEq(ledger.warehouseLedger(), warehouse);
    }

    function test_Initialize_SetsFarmer() public view {
        assertEq(ledger.farmer(), farmer);
    }

    function test_Initialize_StartsWithZeroBalance() public view {
        assertEq(ledger.coffeeBalance(), 0);
    }

    function test_Initialize_EmitsInitialized() public {
        FarmerLedger fresh = _freshClone();

        vm.expectEmit(address(fresh));
        emit FarmerLedger.Initialized(warehouse, farmer);
        fresh.initialize(warehouse, farmer);
    }

    function test_Initialize_RevertsWhen_AlreadyInitialized() public {
        vm.expectRevert(FarmerLedger.AlreadyInitialized.selector);
        ledger.initialize(warehouse, farmer);
    }

    function test_Initialize_RevertsWhen_ReinitializedByWarehouse() public {
        vm.prank(warehouse);
        vm.expectRevert(FarmerLedger.AlreadyInitialized.selector);
        ledger.initialize(stranger, stranger);
    }

    function test_Initialize_RevertsWhen_WarehouseIsZeroAddress() public {
        FarmerLedger fresh = _freshClone();

        vm.expectRevert(FarmerLedger.InvalidAddress.selector);
        fresh.initialize(address(0), farmer);
    }

    function test_Initialize_RevertsWhen_FarmerIsZeroAddress() public {
        FarmerLedger fresh = _freshClone();

        vm.expectRevert(FarmerLedger.InvalidAddress.selector);
        fresh.initialize(warehouse, address(0));
    }

    function test_Initialize_AllowsRetryAfterInvalidAddressRevert() public {
        FarmerLedger fresh = _freshClone();

        vm.expectRevert(FarmerLedger.InvalidAddress.selector);
        fresh.initialize(address(0), farmer);

        fresh.initialize(warehouse, farmer);
        assertEq(fresh.warehouseLedger(), warehouse);
    }

    // ───────────────────────────── Clones ─────────────────────────────

    function test_Clone_IsEip1167MinimalProxy() public view {
        bytes memory expected =
            abi.encodePacked(hex"363d3d373d3d3d363d73", address(implementation), hex"5af43d82803e903d91602b57fd5bf3");
        assertEq(address(ledger).code, expected);
    }

    function test_Clone_HasIndependentStateFromOtherClones() public {
        FarmerLedger other = _freshClone();
        other.initialize(stranger, stranger);
        _credit(BALANCE);

        assertEq(ledger.coffeeBalance(), BALANCE);
        assertEq(other.coffeeBalance(), 0);
        assertEq(other.warehouseLedger(), stranger);
        assertEq(ledger.warehouseLedger(), warehouse);
    }

    function test_Clone_Uninitialized_RejectsBalanceChanges() public {
        FarmerLedger fresh = _freshClone();

        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        fresh.increaseBalance(1);
    }

    // ───────────────────────────── increaseBalance ─────────────────────────────

    function test_IncreaseBalance_AddsToBalance() public {
        _credit(BALANCE);
        assertEq(ledger.coffeeBalance(), BALANCE);
    }

    function test_IncreaseBalance_AccumulatesAcrossCalls() public {
        _credit(30);
        _credit(70);
        assertEq(ledger.coffeeBalance(), 100);
    }

    function test_IncreaseBalance_EmitsBalanceIncreased() public {
        _credit(30);

        vm.expectEmit(address(ledger));
        emit FarmerLedger.BalanceIncreased(70, 100);
        _credit(70);
    }

    function test_IncreaseBalance_AcceptsZeroAmount() public {
        _credit(BALANCE);
        _credit(0);
        assertEq(ledger.coffeeBalance(), BALANCE);
    }

    function test_IncreaseBalance_RevertsWhen_CallerIsFarmer() public {
        vm.prank(farmer);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.increaseBalance(BALANCE);
    }

    function test_IncreaseBalance_RevertsWhen_CallerIsStranger() public {
        vm.prank(stranger);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.increaseBalance(BALANCE);
    }

    function testFuzz_IncreaseBalance_RevertsWhen_CallerIsNotWarehouse(address caller) public {
        vm.assume(caller != warehouse);

        vm.prank(caller);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.increaseBalance(BALANCE);
    }

    function testFuzz_IncreaseBalance_Accumulates(uint128 a, uint128 b) public {
        _credit(a);
        _credit(b);
        assertEq(ledger.coffeeBalance(), uint256(a) + uint256(b));
    }

    function test_IncreaseBalance_RevertsWhen_Overflow() public {
        _credit(type(uint256).max);

        vm.prank(warehouse);
        vm.expectRevert();
        ledger.increaseBalance(1);
    }

    // ───────────────────────────── decreaseBalance ─────────────────────────────

    function test_DecreaseBalance_SubtractsFromBalance() public {
        _credit(BALANCE);

        vm.prank(warehouse);
        ledger.decreaseBalance(40);

        assertEq(ledger.coffeeBalance(), 60);
    }

    function test_DecreaseBalance_AllowsDrainingEntireBalance() public {
        _credit(BALANCE);

        vm.prank(warehouse);
        ledger.decreaseBalance(BALANCE);

        assertEq(ledger.coffeeBalance(), 0);
    }

    function test_DecreaseBalance_EmitsBalanceDecreased() public {
        _credit(BALANCE);

        vm.expectEmit(address(ledger));
        emit FarmerLedger.BalanceDecreased(40, 60);
        vm.prank(warehouse);
        ledger.decreaseBalance(40);
    }

    function test_DecreaseBalance_RevertsWhen_AmountExceedsBalance() public {
        _credit(BALANCE);

        vm.prank(warehouse);
        vm.expectRevert(abi.encodeWithSelector(FarmerLedger.InsufficientBalance.selector, BALANCE, BALANCE + 1));
        ledger.decreaseBalance(BALANCE + 1);
    }

    function test_DecreaseBalance_RevertsWhen_BalanceIsZero() public {
        vm.prank(warehouse);
        vm.expectRevert(abi.encodeWithSelector(FarmerLedger.InsufficientBalance.selector, 0, 1));
        ledger.decreaseBalance(1);
    }

    function test_DecreaseBalance_KeepsBalanceWhen_Reverted() public {
        _credit(BALANCE);

        vm.prank(warehouse);
        vm.expectRevert();
        ledger.decreaseBalance(BALANCE + 1);

        assertEq(ledger.coffeeBalance(), BALANCE);
    }

    function test_DecreaseBalance_RevertsWhen_CallerIsFarmer() public {
        _credit(BALANCE);

        vm.prank(farmer);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.decreaseBalance(1);
    }

    function test_DecreaseBalance_RevertsWhen_CallerIsStranger() public {
        _credit(BALANCE);

        vm.prank(stranger);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.decreaseBalance(1);
    }

    function testFuzz_DecreaseBalance_RevertsWhen_CallerIsNotWarehouse(address caller) public {
        vm.assume(caller != warehouse);
        _credit(BALANCE);

        vm.prank(caller);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        ledger.decreaseBalance(1);
    }

    function testFuzz_DecreaseBalance_SubtractsExactAmount(uint128 balance, uint128 amount) public {
        amount = uint128(bound(amount, 0, balance));
        _credit(balance);

        vm.prank(warehouse);
        ledger.decreaseBalance(amount);

        assertEq(ledger.coffeeBalance(), uint256(balance) - uint256(amount));
    }

    function testFuzz_DecreaseBalance_RevertsWhen_AmountExceedsBalance(uint256 balance, uint256 amount) public {
        balance = bound(balance, 0, type(uint128).max);
        amount = bound(amount, balance + 1, uint256(type(uint128).max) + 1);
        _credit(balance);

        vm.prank(warehouse);
        vm.expectRevert(abi.encodeWithSelector(FarmerLedger.InsufficientBalance.selector, balance, amount));
        ledger.decreaseBalance(amount);
    }
}
