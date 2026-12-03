import { ethers } from 'ethers';
import {
  CONTRACT_ADDRESS,
  CONTRACT_ABI,
  EXPECTED_CHAIN_ID,
  PRICE_DECIMALS,
  ERROS_AMIGAVEIS,
  TIPO_PROPOSTA,
  STATUS_PROPOSTA,
} from './config.js';

let provider = null;
let signer = null;
let contrato = null;

// Usado para decodificar erros customizados quando a MetaMask não os traduz sozinha
const interfaceContrato = new ethers.Interface(CONTRACT_ABI);

// ============================================================================
// CONEXÃO
// ============================================================================

/**
 * Conecta à extensão MetaMask do navegador e instancia o contrato.
 * Retorna os dados da sessão conectada.
 */
export async function conectarWallet() {
  if (!window.ethereum) {
    throw new Error('MetaMask não encontrada. Instale a extensão no navegador.');
  }

  provider = new ethers.BrowserProvider(window.ethereum);

  // Se a rede esperada foi configurada no .env, pede para a MetaMask trocar
  let rede = await provider.getNetwork();
  if (EXPECTED_CHAIN_ID && rede.chainId.toString() !== EXPECTED_CHAIN_ID) {
    try {
      await window.ethereum.request({
        method: 'wallet_switchEthereumChain',
        params: [{ chainId: ethers.toBeHex(BigInt(EXPECTED_CHAIN_ID)) }],
      });
    } catch {
      throw new Error(
        `Rede incorreta. Troque para a rede de Chain ID ${EXPECTED_CHAIN_ID} na MetaMask.`
      );
    }
    // A troca dispara o evento "chainChanged", que recarrega a página (ver main.js)
    provider = new ethers.BrowserProvider(window.ethereum);
    rede = await provider.getNetwork();
  }

  // Confirma que existe um contrato nesse endereço, nesta rede
  const codigo = await provider.getCode(CONTRACT_ADDRESS);
  if (codigo === '0x') {
    throw new Error('Contrato não encontrado neste endereço/rede. Confira o arquivo .env e a rede da MetaMask.');
  }

  signer = await provider.getSigner();
  const endereco = await signer.getAddress();
  contrato = new ethers.Contract(CONTRACT_ADDRESS, CONTRACT_ABI, signer);

  return {
    endereco,
    chainId: rede.chainId.toString(),
    nomeRede: rede.name,
  };
}

/**
 * Força a MetaMask a reabrir a janela de seleção de contas (EIP-2255).
 */
export async function trocarCarteira() {
  if (!window.ethereum) {
    throw new Error('MetaMask não encontrada. Instale a extensão no navegador.');
  }
  await window.ethereum.request({
    method: 'wallet_requestPermissions',
    params: [{ eth_accounts: {} }],
  });
  return await conectarWallet();
}

// ============================================================================
// LEITURAS (gratuitas, não abrem a MetaMask)
// ============================================================================

/**
 * Descobre o perfil da carteira conectada: gerente, produtor cadastrado ou visitante.
 */
export async function obterDadosUsuario(endereco) {
  const [gerente, ledger] = await Promise.all([
    contrato.warehouseManager(),
    contrato.farmerLedgers(endereco),
  ]);

  const isManager = endereco.toLowerCase() === gerente.toLowerCase();
  const isFarmer = ledger !== ethers.ZeroAddress;

  // farmerBalance() reverte para quem não é produtor, então só consultamos se for
  const saldoLivre = isFarmer ? Number(await contrato.farmerBalance(endereco)) : 0;

  return { endereco, gerente, isManager, isFarmer, ledger, saldoLivre };
}

/**
 * Números gerais do armazém (lastro e cotação).
 */
export async function carregarResumo() {
  const [total, proprio, clientes, preco] = await Promise.all([
    contrato.totalStoredCoffee(),
    contrato.warehouseOwnedCoffee(),
    contrato.customerCoffee(),
    contrato.currentPrice(),
  ]);
  return {
    totalNoGalpao: Number(total),
    doArmazem: Number(proprio),
    dosClientes: Number(clientes),
    cotacao: preco, // BigInt: formatado na ui.js
  };
}

/**
 * Busca todas as propostas (ids de 1 até proposalCount), da mais recente para a mais antiga.
 */
export async function carregarPropostas() {
  const total = Number(await contrato.proposalCount());
  const ids = Array.from({ length: total }, (_, i) => i + 1);
  const lista = await Promise.all(ids.map((id) => contrato.proposals(id)));

  return lista
    .map((p) => ({
      id: Number(p.id),
      tipo: Number(p.proposalType),
      status: Number(p.status),
      produtor: p.farmer,
      quantidade: Number(p.amount),
      precoCongelado: p.priceAtRequest, // BigInt
      criadaEm: Number(p.createdAt),
      resolvidaEm: Number(p.resolvedAt),
    }))
    .reverse();
}

/**
 * Lista todos os produtores cadastrados com o saldo livre de cada um.
 */
export async function carregarProdutores() {
  const enderecos = await contrato.getFarmers();
  return Promise.all(
    enderecos.map(async (endereco) => ({
      endereco,
      saldoLivre: Number(await contrato.farmerBalance(endereco)),
    }))
  );
}

