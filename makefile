-include .env

DEPLOYER_ACCOUNT ?= deployer
SCRIPT = script/WarehouseLedger.s.sol:WarehouseLedgerScript

export INITIAL_PRICE
export SEPOLIA_RPC_URL
export ETHERSCAN_API_KEY

deploy-anvil:
	@test -n "$(INITIAL_PRICE)" || { echo "ERRO: INITIAL_PRICE não definida no .env"; exit 1; }
	forge script $(SCRIPT) --rpc-url anvil --account $(DEPLOYER_ACCOUNT) --broadcast

deploy-sepolia:
	@test -n "$(INITIAL_PRICE)" || { echo "ERRO: INITIAL_PRICE não definida no .env"; exit 1; }
	@test -n "$(SEPOLIA_RPC_URL)" || { echo "ERRO: SEPOLIA_RPC_URL não definida no .env"; exit 1; }
	forge script $(SCRIPT) --rpc-url sepolia --account $(DEPLOYER_ACCOUNT) --broadcast --verify
