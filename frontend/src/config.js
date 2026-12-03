// Importa o JSON gerado automaticamente pelo comando "forge build"
import WarehouseArtifact from '../../out/WarehouseLedger.sol/WarehouseLedger.json';

// ----------------------------------------------------------------------------
// Tudo abaixo vem do arquivo frontend/.env ou da ABI gerada pelo Foundry.
// ----------------------------------------------------------------------------
export const CONTRACT_ADDRESS = import.meta.env.VITE_CONTRACT_ADDRESS;
export const CONTRACT_ABI = WarehouseArtifact.abi;

// Opcional: se definido, o app exige essa rede (Chain ID).
export const EXPECTED_CHAIN_ID = import.meta.env.VITE_CHAIN_ID || null;

// Formatação da cotação (o contrato guarda o preço como inteiro, ex.: centavos)
export const PRICE_DECIMALS = Number(import.meta.env.VITE_PRICE_DECIMALS);
export const CURRENCY = import.meta.env.VITE_CURRENCY;
export const LOCALE = import.meta.env.VITE_LOCALE;

// Validação preventiva: avisa no console qual variável do .env está faltando
const obrigatorias = {
  VITE_CONTRACT_ADDRESS: CONTRACT_ADDRESS,
  VITE_PRICE_DECIMALS: import.meta.env.VITE_PRICE_DECIMALS,
  VITE_CURRENCY: CURRENCY,
  VITE_LOCALE: LOCALE,
};
Object.entries(obrigatorias).forEach(([nome, valor]) => {
  if (!valor) console.error(`ERRO: ${nome} não definido no arquivo frontend/.env`);
});

// ----------------------------------------------------------------------------
// Espelho dos enums do Solidity (a ordem DEVE ser a mesma do contrato).
// A ABI só informa "uint8", por isso os nomes ficam aqui, num único lugar.
// ----------------------------------------------------------------------------
export const TIPO_PROPOSTA = { DEPOSITO: 0, RESGATE: 1, VENDA: 2 };
export const STATUS_PROPOSTA = { PENDENTE: 0, APROVADA: 1, RECUSADA: 2, CANCELADA: 3 };

// Rótulos amigáveis exibidos na tela (índice = valor do enum)
export const ROTULO_TIPO = ['Depósito', 'Resgate físico', 'Venda ao armazém'];
export const ROTULO_STATUS = ['Pendente', 'Concluída', 'Recusada', 'Cancelada'];

// ----------------------------------------------------------------------------
// Tradução dos erros customizados do contrato (chave = nome do "error" em Solidity)
// ----------------------------------------------------------------------------
export const ERROS_AMIGAVEIS = {
  NotManager: () => 'Apenas o gerente do armazém pode fazer esta operação.',
  NotRegisteredFarmer: () => 'Esta carteira não está cadastrada como produtor.',
  InvalidAddress: () => 'Endereço de carteira inválido.',
  AlreadyRegistered: () => 'Este produtor já está cadastrado.',
  InvalidAmount: () => 'A quantidade deve ser maior que zero.',
  InvalidPrice: () => 'A cotação deve ser maior que zero.',
  ProposalNotFound: () => 'Solicitação não encontrada.',
  ProposalNotPending: () => 'Esta solicitação já foi concluída, recusada ou cancelada.',
  WrongProposalType: () => 'Esta ação não se aplica a este tipo de solicitação.',
  NotProposalFarmer: () => 'Esta solicitação pertence a outro produtor.',
  InsufficientFarmerBalance: ([disponivel, pedido]) =>
    `Saldo livre insuficiente: disponível ${disponivel} saca(s), solicitado ${pedido}.`,
  InsufficientWarehouseCoffee: ([disponivel, pedido]) =>
    `Café próprio do armazém insuficiente: disponível ${disponivel} saca(s), solicitado ${pedido}.`,
};