/**
 * Soma as sacas bloqueadas em propostas pendentes (resgates e vendas) de um produtor.
 * O contrato já debitou esse volume do saldo livre; aqui só o exibimos como "em análise".
 */
export function calcularBloqueado(propostas, enderecoProdutor) {
  return propostas
    .filter(
      (p) =>
        p.status === STATUS_PROPOSTA.PENDENTE &&
        p.tipo !== TIPO_PROPOSTA.DEPOSITO &&
        p.produtor.toLowerCase() === enderecoProdutor.toLowerCase()
    )
    .reduce((soma, p) => soma + p.quantidade, 0);
}

// ============================================================================
// ESCRITAS (abrem a MetaMask para assinar)
// ============================================================================

async function enviar(promessaTx) {
  const tx = await promessaTx;
  await tx.wait(); // aguarda ser incluída em um bloco
  return tx.hash;
}

// --- Gerente ---
export function registrarProdutor(endereco) {
  if (!ethers.isAddress(endereco)) throw new Error('Endereço de carteira inválido.');
  return enviar(contrato.registerFarmer(endereco));
}

/** Recebe o preço como texto digitado (ex.: "1250,50") e converte para o inteiro do contrato. */
export function atualizarCotacao(textoPreco) {
  let valor;
  try {
    valor = ethers.parseUnits(textoPreco.trim().replace(',', '.'), PRICE_DECIMALS);
  } catch {
    throw new Error('Valor de cotação inválido.');
  }
  return enviar(contrato.updatePrice(valor));
}

export function proporDeposito(produtor, quantidade) {
  return enviar(contrato.proposeDeposit(produtor, quantidade));
}

export function confirmarResgate(id) {
  return enviar(contrato.confirmWithdraw(id));
}

export function confirmarVenda(id) {
  return enviar(contrato.confirmSale(id));
}

export function recusarProposta(id) {
  return enviar(contrato.rejectProposal(id));
}

export function exportarCafe(quantidade) {
  return enviar(contrato.exportCoffee(quantidade));
}

export function transferirGerencia(novoGerente) {
  if (!ethers.isAddress(novoGerente)) throw new Error('Endereço de carteira inválido.');
  return enviar(contrato.transferManager(novoGerente));
}

// --- Produtor ---
export function confirmarDeposito(id) {
  return enviar(contrato.confirmDeposit(id));
}

export function solicitarResgate(quantidade) {
  return enviar(contrato.requestWithdraw(quantidade));
}

export function solicitarVenda(quantidade) {
  return enviar(contrato.requestSale(quantidade));
}

export function cancelarProposta(id) {
  return enviar(contrato.cancelProposal(id));
}

// ============================================================================
// EVENTOS
// ============================================================================

/**
 * Escuta TODOS os eventos do contrato (a lista vem da própria ABI).
 * O callback recebe o nome do evento e seus argumentos.
 */
export function escutarEventosDoContrato(onEvento) {
  if (!contrato) return;

  // Remove ouvintes anteriores para não duplicar caso o usuário troque de conta
  contrato.removeAllListeners();

  contrato.on('*', (payload) => {
    onEvento(payload.eventName, payload.args);
  });
}

// ============================================================================
// ERROS
// ============================================================================

/**
 * Traduz erros técnicos (Ethers/MetaMask/Solidity) em mensagens compreensíveis.
 */
export function extrairMensagemErro(erro) {
  if (erro?.code === 'ACTION_REJECTED' || erro?.info?.error?.code === 4001) {
    return 'Você cancelou a operação na carteira.';
  }

  // Anvil/rede local reiniciada: a MetaMask ainda guarda o número de bloco antigo
  const textoTecnico = [erro?.message, erro?.error?.message, erro?.info?.error?.message]
    .filter(Boolean)
    .join(' ');
  if (/BlockOutOfRange|block height is/i.test(textoTecnico)) {
    return (
      'A MetaMask está com dados antigos desta rede (a rede local foi reiniciada?). ' +
      'Vá em Configurações → Avançado → "Limpar dados da aba de atividade" e recarregue a página.'
    );
  }

  // 1) Erro customizado já decodificado pelo ethers
  let revert = erro?.revert;

  // 2) Caso contrário, tenta decodificar os dados brutos do erro
  if (!revert) {
    const dados =
      erro?.data ?? erro?.error?.data ?? erro?.info?.error?.data?.data ?? erro?.info?.error?.data;
    if (typeof dados === 'string' && dados.startsWith('0x')) {
      try {
        const decodificado = interfaceContrato.parseError(dados);
        if (decodificado) revert = { name: decodificado.name, args: decodificado.args };
      } catch {
        /* dados não correspondem a nenhum erro do contrato */
      }
    }
  }

  if (revert?.name) {
    const traduzir = ERROS_AMIGAVEIS[revert.name];
    return traduzir ? traduzir(revert.args) : `Operação recusada pelo contrato (${revert.name}).`;
  }

  if (erro?.reason) return erro.reason;
  return erro?.shortMessage || erro?.message || 'Erro desconhecido na transação.';
}
