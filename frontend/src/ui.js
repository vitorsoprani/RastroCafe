import { ethers } from 'ethers';
import {
  PRICE_DECIMALS,
  CURRENCY,
  LOCALE,
  TIPO_PROPOSTA,
  STATUS_PROPOSTA,
  ROTULO_TIPO,
  ROTULO_STATUS,
} from './config.js';

const $ = (id) => document.getElementById(id);

// ============================================================================
// FORMATAÇÃO
// ============================================================================

/** Converte o preço inteiro do contrato (ex.: centavos) em moeda legível. */
export function formatarPreco(valor) {
  const numero = Number(ethers.formatUnits(valor, PRICE_DECIMALS));
  return new Intl.NumberFormat(LOCALE, { style: 'currency', currency: CURRENCY }).format(numero);
}

function formatarSacas(qtd) {
  return `${qtd.toLocaleString(LOCALE)} ${qtd === 1 ? 'saca' : 'sacas'}`;
}

function formatarData(segundos) {
  return segundos ? new Date(segundos * 1000).toLocaleString(LOCALE) : '-';
}

function encurtarEndereco(addr) {
  return `${addr.slice(0, 6)}...${addr.slice(-4)}`;
}

function mesmoEndereco(a, b) {
  return a.toLowerCase() === b.toLowerCase();
}

// ============================================================================
// ALERTAS
// ============================================================================

/** Exibe uma mensagem colorida ('info', 'sucesso' ou 'erro'). */
export function mostrarAlerta(mensagem, tipo = 'info') {
  const el = $('alerta-feedback');
  el.textContent = mensagem;
  el.className = `alerta ${tipo}`;
}

export function ocultarAlerta() {
  $('alerta-feedback').className = 'alerta hidden';
}

// ============================================================================
// CABEÇALHO E PERFIL
// ============================================================================

/**
 * Atualiza o cabeçalho e exibe/oculta os painéis conforme o perfil da carteira.
 */
export function atualizarInterfaceUsuario(dados, infoRede) {
  $('status-rede').textContent = `Conectado na rede ${infoRede.nomeRede} (Chain ID: ${infoRede.chainId})`;

  const btnConectar = $('btn-conectar');
  btnConectar.textContent = 'Trocar Carteira';
  btnConectar.disabled = false;

  $('barra-usuario').classList.remove('hidden');
  $('user-address').textContent = encurtarEndereco(dados.endereco);
  $('user-address').title = dados.endereco;

  let perfil = 'Visitante (somente consulta)';
  if (dados.isManager && dados.isFarmer) perfil = 'Gerente do armazém + Produtor';
  else if (dados.isManager) perfil = 'Gerente do armazém';
  else if (dados.isFarmer) perfil = 'Produtor cadastrado';
  $('user-perfil').textContent = perfil;

  $('painel-resumo').classList.remove('hidden');
  $('painel-propostas').classList.remove('hidden');
  $('painel-produtores').classList.remove('hidden');
  $('painel-produtor').classList.toggle('hidden', !dados.isFarmer);
  $('painel-gerente').classList.toggle('hidden', !dados.isManager);
  $('wrap-filtro-minhas').classList.toggle('hidden', !dados.isFarmer);
}

// ============================================================================
// RESUMO
// ============================================================================

export function renderizarResumo(resumo) {
  $('res-total').textContent = formatarSacas(resumo.totalNoGalpao);
  $('res-proprio').textContent = formatarSacas(resumo.doArmazem);
  $('res-clientes').textContent = formatarSacas(resumo.dosClientes);
  $('res-preco').textContent = formatarPreco(resumo.cotacao);

  // Detalhes úteis para o gerente
  $('exportar-disponivel').textContent = formatarSacas(resumo.doArmazem);
  $('input-exportar-qtd').max = resumo.doArmazem;
  $('label-novo-preco').textContent = `Nova cotação da saca (${CURRENCY}):`;
  $('input-novo-preco').placeholder = `Atual: ${ethers.formatUnits(resumo.cotacao, PRICE_DECIMALS)}`;
}

// ============================================================================
// PAINEL DO PRODUTOR
// ============================================================================

