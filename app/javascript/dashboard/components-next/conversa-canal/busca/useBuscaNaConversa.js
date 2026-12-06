// #3408 — a lupa da conversa: o painel "Buscar mensagens" e o que ele mostra. Uma conversa aberta por vez na tela, então
// o estado é um só (como o destaque da citada). Fechar o painel guarda o texto, os resultados, o resultado tocado e a
// rolagem: no celular, quem toca num resultado volta à conversa e, reabrindo, acha a lista onde deixou. Trocar de
// conversa começa do zero.
import { computed, ref } from 'vue';
import BuscaNaConversaAPI from 'dashboard/api/buscaNaConversa';
import { MINIMO_DE_LETRAS_NA_MENSAGEM } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/buscaDaLista';

export const ESTADOS = {
  INICIAL: 'inicial',
  POUCAS: 'poucas',
  BUSCANDO: 'buscando',
  ACHOU: 'achou',
  NADA: 'nada',
  SEM_CONEXAO: 'semConexao',
  ERRO: 'erro',
};
export const NOVA_TENTATIVA_EM_MS = 4000;
// Servidor que respondeu com erro (5xx): uma tentativa a mais, sem alarde; depois, o botão "Tentar de novo".
export const TENTATIVAS_NO_ERRO = 2;
export const MAXIMO_DE_CARACTERES = 100;

// O servidor só procura palavras de 3 letras ou mais (como a busca da lista): menos que isso ainda não busca.
const tamanhos = texto =>
  (texto || '')
    .trim()
    .split(' ')
    .map(palavra => [...palavra].length);

export const prontaParaBuscar = texto =>
  tamanhos(texto).some(tamanho => tamanho >= MINIMO_DE_LETRAS_NA_MENSAGEM);

export const letrasQueFaltam = texto =>
  Math.max(0, MINIMO_DE_LETRAS_NA_MENSAGEM - Math.max(0, ...tamanhos(texto)));

// Sem resposta nenhuma: a internet caiu. Com resposta: o servidor recusou ou quebrou.
const semResposta = erro => !erro?.response;
const recusado = erro => erro?.response?.status < 500;

const aberta = ref(false);
const conversaId = ref(null);
const texto = ref('');
const textoDosResultados = ref('');
const resultados = ref([]);
const estado = ref(ESTADOS.INICIAL);
const temMais = ref(false);
const carregandoMais = ref(false);
const maisFalhou = ref(false);
const atual = ref(null);
const rolagem = ref(0);
// Cada busca nova vence a anterior e as páginas a mais que estavam a caminho; cada página a mais, a anterior.
let numeroDaBusca = 0;
let numeroDoMais = 0;
let novaTentativa = null;
let tentativas = 0;

const pararTentativas = () => {
  clearTimeout(novaTentativa);
  novaTentativa = null;
};

const esquecer = () => {
  numeroDaBusca += 1;
  numeroDoMais += 1;
  pararTentativas();
  tentativas = 0;
  resultados.value = [];
  textoDosResultados.value = '';
  temMais.value = false;
  carregandoMais.value = false;
  maisFalhou.value = false;
  atual.value = null;
  rolagem.value = 0;
};

const pedir = async ({ q, antesDe }) => {
  const conversa = conversaId.value;
  const { data } = await BuscaNaConversaAPI.buscar(conversa, { q, antesDe });
  return conversa === conversaId.value ? data : null;
};

const tentarDaquiAPouco = repetir => {
  pararTentativas();
  novaTentativa = setTimeout(() => {
    if (aberta.value) repetir();
  }, NOVA_TENTATIVA_EM_MS);
};

// O que já veio só fica se for da mesma palavra: com outra, mostraria o destaque errado.
const deixarSoODaMesmaPalavra = () => {
  if (textoDosResultados.value === texto.value.trim()) return;
  resultados.value = [];
  temMais.value = false;
};

const aoFalhar = (erro, repetir) => {
  deixarSoODaMesmaPalavra();
  if (semResposta(erro)) {
    estado.value = ESTADOS.SEM_CONEXAO;
    tentarDaquiAPouco(repetir);
    return;
  }
  tentativas += 1;
  if (recusado(erro) || tentativas >= TENTATIVAS_NO_ERRO) {
    pararTentativas();
    estado.value = ESTADOS.ERRO;
    return;
  }
  tentarDaquiAPouco(repetir);
};

