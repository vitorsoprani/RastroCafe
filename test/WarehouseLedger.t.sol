// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {Clones} from "@openzeppelin/contracts/proxy/Clones.sol";
import {WarehouseLedger} from "../src/WarehouseLedger.sol";
import {FarmerLedger} from "../src/FarmerLedger.sol";

contract WarehouseLedgerTest is Test {
    WarehouseLedger internal warehouse;

    address internal manager = makeAddr("manager");
    address internal farmerA = makeAddr("farmerA");
    address internal farmerB = makeAddr("farmerB");
    address internal candidate = makeAddr("candidate"); // ainda não cadastrado
    address internal stranger = makeAddr("stranger");

    uint256 internal constant START_TIME = 1_700_000_000;
    uint256 internal constant INITIAL_PRICE = 1_000;
    uint256 internal constant NEW_PRICE = 1_250;
    uint256 internal constant DEPOSIT = 100;
    uint256 internal constant AMOUNT = 40;

    function setUp() public {
        vm.warp(START_TIME);

        vm.prank(manager);
        warehouse = new WarehouseLedger(INITIAL_PRICE);

        vm.startPrank(manager);
        warehouse.registerFarmer(farmerA);
        warehouse.registerFarmer(farmerB);
        vm.stopPrank();
    }

    // ───────────────────────────── Helpers ─────────────────────────────

    function _proposal(uint256 id) internal view returns (WarehouseLedger.Proposal memory p) {
        (p.id, p.proposalType, p.status, p.farmer, p.amount, p.priceAtRequest, p.createdAt, p.resolvedAt) =
            warehouse.proposals(id);
    }

    function _proposeDeposit(address farmer, uint256 amount) internal returns (uint256 id) {
        vm.prank(manager);
        id = warehouse.proposeDeposit(farmer, amount);
    }

    /// Depósito completo (proposta + confirmação).
    function _deposit(address farmer, uint256 amount) internal returns (uint256 id) {
        id = _proposeDeposit(farmer, amount);
        vm.prank(farmer);
        warehouse.confirmDeposit(id);
    }

    function _requestWithdraw(address farmer, uint256 amount) internal returns (uint256 id) {
        vm.prank(farmer);
        id = warehouse.requestWithdraw(amount);
    }

    function _requestSale(address farmer, uint256 amount) internal returns (uint256 id) {
        vm.prank(farmer);
        id = warehouse.requestSale(amount);
    }

    /// Deixa `amount` sacas como propriedade do armazém (depósito + venda aceita).
    function _giveWarehouseCoffee(address farmer, uint256 amount) internal {
        _deposit(farmer, amount);
        uint256 id = _requestSale(farmer, amount);
        vm.prank(manager);
        warehouse.confirmSale(id);
    }

    function _balanceOf(address farmer) internal view returns (uint256) {
        return warehouse.farmerBalance(farmer);
    }

    function _assumeNotManager(address caller) internal view {
        vm.assume(caller != manager);
    }

    function _assumeNotFarmer(address caller) internal view {
        vm.assume(caller != farmerA && caller != farmerB);
    }

    // ───────────────────────────── constructor ─────────────────────────────

    function test_Constructor_SetsDeployerAsManager() public view {
        assertEq(warehouse.warehouseManager(), manager);
    }

    function test_Constructor_SetsInitialPrice() public view {
        assertEq(warehouse.currentPrice(), INITIAL_PRICE);
    }

    function test_Constructor_StartsWithZeroedAccounting() public view {
        assertEq(warehouse.totalStoredCoffee(), 0);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
        assertEq(warehouse.proposalCount(), 0);
    }

    function test_Constructor_DeploysLockedFarmerLedgerTemplate() public {
        address template = warehouse.farmerLedgerImplementation();
        assertGt(template.code.length, 0);

        vm.expectRevert(FarmerLedger.AlreadyInitialized.selector);
        FarmerLedger(template).initialize(address(warehouse), farmerA);
    }

    function test_Constructor_EmitsPriceUpdated() public {
        address predicted = vm.computeCreateAddress(manager, vm.getNonce(manager));

        vm.expectEmit(predicted);
        emit WarehouseLedger.PriceUpdated(0, INITIAL_PRICE);
        vm.prank(manager);
        new WarehouseLedger(INITIAL_PRICE);
    }

    function test_Constructor_RevertsWhen_InitialPriceIsZero() public {
        vm.expectRevert(WarehouseLedger.InvalidPrice.selector);
        new WarehouseLedger(0);
    }

    // ───────────────────────────── registerFarmer (RF01) ─────────────────────────────

    function test_RegisterFarmer_StoresLedgerForFarmer() public {
        vm.prank(manager);
        address ledger = warehouse.registerFarmer(candidate);

        assertEq(warehouse.farmerLedgers(candidate), ledger);
        assertTrue(ledger != address(0));
    }

    function test_RegisterFarmer_InitializesLedgerWithWarehouseAndFarmer() public {
        vm.prank(manager);
        address ledger = warehouse.registerFarmer(candidate);

        assertEq(FarmerLedger(ledger).warehouseLedger(), address(warehouse));
        assertEq(FarmerLedger(ledger).farmer(), candidate);
    }

    function test_RegisterFarmer_StartsLedgerWithZeroBalance() public {
        vm.prank(manager);
        warehouse.registerFarmer(candidate);

        assertEq(_balanceOf(candidate), 0);
    }

    function test_RegisterFarmer_DeploysMinimalProxyOfTemplate() public {
        vm.prank(manager);
        address ledger = warehouse.registerFarmer(candidate);

        bytes memory expected = abi.encodePacked(
            hex"363d3d373d3d3d363d73", warehouse.farmerLedgerImplementation(), hex"5af43d82803e903d91602b57fd5bf3"
        );
        assertEq(ledger.code, expected);
    }

    function test_RegisterFarmer_DeploysAtPredictedDeterministicAddress() public {
        bytes32 salt = bytes32(uint256(uint160(candidate)));
        address predicted =
            Clones.predictDeterministicAddress(warehouse.farmerLedgerImplementation(), salt, address(warehouse));

        vm.prank(manager);
        address ledger = warehouse.registerFarmer(candidate);

        assertEq(ledger, predicted);
    }

    function test_RegisterFarmer_CreatesDistinctLedgerPerFarmer() public view {
        assertTrue(warehouse.farmerLedgers(farmerA) != warehouse.farmerLedgers(farmerB));
    }

    function test_RegisterFarmer_AppendsFarmerToList() public {
        vm.prank(manager);
        warehouse.registerFarmer(candidate);

        address[] memory farmers = warehouse.getFarmers();
        assertEq(farmers.length, 3);
        assertEq(farmers[2], candidate);
    }

    function test_RegisterFarmer_IncrementsFarmerCount() public {
        assertEq(warehouse.farmerCount(), 2);

        vm.prank(manager);
        warehouse.registerFarmer(candidate);

        assertEq(warehouse.farmerCount(), 3);
    }

    function test_RegisterFarmer_EmitsFarmerRegistered() public {
        bytes32 salt = bytes32(uint256(uint160(candidate)));
        address predicted =
            Clones.predictDeterministicAddress(warehouse.farmerLedgerImplementation(), salt, address(warehouse));

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.FarmerRegistered(candidate, predicted);
        vm.prank(manager);
        warehouse.registerFarmer(candidate);
    }

    function test_RegisterFarmer_LedgerCannotBeReinitialized() public {
        vm.prank(manager);
        address ledger = warehouse.registerFarmer(candidate);

        vm.expectRevert(FarmerLedger.AlreadyInitialized.selector);
        FarmerLedger(ledger).initialize(stranger, stranger);
    }

    function test_RegisterFarmer_LedgerRejectsDirectBalanceChangeByFarmer() public {
        address ledger = warehouse.farmerLedgers(farmerA);

        vm.prank(farmerA);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        FarmerLedger(ledger).increaseBalance(DEPOSIT);
    }

    function test_RegisterFarmer_LedgerRejectsDirectBalanceChangeByManager() public {
        address ledger = warehouse.farmerLedgers(farmerA);

        vm.prank(manager);
        vm.expectRevert(FarmerLedger.NotWarehouseLedger.selector);
        FarmerLedger(ledger).increaseBalance(DEPOSIT);
    }

    function test_RegisterFarmer_RevertsWhen_CallerIsFarmer() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.registerFarmer(candidate);
    }

    function testFuzz_RegisterFarmer_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.registerFarmer(candidate);
    }

    function test_RegisterFarmer_RevertsWhen_FarmerIsZeroAddress() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidAddress.selector);
        warehouse.registerFarmer(address(0));
    }

    function test_RegisterFarmer_RevertsWhen_AlreadyRegistered() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.AlreadyRegistered.selector);
        warehouse.registerFarmer(farmerA);
    }

    function test_RegisterFarmer_RevertsWhen_ManagerRegistersSameFarmerTwice() public {
        vm.startPrank(manager);
        warehouse.registerFarmer(candidate);

        vm.expectRevert(WarehouseLedger.AlreadyRegistered.selector);
        warehouse.registerFarmer(candidate);
        vm.stopPrank();
    }

    // ───────────────────────────── updatePrice (RF02) ─────────────────────────────

    function test_UpdatePrice_UpdatesCurrentPrice() public {
        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);

        assertEq(warehouse.currentPrice(), NEW_PRICE);
    }

    function test_UpdatePrice_EmitsPriceUpdatedWithOldAndNew() public {
        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.PriceUpdated(INITIAL_PRICE, NEW_PRICE);
        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);
    }

    function test_UpdatePrice_RevertsWhen_PriceIsZero() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidPrice.selector);
        warehouse.updatePrice(0);
    }

    function test_UpdatePrice_KeepsPriceWhen_Reverted() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidPrice.selector);
        warehouse.updatePrice(0);

        assertEq(warehouse.currentPrice(), INITIAL_PRICE);
    }

    function test_UpdatePrice_RevertsWhen_CallerIsFarmer() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.updatePrice(NEW_PRICE);
    }

    function testFuzz_UpdatePrice_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.updatePrice(NEW_PRICE);
    }

    // ───────────────────────────── transferManager ─────────────────────────────

    function test_TransferManager_SetsNewManager() public {
        vm.prank(manager);
        warehouse.transferManager(stranger);

        assertEq(warehouse.warehouseManager(), stranger);
    }

    function test_TransferManager_EmitsManagerTransferred() public {
        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ManagerTransferred(manager, stranger);
        vm.prank(manager);
        warehouse.transferManager(stranger);
    }

    function test_TransferManager_RevokesPreviousManagerPermissions() public {
        vm.prank(manager);
        warehouse.transferManager(stranger);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.updatePrice(NEW_PRICE);
    }

    function test_TransferManager_GrantsNewManagerPermissions() public {
        vm.prank(manager);
        warehouse.transferManager(stranger);

        vm.prank(stranger);
        warehouse.updatePrice(NEW_PRICE);

        assertEq(warehouse.currentPrice(), NEW_PRICE);
    }

    function test_TransferManager_RevertsWhen_NewManagerIsZeroAddress() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidAddress.selector);
        warehouse.transferManager(address(0));
    }

    function test_TransferManager_RevertsWhen_CallerIsFarmer() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.transferManager(farmerA);
    }

    function testFuzz_TransferManager_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.transferManager(caller);
    }

    // ───────────────────────────── proposeDeposit (RF03 · etapa 1) ─────────────────────────────

    function test_ProposeDeposit_ReturnsSequentialIdsStartingAtOne() public {
        assertEq(_proposeDeposit(farmerA, DEPOSIT), 1);
        assertEq(_proposeDeposit(farmerB, DEPOSIT), 2);
    }

    function test_ProposeDeposit_IncrementsProposalCount() public {
        _proposeDeposit(farmerA, DEPOSIT);
        assertEq(warehouse.proposalCount(), 1);
    }

    function test_ProposeDeposit_StoresPendingDepositProposal() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(p.id, id);
        assertEq(uint256(p.proposalType), uint256(WarehouseLedger.ProposalType.Deposit));
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Pending));
        assertEq(p.farmer, farmerA);
        assertEq(p.amount, DEPOSIT);
    }

    function test_ProposeDeposit_DoesNotFreezePrice() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);
        assertEq(_proposal(id).priceAtRequest, 0);
    }

    function test_ProposeDeposit_RecordsCreationTimestamp() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        assertEq(_proposal(id).createdAt, START_TIME);
        assertEq(_proposal(id).resolvedAt, 0);
    }

    function test_ProposeDeposit_EmitsProposalCreated() public {
        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ProposalCreated(1, farmerA, WarehouseLedger.ProposalType.Deposit, DEPOSIT, 0);
        _proposeDeposit(farmerA, DEPOSIT);
    }

    function test_ProposeDeposit_DoesNotCreditFarmerBeforeConfirmation() public {
        _proposeDeposit(farmerA, DEPOSIT);
        assertEq(_balanceOf(farmerA), 0);
    }

    function test_ProposeDeposit_DoesNotChangeStoredCoffeeBeforeConfirmation() public {
        _proposeDeposit(farmerA, DEPOSIT);

        assertEq(warehouse.totalStoredCoffee(), 0);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_ProposeDeposit_RevertsWhen_CallerIsFarmer() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.proposeDeposit(farmerA, DEPOSIT);
    }

    function testFuzz_ProposeDeposit_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.proposeDeposit(farmerA, DEPOSIT);
    }

    function test_ProposeDeposit_RevertsWhen_FarmerIsNotRegistered() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.proposeDeposit(candidate, DEPOSIT);
    }

    function test_ProposeDeposit_RevertsWhen_AmountIsZero() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidAmount.selector);
        warehouse.proposeDeposit(farmerA, 0);
    }

    // ───────────────────────────── confirmDeposit (RF03 · etapa 2) ─────────────────────────────

    function test_ConfirmDeposit_CreditsFarmerBalance() public {
        _deposit(farmerA, DEPOSIT);
        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_ConfirmDeposit_IncreasesTotalStoredCoffee() public {
        _deposit(farmerA, DEPOSIT);
        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
    }

    function test_ConfirmDeposit_DoesNotChangeWarehouseOwnedCoffee() public {
        _deposit(farmerA, DEPOSIT);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_ConfirmDeposit_MarksProposalApproved() public {
        uint256 id = _deposit(farmerA, DEPOSIT);
        assertEq(uint256(_proposal(id).status), uint256(WarehouseLedger.ProposalStatus.Approved));
    }

    function test_ConfirmDeposit_RecordsResolutionTimestamp() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);
        vm.warp(START_TIME + 1 days);

        vm.prank(farmerA);
        warehouse.confirmDeposit(id);

        assertEq(_proposal(id).createdAt, START_TIME);
        assertEq(_proposal(id).resolvedAt, START_TIME + 1 days);
    }

    function test_ConfirmDeposit_EmitsDepositConfirmed() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.DepositConfirmed(id, farmerA, DEPOSIT);
        vm.prank(farmerA);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_AccumulatesAcrossDeposits() public {
        _deposit(farmerA, 30);
        _deposit(farmerA, 70);

        assertEq(_balanceOf(farmerA), 100);
        assertEq(warehouse.totalStoredCoffee(), 100);
    }

    function test_ConfirmDeposit_KeepsFarmerBalancesIsolated() public {
        _deposit(farmerA, DEPOSIT);
        _deposit(farmerB, AMOUNT);

        assertEq(_balanceOf(farmerA), DEPOSIT);
        assertEq(_balanceOf(farmerB), AMOUNT);
        assertEq(warehouse.totalStoredCoffee(), DEPOSIT + AMOUNT);
    }

    function test_ConfirmDeposit_RevertsWhen_CallerIsManager() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.confirmDeposit(id);
    }

    function testFuzz_ConfirmDeposit_RevertsWhen_CallerIsNotRegisteredFarmer(address caller) public {
        _assumeNotFarmer(caller);
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_RevertsWhen_CallerIsAnotherFarmer() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(farmerB);
        vm.expectRevert(WarehouseLedger.NotProposalFarmer.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalIdIsZero() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmDeposit(0);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalDoesNotExist() public {
        _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmDeposit(2);
    }

    function test_ConfirmDeposit_RevertsWhen_AlreadyConfirmed() public {
        uint256 id = _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_DoesNotDoubleCreditWhen_ConfirmedTwice() public {
        uint256 id = _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmDeposit(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalWasRejected() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalWasCanceled() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalIsWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmDeposit(id);
    }

    function test_ConfirmDeposit_RevertsWhen_ProposalIsSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmDeposit(id);
    }

    // ───────────────────────────── requestWithdraw (RF04 · etapa 1) ─────────────────────────────

    function test_RequestWithdraw_StoresPendingWithdrawProposal() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.proposalType), uint256(WarehouseLedger.ProposalType.Withdraw));
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Pending));
        assertEq(p.farmer, farmerA);
        assertEq(p.amount, AMOUNT);
        assertEq(p.priceAtRequest, 0);
        assertEq(p.createdAt, START_TIME);
    }

    function test_RequestWithdraw_LocksAmountByDebitingFarmerBalance() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, AMOUNT);

        assertEq(_balanceOf(farmerA), DEPOSIT - AMOUNT);
    }

    function test_RequestWithdraw_AllowsWithdrawingEntireBalance() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, DEPOSIT);

        assertEq(_balanceOf(farmerA), 0);
    }

    function test_RequestWithdraw_DoesNotChangeStoredCoffee() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, AMOUNT);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_RequestWithdraw_EmitsProposalCreated() public {
        _deposit(farmerA, DEPOSIT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ProposalCreated(2, farmerA, WarehouseLedger.ProposalType.Withdraw, AMOUNT, 0);
        _requestWithdraw(farmerA, AMOUNT);
    }

    function test_RequestWithdraw_RevertsWhen_AmountIsZero() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.InvalidAmount.selector);
        warehouse.requestWithdraw(0);
    }

    function test_RequestWithdraw_RevertsWhen_AmountExceedsBalance() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(
            abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, DEPOSIT, DEPOSIT + 1)
        );
        warehouse.requestWithdraw(DEPOSIT + 1);
    }

    function test_RequestWithdraw_RevertsWhen_FarmerHasNoBalance() public {
        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestWithdraw(1);
    }

    function test_RequestWithdraw_RevertsWhen_DepositIsStillPending() public {
        _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestWithdraw(1);
    }

    function test_RequestWithdraw_RevertsWhen_AmountIsAlreadyLockedByAnotherProposal() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, 70);

        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 30, 31));
        warehouse.requestWithdraw(31);
    }

    function test_RequestWithdraw_RevertsWhen_CoffeeIsLockedBySalePendingProposal() public {
        _deposit(farmerA, DEPOSIT);
        _requestSale(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestWithdraw(1);
    }

    function test_RequestWithdraw_CreatesNoProposalWhen_Reverted() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert();
        warehouse.requestWithdraw(DEPOSIT + 1);

        assertEq(warehouse.proposalCount(), 1); // apenas o depósito
    }

    function test_RequestWithdraw_CannotUseAnotherFarmersBalance() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerB);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestWithdraw(1);
    }

    function test_RequestWithdraw_RevertsWhen_CallerIsManager() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.requestWithdraw(AMOUNT);
    }

    function testFuzz_RequestWithdraw_RevertsWhen_CallerIsNotRegisteredFarmer(address caller) public {
        _assumeNotFarmer(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.requestWithdraw(AMOUNT);
    }

    function testFuzz_RequestWithdraw_RevertsWhen_AmountExceedsBalance(uint128 balance, uint128 extra) public {
        balance = uint128(bound(balance, 1, type(uint64).max));
        extra = uint128(bound(extra, 1, type(uint64).max));
        _deposit(farmerA, balance);

        uint256 requested = uint256(balance) + extra;
        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, balance, requested));
        warehouse.requestWithdraw(requested);
    }

    // ───────────────────────────── confirmWithdraw (RF04 · etapa 2) ─────────────────────────────

    function test_ConfirmWithdraw_DecreasesTotalStoredCoffee() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT - AMOUNT);
    }

    function test_ConfirmWithdraw_DoesNotChangeWarehouseOwnedCoffee() public {
        _giveWarehouseCoffee(farmerB, 10);
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        assertEq(warehouse.warehouseOwnedCoffee(), 10);
    }

    function test_ConfirmWithdraw_KeepsFarmerBalanceDebited() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        assertEq(_balanceOf(farmerA), DEPOSIT - AMOUNT);
    }

    function test_ConfirmWithdraw_MarksProposalApprovedWithTimestamp() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.warp(START_TIME + 2 days);

        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Approved));
        assertEq(p.resolvedAt, START_TIME + 2 days);
    }

    function test_ConfirmWithdraw_EmitsWithdrawConfirmed() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.WithdrawConfirmed(id, farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_CallerIsRequestingFarmer() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.confirmWithdraw(id);
    }

    function testFuzz_ConfirmWithdraw_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalIdIsZero() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmWithdraw(0);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalDoesNotExist() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmWithdraw(1);
    }

    function test_ConfirmWithdraw_RevertsWhen_AlreadyConfirmed() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalWasRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalWasCanceled() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalIsDeposit() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmWithdraw(id);
    }

    function test_ConfirmWithdraw_RevertsWhen_ProposalIsSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmWithdraw(id);
    }

    // ───────────────────────────── requestSale (RF05 · etapa 1) ─────────────────────────────

    function test_RequestSale_StoresPendingSaleProposal() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.proposalType), uint256(WarehouseLedger.ProposalType.Sale));
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Pending));
        assertEq(p.farmer, farmerA);
        assertEq(p.amount, AMOUNT);
        assertEq(p.createdAt, START_TIME);
    }

    function test_RequestSale_FreezesCurrentPrice() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        assertEq(_proposal(id).priceAtRequest, INITIAL_PRICE);
    }

    function test_RequestSale_KeepsFrozenPriceAfterPriceUpdate() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);

        assertEq(_proposal(id).priceAtRequest, INITIAL_PRICE);
    }

    function test_RequestSale_UsesUpdatedPriceForNewRequests() public {
        _deposit(farmerA, DEPOSIT);
        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);

        uint256 id = _requestSale(farmerA, AMOUNT);

        assertEq(_proposal(id).priceAtRequest, NEW_PRICE);
    }

    function test_RequestSale_LocksAmountByDebitingFarmerBalance() public {
        _deposit(farmerA, DEPOSIT);
        _requestSale(farmerA, AMOUNT);

        assertEq(_balanceOf(farmerA), DEPOSIT - AMOUNT);
    }

    function test_RequestSale_DoesNotChangeStoredCoffee() public {
        _deposit(farmerA, DEPOSIT);
        _requestSale(farmerA, AMOUNT);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_RequestSale_EmitsProposalCreatedWithFrozenPrice() public {
        _deposit(farmerA, DEPOSIT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ProposalCreated(2, farmerA, WarehouseLedger.ProposalType.Sale, AMOUNT, INITIAL_PRICE);
        _requestSale(farmerA, AMOUNT);
    }

    function test_RequestSale_RevertsWhen_AmountIsZero() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.InvalidAmount.selector);
        warehouse.requestSale(0);
    }

    function test_RequestSale_RevertsWhen_AmountExceedsBalance() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(
            abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, DEPOSIT, DEPOSIT + 1)
        );
        warehouse.requestSale(DEPOSIT + 1);
    }

    function test_RequestSale_RevertsWhen_CoffeeIsLockedByWithdrawPendingProposal() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestSale(1);
    }

    function test_RequestSale_RevertsWhen_AmountIsAlreadyLockedByAnotherSale() public {
        _deposit(farmerA, DEPOSIT);
        _requestSale(farmerA, 70);

        vm.prank(farmerA);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 30, 31));
        warehouse.requestSale(31);
    }

    function test_RequestSale_CannotUseAnotherFarmersBalance() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(farmerB);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientFarmerBalance.selector, 0, 1));
        warehouse.requestSale(1);
    }

    function test_RequestSale_RevertsWhen_CallerIsManager() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.requestSale(AMOUNT);
    }

    function testFuzz_RequestSale_RevertsWhen_CallerIsNotRegisteredFarmer(address caller) public {
        _assumeNotFarmer(caller);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.requestSale(AMOUNT);
    }

    function testFuzz_RequestSale_FreezesWhicheverPriceWasCurrent(uint256 price) public {
        price = bound(price, 1, type(uint128).max);
        _deposit(farmerA, DEPOSIT);
        vm.prank(manager);
        warehouse.updatePrice(price);

        uint256 id = _requestSale(farmerA, AMOUNT);

        assertEq(_proposal(id).priceAtRequest, price);
    }

    // ───────────────────────────── confirmSale (RF05 · etapa 2) ─────────────────────────────

    function test_ConfirmSale_IncreasesWarehouseOwnedCoffee() public {
        _giveWarehouseCoffee(farmerA, AMOUNT);
        assertEq(warehouse.warehouseOwnedCoffee(), AMOUNT);
    }

    function test_ConfirmSale_DoesNotChangeTotalStoredCoffee() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.confirmSale(id);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
    }

    function test_ConfirmSale_KeepsFarmerBalanceDebited() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.confirmSale(id);

        assertEq(_balanceOf(farmerA), DEPOSIT - AMOUNT);
    }

    function test_ConfirmSale_ReducesCustomerCoffeeByAmountSold() public {
        _deposit(farmerA, DEPOSIT);
        assertEq(warehouse.customerCoffee(), DEPOSIT);

        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmSale(id);

        assertEq(warehouse.customerCoffee(), DEPOSIT - AMOUNT);
    }

    function test_ConfirmSale_MarksProposalApprovedWithTimestamp() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.warp(START_TIME + 3 days);

        vm.prank(manager);
        warehouse.confirmSale(id);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Approved));
        assertEq(p.resolvedAt, START_TIME + 3 days);
    }

    function test_ConfirmSale_KeepsFrozenPriceInProposal() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);

        vm.prank(manager);
        warehouse.confirmSale(id);

        assertEq(_proposal(id).priceAtRequest, INITIAL_PRICE);
    }

    function test_ConfirmSale_EmitsSaleConfirmedWithFrozenPrice() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.updatePrice(NEW_PRICE);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.SaleConfirmed(id, farmerA, AMOUNT, INITIAL_PRICE);
        vm.prank(manager);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_AccumulatesSalesFromDifferentFarmers() public {
        _giveWarehouseCoffee(farmerA, 30);
        _giveWarehouseCoffee(farmerB, 50);

        assertEq(warehouse.warehouseOwnedCoffee(), 80);
        assertEq(warehouse.totalStoredCoffee(), 80);
    }

    function test_ConfirmSale_RevertsWhen_CallerIsSellingFarmer() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.confirmSale(id);
    }

    function testFuzz_ConfirmSale_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_RevertsWhen_ProposalIdIsZero() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmSale(0);
    }

    function test_ConfirmSale_RevertsWhen_ProposalDoesNotExist() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.confirmSale(1);
    }

    function test_ConfirmSale_RevertsWhen_AlreadyConfirmed() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmSale(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_DoesNotDoubleCountWhen_ConfirmedTwice() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmSale(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmSale(id);

        assertEq(warehouse.warehouseOwnedCoffee(), AMOUNT);
    }

    function test_ConfirmSale_RevertsWhen_ProposalWasRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_RevertsWhen_ProposalWasCanceled() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_RevertsWhen_ProposalIsDeposit() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmSale(id);
    }

    function test_ConfirmSale_RevertsWhen_ProposalIsWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.WrongProposalType.selector);
        warehouse.confirmSale(id);
    }

    // ───────────────────────────── rejectProposal (RF06) ─────────────────────────────

    function test_RejectProposal_RefundsLockedBalanceOnWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_RejectProposal_RefundsLockedBalanceOnSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_RejectProposal_DoesNotCreditFarmerOnDeposit() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(_balanceOf(farmerA), 0);
    }

    function test_RejectProposal_DoesNotChangeStoredCoffeeOnDeposit() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(warehouse.totalStoredCoffee(), 0);
    }

    function test_RejectProposal_DoesNotChangeStoredCoffeeOnWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_RejectProposal_DoesNotChangeWarehouseOwnedCoffeeOnSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        assertEq(warehouse.warehouseOwnedCoffee(), 0);
        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
    }

    function test_RejectProposal_MarksProposalRejectedWithTimestamp() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.warp(START_TIME + 4 days);

        vm.prank(manager);
        warehouse.rejectProposal(id);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Rejected));
        assertEq(p.resolvedAt, START_TIME + 4 days);
    }

    function test_RejectProposal_EmitsProposalRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ProposalRejected(id, farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);
    }

    function test_RejectProposal_AllowsFarmerToReuseRefundedBalance() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, DEPOSIT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        _requestSale(farmerA, DEPOSIT);

        assertEq(_balanceOf(farmerA), 0);
    }

    function test_RejectProposal_RevertsWhen_CallerIsFarmer() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.rejectProposal(id);
    }

    function testFuzz_RejectProposal_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.rejectProposal(id);
    }

    function test_RejectProposal_RevertsWhen_ProposalIdIsZero() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.rejectProposal(0);
    }

    function test_RejectProposal_RevertsWhen_ProposalDoesNotExist() public {
        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.rejectProposal(1);
    }

    function test_RejectProposal_RevertsWhen_AlreadyRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.rejectProposal(id);
    }

    function test_RejectProposal_DoesNotRefundTwiceWhen_RejectedTwice() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.rejectProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_RejectProposal_RevertsWhen_AlreadyApproved() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.rejectProposal(id);
    }

    function test_RejectProposal_RevertsWhen_AlreadyCanceled() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.rejectProposal(id);
    }

    // ───────────────────────────── cancelProposal (RF06) ─────────────────────────────

    function test_CancelProposal_RefundsLockedBalanceOnWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_CancelProposal_RefundsLockedBalanceOnSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_CancelProposal_DoesNotCreditFarmerOnDeposit() public {
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        assertEq(_balanceOf(farmerA), 0);
        assertEq(warehouse.totalStoredCoffee(), 0);
    }

    function test_CancelProposal_DoesNotChangeStoredCoffeeOnWithdraw() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_CancelProposal_DoesNotChangeWarehouseOwnedCoffeeOnSale() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function test_CancelProposal_MarksProposalCanceledWithTimestamp() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.warp(START_TIME + 5 days);

        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        WarehouseLedger.Proposal memory p = _proposal(id);
        assertEq(uint256(p.status), uint256(WarehouseLedger.ProposalStatus.Canceled));
        assertEq(p.resolvedAt, START_TIME + 5 days);
    }

    function test_CancelProposal_EmitsProposalCanceled() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.ProposalCanceled(id, farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_RevertsWhen_CallerIsAnotherFarmer() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(farmerB);
        vm.expectRevert(WarehouseLedger.NotProposalFarmer.selector);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_RevertsWhen_CallerIsManager() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.cancelProposal(id);
    }

    function testFuzz_CancelProposal_RevertsWhen_CallerIsNotRegisteredFarmer(address caller) public {
        _assumeNotFarmer(caller);
        uint256 id = _proposeDeposit(farmerA, DEPOSIT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_RevertsWhen_ProposalIdIsZero() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.cancelProposal(0);
    }

    function test_CancelProposal_RevertsWhen_ProposalDoesNotExist() public {
        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotFound.selector);
        warehouse.cancelProposal(1);
    }

    function test_CancelProposal_RevertsWhen_AlreadyCanceled() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_DoesNotRefundTwiceWhen_CanceledTwice() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(farmerA);
        warehouse.cancelProposal(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.cancelProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT);
    }

    function test_CancelProposal_RevertsWhen_AlreadyApproved() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmSale(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_RevertsWhen_AlreadyRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.cancelProposal(id);
    }

    function test_CancelProposal_CannotRefundAfterWithdrawWasConfirmed() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestWithdraw(farmerA, AMOUNT);
        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.ProposalNotPending.selector);
        warehouse.cancelProposal(id);

        assertEq(_balanceOf(farmerA), DEPOSIT - AMOUNT);
    }

    // ───────────────────────────── exportCoffee (RF07 / RNF01) ─────────────────────────────

    function test_ExportCoffee_DecreasesWarehouseOwnedCoffee() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        warehouse.exportCoffee(AMOUNT);

        assertEq(warehouse.warehouseOwnedCoffee(), DEPOSIT - AMOUNT);
    }

    function test_ExportCoffee_DecreasesTotalStoredCoffee() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        warehouse.exportCoffee(AMOUNT);

        assertEq(warehouse.totalStoredCoffee(), DEPOSIT - AMOUNT);
    }

    function test_ExportCoffee_AllowsExportingEntireOwnedBalance() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        warehouse.exportCoffee(DEPOSIT);

        assertEq(warehouse.warehouseOwnedCoffee(), 0);
        assertEq(warehouse.totalStoredCoffee(), 0);
    }

    function test_ExportCoffee_DoesNotTouchCustomerCoffee() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);
        _deposit(farmerB, 60);

        vm.prank(manager);
        warehouse.exportCoffee(DEPOSIT);

        assertEq(warehouse.customerCoffee(), 60);
        assertEq(_balanceOf(farmerB), 60);
    }

    function test_ExportCoffee_EmitsCoffeeExportedWithRemainingBalances() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.expectEmit(address(warehouse));
        emit WarehouseLedger.CoffeeExported(manager, AMOUNT, DEPOSIT - AMOUNT, DEPOSIT - AMOUNT);
        vm.prank(manager);
        warehouse.exportCoffee(AMOUNT);
    }

    function test_ExportCoffee_RevertsWhen_AmountIsZero() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(WarehouseLedger.InvalidAmount.selector);
        warehouse.exportCoffee(0);
    }

    function test_ExportCoffee_RevertsWhen_AmountExceedsOwnedCoffee() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(
            abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, DEPOSIT, DEPOSIT + 1)
        );
        warehouse.exportCoffee(DEPOSIT + 1);
    }

    function test_ExportCoffee_RevertsWhen_OnlyCustomerCoffeeIsStored() public {
        _deposit(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, 0, 1));
        warehouse.exportCoffee(1);
    }

    function test_ExportCoffee_RevertsWhen_AmountWouldConsumeCustomerCoffee() public {
        _giveWarehouseCoffee(farmerA, 10);
        _deposit(farmerB, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, 10, 11));
        warehouse.exportCoffee(11);
    }

    function test_ExportCoffee_RevertsWhen_SaleIsStillPending() public {
        _deposit(farmerA, DEPOSIT);
        _requestSale(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, 0, 1));
        warehouse.exportCoffee(1);
    }

    function test_ExportCoffee_RevertsWhen_SaleWasRejected() public {
        _deposit(farmerA, DEPOSIT);
        uint256 id = _requestSale(farmerA, DEPOSIT);
        vm.prank(manager);
        warehouse.rejectProposal(id);

        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, 0, 1));
        warehouse.exportCoffee(1);
    }

    function test_ExportCoffee_RevertsWhen_NothingIsStored() public {
        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, 0, 1));
        warehouse.exportCoffee(1);
    }

    function test_ExportCoffee_KeepsBalancesWhen_Reverted() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(manager);
        vm.expectRevert();
        warehouse.exportCoffee(DEPOSIT + 1);

        assertEq(warehouse.warehouseOwnedCoffee(), DEPOSIT);
        assertEq(warehouse.totalStoredCoffee(), DEPOSIT);
    }

    function test_ExportCoffee_RevertsWhen_CallerIsFarmer() public {
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(farmerA);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.exportCoffee(AMOUNT);
    }

    function testFuzz_ExportCoffee_RevertsWhen_CallerIsNotManager(address caller) public {
        _assumeNotManager(caller);
        _giveWarehouseCoffee(farmerA, DEPOSIT);

        vm.prank(caller);
        vm.expectRevert(WarehouseLedger.NotManager.selector);
        warehouse.exportCoffee(AMOUNT);
    }

    function testFuzz_ExportCoffee_RevertsWhen_AmountExceedsOwnedCoffee(uint64 owned, uint64 extra) public {
        owned = uint64(bound(owned, 1, type(uint32).max));
        extra = uint64(bound(extra, 1, type(uint32).max));
        _giveWarehouseCoffee(farmerA, owned);
        _deposit(farmerB, type(uint32).max); // café de cliente nunca pode ser exportado

        uint256 requested = uint256(owned) + extra;
        vm.prank(manager);
        vm.expectRevert(abi.encodeWithSelector(WarehouseLedger.InsufficientWarehouseCoffee.selector, owned, requested));
        warehouse.exportCoffee(requested);
    }

    function testFuzz_ExportCoffee_SubtractsExactAmountFromBothBalances(uint64 owned, uint64 amount) public {
        owned = uint64(bound(owned, 1, type(uint32).max));
        amount = uint64(bound(amount, 1, owned));
        _giveWarehouseCoffee(farmerA, owned);

        vm.prank(manager);
        warehouse.exportCoffee(amount);

        assertEq(warehouse.warehouseOwnedCoffee(), uint256(owned) - amount);
        assertEq(warehouse.totalStoredCoffee(), uint256(owned) - amount);
    }

    // ───────────────────────────── Views ─────────────────────────────

    function test_GetFarmers_ReturnsRegisteredFarmersInOrder() public view {
        address[] memory farmers = warehouse.getFarmers();

        assertEq(farmers.length, 2);
        assertEq(farmers[0], farmerA);
        assertEq(farmers[1], farmerB);
    }

    function test_FarmerBalance_ReturnsLedgerBalance() public {
        _deposit(farmerA, DEPOSIT);
        assertEq(warehouse.farmerBalance(farmerA), FarmerLedger(warehouse.farmerLedgers(farmerA)).coffeeBalance());
    }

    function test_FarmerBalance_ExcludesAmountsLockedInPendingProposals() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, AMOUNT);

        assertEq(warehouse.farmerBalance(farmerA), DEPOSIT - AMOUNT);
    }

    function test_FarmerBalance_RevertsWhen_FarmerIsNotRegistered() public {
        vm.expectRevert(WarehouseLedger.NotRegisteredFarmer.selector);
        warehouse.farmerBalance(candidate);
    }

    function test_CustomerCoffee_EqualsTotalMinusWarehouseOwned() public {
        _giveWarehouseCoffee(farmerA, 30);
        _deposit(farmerB, 70);

        assertEq(warehouse.customerCoffee(), warehouse.totalStoredCoffee() - warehouse.warehouseOwnedCoffee());
        assertEq(warehouse.customerCoffee(), 70);
    }

    function test_CustomerCoffee_IncludesAmountsLockedInPendingProposals() public {
        _deposit(farmerA, DEPOSIT);
        _requestWithdraw(farmerA, AMOUNT);

        assertEq(warehouse.customerCoffee(), DEPOSIT);
    }

    // ───────────────────────────── Fluxos e invariantes ─────────────────────────────

    function test_Flow_FullCycleDepositSaleExportLeavesWarehouseEmpty() public {
        _deposit(farmerA, DEPOSIT);
        uint256 saleId = _requestSale(farmerA, DEPOSIT);
        vm.startPrank(manager);
        warehouse.confirmSale(saleId);
        warehouse.exportCoffee(DEPOSIT);
        vm.stopPrank();

        assertEq(warehouse.totalStoredCoffee(), 0);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
        assertEq(_balanceOf(farmerA), 0);
    }

    function test_Flow_ProposalIdsAreSharedAcrossProposalTypes() public {
        uint256 d = _proposeDeposit(farmerA, DEPOSIT);
        vm.prank(farmerA);
        warehouse.confirmDeposit(d);
        uint256 w = _requestWithdraw(farmerA, 10);
        uint256 s = _requestSale(farmerA, 10);

        assertEq(d, 1);
        assertEq(w, 2);
        assertEq(s, 3);
        assertEq(warehouse.proposalCount(), 3);
    }

    function testFuzz_Invariant_OwnedNeverExceedsTotal(uint32 deposit, uint32 sale, uint32 exported) public {
        deposit = uint32(bound(deposit, 1, type(uint32).max));
        sale = uint32(bound(sale, 1, deposit));
        exported = uint32(bound(exported, 0, sale));

        _deposit(farmerA, deposit);
        uint256 id = _requestSale(farmerA, sale);
        vm.startPrank(manager);
        warehouse.confirmSale(id);
        if (exported > 0) warehouse.exportCoffee(exported);
        vm.stopPrank();

        assertLe(warehouse.warehouseOwnedCoffee(), warehouse.totalStoredCoffee());
        assertEq(warehouse.customerCoffee(), uint256(deposit) - sale);
    }

    function testFuzz_Invariant_RefundRestoresBalanceExactly(uint32 deposit, uint32 locked, bool isSale, bool byManager)
        public
    {
        deposit = uint32(bound(deposit, 1, type(uint32).max));
        locked = uint32(bound(locked, 1, deposit));
        _deposit(farmerA, deposit);
        uint256 id = isSale ? _requestSale(farmerA, locked) : _requestWithdraw(farmerA, locked);

        if (byManager) {
            vm.prank(manager);
            warehouse.rejectProposal(id);
        } else {
            vm.prank(farmerA);
            warehouse.cancelProposal(id);
        }

        assertEq(_balanceOf(farmerA), deposit);
        assertEq(warehouse.totalStoredCoffee(), deposit);
        assertEq(warehouse.warehouseOwnedCoffee(), 0);
    }

    function testFuzz_Invariant_WithdrawAfterConfirmationConservesCoffee(uint32 deposit, uint32 withdrawn) public {
        deposit = uint32(bound(deposit, 1, type(uint32).max));
        withdrawn = uint32(bound(withdrawn, 1, deposit));
        _deposit(farmerA, deposit);
        uint256 id = _requestWithdraw(farmerA, withdrawn);

        vm.prank(manager);
        warehouse.confirmWithdraw(id);

        assertEq(warehouse.totalStoredCoffee(), uint256(deposit) - withdrawn);
        assertEq(_balanceOf(farmerA), uint256(deposit) - withdrawn);
        assertEq(warehouse.customerCoffee(), uint256(deposit) - withdrawn);
    }
}