export function renderizarPainelProdutor(dados, bloqueado, depositosAConfirmar) {
  $('prod-livre').textContent = formatarSacas(dados.saldoLivre);
  $('prod-bloqueado').textContent = formatarSacas(bloqueado);
  $('input-resgate-qtd').max = dados.saldoLivre;
  $('input-venda-qtd').max = dados.saldoLivre;

  const aviso = $('prod-aviso');
  if (depositosAConfirmar > 0) {
    aviso.textContent =
      `Você tem ${depositosAConfirmar} depósito(s) aguardando sua confirmação. ` +
      'Veja na lista de solicitações abaixo.';
    aviso.classList.remove('hidden');
  } else {
    aviso.classList.add('hidden');
  }
}

/** Mostra quanto o produtor receberia (estimativa) pela cotação atual. */
export function atualizarEstimativaVenda(cotacao) {
  const qtd = Number($('input-venda-qtd').value);
  const el = $('venda-estimativa');
  if (!Number.isInteger(qtd) || qtd <= 0) {
    el.textContent = `Cotação atual: ${formatarPreco(cotacao)} por saca.`;
    return;
  }
  el.textContent =
    `Valor estimado: ${formatarPreco(BigInt(qtd) * cotacao)} ` +
    `(${qtd} × ${formatarPreco(cotacao)}). O valor final é o da cotação no momento do pedido.`;
}

// ============================================================================
// SELECTS
// ============================================================================

export function renderizarSelectProdutores(produtores) {
  const select = $('select-deposito-produtor');
  const anterior = select.value;
  select.innerHTML = '';
  select.add(new Option('-- Selecione um produtor --', ''));
  produtores.forEach((p) => select.add(new Option(encurtarEndereco(p.endereco), p.endereco)));
  select.value = produtores.some((p) => p.endereco === anterior) ? anterior : '';
}

// ============================================================================
// TABELAS
// ============================================================================

function criarCelula(conteudo) {
  const td = document.createElement('td');
  if (conteudo instanceof Node) td.appendChild(conteudo);
  else td.textContent = conteudo;
  return td;
}

function criarBotao(texto, classe, acao, id) {
  const b = document.createElement('button');
  b.textContent = texto;
  b.className = classe;
  b.dataset.acao = acao;
  b.dataset.id = id;
  return b;
}

function criarEnderecoComRotulo(endereco, enderecoUsuario) {
  const span = document.createElement('span');
  span.textContent = encurtarEndereco(endereco) + (mesmoEndereco(endereco, enderecoUsuario) ? ' (você)' : '');
  span.title = endereco;
  return span;
}

/**
 * Tabela de produtores: cada item = { endereco, saldoLivre, bloqueado }.
 */
export function renderizarProdutores(produtores, enderecoUsuario) {
  const tbody = $('tabela-produtores');
  tbody.innerHTML = '';

  if (produtores.length === 0) {
    tbody.innerHTML = '<tr><td colspan="4" class="texto-centro">Nenhum produtor cadastrado.</td></tr>';
    return;
  }

  produtores.forEach((p) => {
    const tr = document.createElement('tr');
    tr.append(
      criarCelula(criarEnderecoComRotulo(p.endereco, enderecoUsuario)),
      criarCelula(formatarSacas(p.saldoLivre)),
      criarCelula(formatarSacas(p.bloqueado)),
      criarCelula(formatarSacas(p.saldoLivre + p.bloqueado))
    );
    tbody.appendChild(tr);
  });
}

/**
 * Tabela de solicitações com os botões de ação adequados ao perfil.
 * filtros = { status: 'pendentes' | 'todas', somenteMinhas: boolean }
 */
