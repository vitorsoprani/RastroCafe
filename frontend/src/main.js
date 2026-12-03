import {
  conectarWallet,
  trocarCarteira,
  obterDadosUsuario,
  carregarResumo,
  carregarPropostas,
  carregarProdutores,
  calcularBloqueado,
  registrarProdutor,
  atualizarCotacao,
  proporDeposito,
  confirmarDeposito,
  confirmarResgate,
  confirmarVenda,
  recusarProposta,
  cancelarProposta,
  solicitarResgate,
  solicitarVenda,
  exportarCafe,
  transferirGerencia,
  escutarEventosDoContrato,
  extrairMensagemErro,
} from './blockchain.js';

import {
  mostrarAlerta,
  ocultarAlerta,
  atualizarInterfaceUsuario,
  renderizarResumo,
  renderizarPainelProdutor,
  renderizarSelectProdutores,
  renderizarProdutores,
  renderizarPropostas,
  atualizarEstimativaVenda,
  mensagemDoEvento,
} from './ui.js';

import { TIPO_PROPOSTA, STATUS_PROPOSTA } from './config.js';

let sessaoAtual = null;
let estado = null; // último retrato lido da blockchain
let operacaoEmAndamento = false;
let timerSync = null;

// ============================================================================
// SINCRONIZAÇÃO E RENDERIZAÇÃO
// ============================================================================

/**
 * Recarrega todos os dados da blockchain e atualiza a tela.
 */
async function sincronizarTela() {
  if (!sessaoAtual) return;

  const propostas = await carregarPropostas();
  const [dados, resumo, produtoresBrutos] = await Promise.all([
    obterDadosUsuario(sessaoAtual.endereco),
    carregarResumo(),
    carregarProdutores(),
  ]);

  const produtores = produtoresBrutos.map((p) => ({
    ...p,
    bloqueado: calcularBloqueado(propostas, p.endereco),
  }));

  estado = { dados, resumo, propostas, produtores };
  renderizarTela();
}

/** Desenha a tela a partir do último estado lido (sem consultar a blockchain). */
function renderizarTela() {
  if (!estado) return;
  const { dados, resumo, propostas, produtores } = estado;

  atualizarInterfaceUsuario(dados, sessaoAtual);
  renderizarResumo(resumo);
  renderizarProdutores(produtores, dados.endereco);
  renderizarPropostas(propostas, dados, lerFiltros());

  if (dados.isManager) renderizarSelectProdutores(produtores);

  if (dados.isFarmer) {
    const aConfirmar = propostas.filter(
      (p) =>
        p.status === STATUS_PROPOSTA.PENDENTE &&
        p.tipo === TIPO_PROPOSTA.DEPOSITO &&
        p.produtor.toLowerCase() === dados.endereco.toLowerCase()
    ).length;
    renderizarPainelProdutor(dados, calcularBloqueado(propostas, dados.endereco), aConfirmar);
    atualizarEstimativaVenda(resumo.cotacao);
  }
}

function lerFiltros() {
  return {
    status: document.getElementById('filtro-status').value,
    somenteMinhas: document.getElementById('filtro-minhas').checked,
  };
}

/** Agrupa vários eventos seguidos em uma única releitura. */
function agendarSincronizacao() {
  clearTimeout(timerSync);
  timerSync = setTimeout(() => sincronizarTela().catch((e) => mostrarAlerta(extrairMensagemErro(e), 'erro')), 600);
}

// ============================================================================
// CONEXÃO
// ============================================================================

async function iniciarConexao(forcarTroca = false) {
  try {
    ocultarAlerta();
    sessaoAtual = forcarTroca ? await trocarCarteira() : await conectarWallet();
    await sincronizarTela();

    escutarEventosDoContrato((nome, args) => {
      // Durante uma operação própria, a mensagem de sucesso já é exibida
      if (!operacaoEmAndamento) mostrarAlerta(mensagemDoEvento(nome, args), 'info');
      agendarSincronizacao();
    });

    if (!estado.dados.isManager && !estado.dados.isFarmer) {
      mostrarAlerta(
        'Esta carteira não está cadastrada. Você pode consultar os números, mas não movimentar café. ' +
          'Peça ao gerente do armazém para cadastrá-la.',
        'info'
      );
    }
  } catch (erro) {
    mostrarAlerta(extrairMensagemErro(erro), 'erro');
  }
}

// ============================================================================
// EXECUÇÃO DE TRANSAÇÕES
// ============================================================================

function travarBotoes(travar) {
  document.querySelectorAll('button').forEach((b) => (b.disabled = travar));
}

/**
 * Executa uma operação na blockchain com feedback ao usuário.
 * Retorna true em caso de sucesso.
 */