const buscar = async () => {
  pararTentativas();
  if (!prontaParaBuscar(texto.value)) {
    esquecer();
    estado.value = texto.value.trim() ? ESTADOS.POUCAS : ESTADOS.INICIAL;
    return;
  }
  if (estado.value !== ESTADOS.SEM_CONEXAO) estado.value = ESTADOS.BUSCANDO;
  numeroDaBusca += 1;
  numeroDoMais += 1;
  carregandoMais.value = false;
  const numero = numeroDaBusca;
  try {
    const data = await pedir({ q: texto.value.trim() });
    if (!data || numero !== numeroDaBusca) return;
    tentativas = 0;
    resultados.value = data.payload;
    textoDosResultados.value = texto.value.trim();
    temMais.value = Boolean(data.tem_mais);
    carregandoMais.value = false;
    maisFalhou.value = false;
    atual.value = null;
    rolagem.value = 0;
    estado.value = data.payload.length ? ESTADOS.ACHOU : ESTADOS.NADA;
  } catch (erro) {
    if (numero === numeroDaBusca) aoFalhar(erro, buscar);
  }
};

// Novo pedido por quem tocou em "Tentar de novo": começa a contar do zero.
const tentarDeNovo = () => {
  tentativas = 0;
  estado.value = ESTADOS.BUSCANDO;
  buscar();
};

// As mais antigas da mesma palavra da lista na tela, não do que está no campo (pode já ter mudado).
const carregarMais = async () => {
  if (!temMais.value || carregandoMais.value) return;
  if (estado.value !== ESTADOS.ACHOU) return;
  const ultima = resultados.value[resultados.value.length - 1];
  numeroDoMais += 1;
  const numero = numeroDoMais;
  carregandoMais.value = true;
  maisFalhou.value = false;
  try {
    const data = await pedir({
      q: textoDosResultados.value,
      antesDe: ultima?.id,
    });
    if (!data || numero !== numeroDoMais) return;
    resultados.value = [...resultados.value, ...data.payload];
    temMais.value = Boolean(data.tem_mais);
  } catch (erro) {
    if (numero === numeroDoMais) maisFalhou.value = true;
  } finally {
    if (numero === numeroDoMais) carregandoMais.value = false;
  }
};

// A internet voltou com a busca esperando: segue sozinha, sem esperar o relógio.
if (typeof window !== 'undefined') {
  window.addEventListener('online', () => {
    if (aberta.value && estado.value === ESTADOS.SEM_CONEXAO) buscar();
  });
}

const abrir = id => {
  if (conversaId.value !== id) {
    esquecer();
    texto.value = '';
    estado.value = ESTADOS.INICIAL;
  }
  conversaId.value = id;
  aberta.value = true;
  if (estado.value === ESTADOS.SEM_CONEXAO) buscar();
};

const fechar = () => {
  aberta.value = false;
  pararTentativas();
};

// A tela trocou de conversa: a busca era da outra.
const trocouDeConversa = id => {
  if (conversaId.value === id) return;
  fechar();
  esquecer();
  conversaId.value = null;
  texto.value = '';
  estado.value = ESTADOS.INICIAL;
};

const marcarAtual = id => {
  atual.value = id;
};

const guardarRolagem = valor => {
  rolagem.value = valor;
};

export const useBuscaNaConversa = () => ({
  aberta: computed(() => aberta.value),
  conversaId: computed(() => conversaId.value),
  texto,
  textoDosResultados: computed(() => textoDosResultados.value),
  resultados: computed(() => resultados.value),
  estado: computed(() => estado.value),
  temMais: computed(() => temMais.value),
  carregandoMais: computed(() => carregandoMais.value),
  maisFalhou: computed(() => maisFalhou.value),
  atual: computed(() => atual.value),
  rolagem: computed(() => rolagem.value),
  abrir,
  fechar,
  buscar,
  tentarDeNovo,
  carregarMais,
  trocouDeConversa,
  marcarAtual,
  guardarRolagem,
});