export function renderizarPropostas(propostas, dados, filtros) {
  const tbody = $('tabela-propostas');
  tbody.innerHTML = '';

  const visiveis = propostas.filter((p) => {
    if (filtros.status === 'pendentes' && p.status !== STATUS_PROPOSTA.PENDENTE) return false;
    if (filtros.somenteMinhas && dados.isFarmer && !mesmoEndereco(p.produtor, dados.endereco)) return false;
    return true;
  });

  if (visiveis.length === 0) {
    tbody.innerHTML = '<tr><td colspan="8" class="texto-centro">Nenhuma solicitação encontrada.</td></tr>';
    return;
  }

  visiveis.forEach((p) => {
    const pendente = p.status === STATUS_PROPOSTA.PENDENTE;
    const ehMinha = mesmoEndereco(p.produtor, dados.endereco);

    // Valor: só faz sentido em vendas (cotação congelada no pedido)
    const valor =
      p.tipo === TIPO_PROPOSTA.VENDA ? formatarPreco(BigInt(p.quantidade) * p.precoCongelado) : '-';

    // Situação + quem precisa agir
    const situacao = document.createElement('div');
    const badge = document.createElement('span');
    badge.className = `badge ${Object.keys(STATUS_PROPOSTA)[p.status].toLowerCase()}`;
    badge.textContent = ROTULO_STATUS[p.status];
    situacao.appendChild(badge);
    if (pendente) {
      const dica = document.createElement('small');
      dica.textContent =
        p.tipo === TIPO_PROPOSTA.DEPOSITO ? 'Aguardando o produtor' : 'Aguardando o armazém';
      situacao.appendChild(dica);
    }

    // Botões de ação
    const acoes = document.createElement('div');
    if (pendente) {
      if (dados.isFarmer && ehMinha) {
        if (p.tipo === TIPO_PROPOSTA.DEPOSITO) {
          acoes.appendChild(criarBotao('Confirmar recebimento', 'btn-sucesso', 'confirmar-deposito', p.id));
        }
        acoes.appendChild(criarBotao('Cancelar', 'btn-secundario', 'cancelar', p.id));
      }
      if (dados.isManager) {
        if (p.tipo === TIPO_PROPOSTA.RESGATE) {
          acoes.appendChild(criarBotao('Confirmar entrega', 'btn-sucesso', 'confirmar-resgate', p.id));
        }
        if (p.tipo === TIPO_PROPOSTA.VENDA) {
          acoes.appendChild(criarBotao('Aceitar venda', 'btn-sucesso', 'confirmar-venda', p.id));
        }
        acoes.appendChild(criarBotao('Recusar', 'btn-perigo', 'recusar', p.id));
      }
    }

    const data = document.createElement('div');
    data.textContent = formatarData(p.criadaEm);
    if (p.resolvidaEm) {
      const fim = document.createElement('small');
      fim.textContent = `Resolvida: ${formatarData(p.resolvidaEm)}`;
      data.appendChild(fim);
    }

    const tr = document.createElement('tr');
    tr.append(
      criarCelula(`#${p.id}`),
      criarCelula(ROTULO_TIPO[p.tipo]),
      criarCelula(criarEnderecoComRotulo(p.produtor, dados.endereco)),
      criarCelula(formatarSacas(p.quantidade)),
      criarCelula(valor),
      criarCelula(situacao),
      criarCelula(data),
      criarCelula(acoes)
    );
    tbody.appendChild(tr);
  });
}

// ============================================================================
// MENSAGENS DE EVENTOS (tempo real)
// ============================================================================

// Chave = nome do evento em Solidity; os argumentos usam os nomes definidos no contrato.
const TEXTOS_EVENTO = {
  FarmerRegistered: (a) => `Novo produtor cadastrado: ${encurtarEndereco(a.farmer)}.`,
  PriceUpdated: (a) => `Cotação atualizada para ${formatarPreco(a.newPrice)}.`,
  ManagerTransferred: (a) => `Novo gerente do armazém: ${encurtarEndereco(a.newManager)}.`,
  ProposalCreated: (a) =>
    `Nova solicitação #${a.id}: ${ROTULO_TIPO[Number(a.proposalType)]} de ${formatarSacas(Number(a.amount))}.`,
  DepositConfirmed: (a) => `Depósito #${a.id} confirmado: ${formatarSacas(Number(a.amount))}.`,
  WithdrawConfirmed: (a) => `Retirada #${a.id} confirmada: ${formatarSacas(Number(a.amount))}.`,
  SaleConfirmed: (a) => `Venda #${a.id} aceita: ${formatarSacas(Number(a.amount))}.`,
  ProposalRejected: (a) => `Solicitação #${a.id} recusada pelo armazém.`,
  ProposalCanceled: (a) => `Solicitação #${a.id} cancelada pelo produtor.`,
  CoffeeExported: (a) => `Saída do armazém registrada: ${formatarSacas(Number(a.amount))}.`,
};

export function mensagemDoEvento(nome, args) {
  const montar = TEXTOS_EVENTO[nome];
  return montar ? montar(args) : `Atualização registrada na blockchain (${nome}).`;
}