async function executar(acao, mensagemSucesso) {
  if (operacaoEmAndamento) return false;
  operacaoEmAndamento = true;
  travarBotoes(true);

  try {
    mostrarAlerta('Confirme a operação na MetaMask e aguarde a confirmação na rede...', 'info');
    const hash = await acao();
    mostrarAlerta(`${mensagemSucesso} (código: ${hash.slice(0, 12)}...)`, 'sucesso');
    await sincronizarTela();
    return true;
  } catch (erro) {
    mostrarAlerta(extrairMensagemErro(erro), 'erro');
    return false;
  } finally {
    operacaoEmAndamento = false;
    travarBotoes(false);
  }
}

function lerQuantidade(idInput) {
  const valor = Number(document.getElementById(idInput).value);
  if (!Number.isInteger(valor) || valor <= 0) {
    throw new Error('Informe uma quantidade inteira maior que zero.');
  }
  return valor;
}

/** Liga um <form> a uma ação; limpa o formulário se der certo. */
function registrarFormulario(idForm, criarAcao, mensagemSucesso) {
  const form = document.getElementById(idForm);
  form.addEventListener('submit', async (evento) => {
    evento.preventDefault();
    const ok = await executar(() => criarAcao(), mensagemSucesso);
    if (ok) form.reset();
  });
}

// ============================================================================
// EVENTOS DA INTERFACE
// ============================================================================

// Um único listener: passa 'true' (troca de carteira) se já existir sessão
document.getElementById('btn-conectar').addEventListener('click', () => {
  iniciarConexao(Boolean(sessaoAtual));
});

document.getElementById('btn-atualizar').addEventListener('click', async () => {
  try {
    await sincronizarTela();
    mostrarAlerta('Dados atualizados.', 'sucesso');
  } catch (erro) {
    mostrarAlerta(extrairMensagemErro(erro), 'erro');
  }
});

// Filtros apenas redesenham a tabela
document.getElementById('filtro-status').addEventListener('change', renderizarTela);
document.getElementById('filtro-minhas').addEventListener('change', renderizarTela);

// Estimativa de valor ao digitar a quantidade de venda
document.getElementById('input-venda-qtd').addEventListener('input', () => {
  if (estado) atualizarEstimativaVenda(estado.resumo.cotacao);
});

// --- Produtor ---
registrarFormulario(
  'form-resgate',
  () => solicitarResgate(lerQuantidade('input-resgate-qtd')),
  'Retirada solicitada! Aguarde o armazém confirmar a entrega'
);

registrarFormulario(
  'form-venda',
  () => solicitarVenda(lerQuantidade('input-venda-qtd')),
  'Proposta de venda enviada! Aguarde a resposta do armazém'
);

// --- Gerente ---
registrarFormulario(
  'form-deposito',
  () => {
    const produtor = document.getElementById('select-deposito-produtor').value;
    if (!produtor) throw new Error('Selecione um produtor.');
    return proporDeposito(produtor, lerQuantidade('input-deposito-qtd'));
  },
  'Depósito registrado! O produtor precisa confirmar o recebimento'
);

registrarFormulario(
  'form-produtor',
  () => registrarProdutor(document.getElementById('input-novo-produtor').value.trim()),
  'Produtor cadastrado com sucesso'
);

registrarFormulario(
  'form-preco',
  () => atualizarCotacao(document.getElementById('input-novo-preco').value),
  'Cotação atualizada'
);

registrarFormulario(
  'form-exportar',
  () => exportarCafe(lerQuantidade('input-exportar-qtd')),
  'Saída de café registrada'
);

document.getElementById('form-gerente').addEventListener('submit', async (evento) => {
  evento.preventDefault();
  const novo = document.getElementById('input-novo-gerente').value.trim();
  if (!window.confirm(`Transferir a função de gerente para ${novo}? Você perderá o acesso ao painel.`)) return;
  const ok = await executar(() => transferirGerencia(novo), 'Função de gerente transferida');
  if (ok) evento.target.reset();
});

// --- Botões dentro da tabela de solicitações (delegação de eventos) ---
const ACOES_TABELA = {
  'confirmar-deposito': { fn: confirmarDeposito, ok: 'Depósito confirmado! O café foi creditado no seu saldo' },
  'confirmar-resgate': { fn: confirmarResgate, ok: 'Entrega confirmada' },
  'confirmar-venda': { fn: confirmarVenda, ok: 'Venda aceita; o café agora pertence ao armazém' },
  recusar: { fn: recusarProposta, ok: 'Solicitação recusada' },
  cancelar: { fn: cancelarProposta, ok: 'Solicitação cancelada' },
};

document.getElementById('tabela-propostas').addEventListener('click', (evento) => {
  const botao = evento.target.closest('button[data-acao]');
  if (!botao) return;
  const { fn, ok } = ACOES_TABELA[botao.dataset.acao];
  const id = Number(botao.dataset.id);
  executar(() => fn(id), `${ok} (solicitação #${id})`);
});

// --- Mudanças feitas diretamente na extensão MetaMask ---
if (window.ethereum) {
  window.ethereum.on('accountsChanged', (contas) => {
    if (contas.length === 0) {
      window.location.reload();
    } else {
      iniciarConexao(false);
    }
  });

  window.ethereum.on('chainChanged', () => {
    window.location.reload();
  });
}
