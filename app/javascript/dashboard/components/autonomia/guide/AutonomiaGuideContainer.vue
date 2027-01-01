<script setup>
import {
  ref,
  shallowRef,
  computed,
  watch,
  nextTick,
  onBeforeUnmount,
  onMounted,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { useLarguraDoGuia } from './useLarguraDoGuia';
import { useReservarEspaco } from 'dashboard/composables/useEspacoDoGuia';
import { useDigitando } from 'dashboard/composables/useDigitando';
import { useJanelaAberta } from 'dashboard/composables/useJanelaAberta';
import { menuEGuia } from 'dashboard/components-next/sidebar/menuEGuia';
import { useElementSize, useEventListener, useWindowSize } from '@vueuse/core';
import { vOnClickOutside } from '@vueuse/components';
import wootConstants from 'dashboard/constants/globals';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import CentralDeAjudaAPI from 'dashboard/api/centralDeAjuda';
import {
  useAutonomiaGuideStore,
  MAX_ANEXOS_POR_CONVERSA,
} from 'dashboard/store/modules/autonomiaGuide';
import { usePedidoPendente } from 'dashboard/composables/useGuiaPedido';

import GuideHeader from './GuideHeader.vue';
import GuideComposer from './GuideComposer.vue';
import GuideEtiquetaTela from './GuideEtiquetaTela.vue';
import GuideAcaoSemCerteza from './GuideAcaoSemCerteza.vue';
import GuidePreviaAutomacao from './GuidePreviaAutomacao.vue';
import { ehAcaoDeAutomacao } from 'dashboard/helper/automacaoEmPortugues';
import { useLevarAteLa } from 'dashboard/composables/useLevarAteLa';
import GuideExecucao from './GuideExecucao.vue';
import GuideHistorico from './GuideHistorico.vue';
import GuideMemoria from './GuideMemoria.vue';
import { novaListaAnotada } from './listaAnotada';
import GuideAnotei from './GuideAnotei.vue';
import GuideTarefa from './GuideTarefa.vue';
import GuideRevisao from './GuideRevisao.vue';
import GuideUserMessage from './GuideUserMessage.vue';
import { useRespostaDoGuia } from './useRespostaDoGuia';
import { quando } from './useSubidaDeAnexos';
import { useAcaoDoGuia } from './useAcaoDoGuia';
import { useNavegacaoDoGuia } from './useNavegacaoDoGuia';
import { useAvisosNaConversa } from './useAvisosNaConversa';
import { useTelaTemGuia } from './telaComGuia';
import { telaEmUso } from './telaEmUso';
import ConversarNoPainel from './voz/ConversarNoPainel.vue';
import MicrofoneDesligado from './voz/MicrofoneDesligado.vue';
import OiDoGuia from './voz/OiDoGuia.vue';
import { usePonteDaVoz } from './voz/usePonteDaVoz';
import { useTemVoz } from './voz/useTemVoz';
import { vistaBaixa } from './voz/useVistaDoCelular';
import {
  confirmaNoPainel,
  consertoRespondido,
  fraseDeQueMudou,
  textoParaCliente,
} from './voz/mensagemDoCartao';
import { MICROFONE, SITUACOES, useVozDoGuia } from './voz/useVozDoGuia';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import GuideResposta from './GuideResposta.vue';
import GuideAoVivo from './GuideAoVivo.vue';
import { useRolagemDoGuia } from './useRolagemDoGuia';
import Button from 'dashboard/components-next/button/Button.vue';

// V1 — global "Guia da Plataforma" widget. Reuses the copilot presentational pieces but is NOT
// conversation-scoped: a single global thread that guides the user (onboarding/support) and, when
// the backend returns a `navigation` target, offers a button that takes the user to that screen
// (validated against the guide route allow-list + the router + the route guards). It ALSO executes
// the actions the backend proposes — but never on its own: só depois de a pessoa ler o que vai
// acontecer e clicar em confirmar.
//
// #859 — `embutido`: a mesma conversa (mesma store, mesmo backend) dentro de uma
// tela, como na de Automações. Sem cabeçalho e sem fechar; nessas telas o painel
// lateral e o lançador ficam escondidos (rota com `meta.guiaEmbutido`), para a
// conversa não aparecer duas vezes.
const props = defineProps({
  embutido: { type: Boolean, default: false },
  // [{ rotulo, pergunta }] — sugestões da tela, no lugar das gerais.
  sugestoes: { type: Array, default: null },
  introducao: { type: String, default: '' },
  // Pedido que a pessoa escolheu antes de chegar (um modelo pronto). Sai uma vez.
  pedidoInicial: { type: String, default: '' },
  // #982 — tela que já é o lugar da tarefa (Automações): "Ir para a tela" só
  // tiraria a pessoa de onde ela está montando.
  semTelas: { type: Boolean, default: false },
  // #982 — respostas de um toque, mostradas depois da última fala do Guia:
  // [{ chave, rotulo, pergunta? }]. Com `pergunta`, vai ao Guia; sem, a tela
  // que embute decide (evento `respostaRapida`).
  respostasRapidas: { type: Array, default: () => [] },
  // #982 — a pessoa tocou no microfone antes de chegar: a conversa abre gravando.
  comecarPorVoz: { type: Boolean, default: false },
  // #982 — arquivos (prints, PDFs) que a pessoa juntou antes de chegar: sobem e
  // vão junto com o pedido inicial.
  anexosIniciais: { type: Array, default: () => [] },
  // Tela de uma automação que já existe: a conversa em que ela foi montada ou
  // mexida por último volta, em vez de começar em branco.
  automacaoId: { type: Number, default: null },
  // #2889: a automação aberta é do motor novo (autonomia/automacoes).
  automacaoDoMotor: { type: Boolean, default: false },
  // #4212: a voz ou o microfone não abriu, e por isso a tela mostrou a conversa: ela já nasce com o recado.
  vozRecusada: { type: Boolean, default: false },
});
// O que o Guia fez no turno (#855), para a tela que o embute reagir; e o aviso de
// que o pedido inicial saiu, para a tela gastá-lo (#859). #2889: e o nome da
// ação que a pessoa confirmou no cartão, para a tela ler de novo o que mudou.
const emit = defineEmits([
  'execucao',
  'acaoConfirmada',
  'pedidoInicialEnviado',
  'respostaRapida',
]);

const { t } = useI18n();
const route = useRoute();
const { aberto: isPanelOpen, fechar: closePanel } = usePainelDoGuia();
const currentAccount = useMapGetter('accounts/getAccount');
const accountId = useMapGetter('getCurrentAccountId');

// Tela que exige feature da conta não ganha botão quando a feature está desligada:
// o Guia nunca oferece uma tela que o backend nega. A relação tela→feature é
// gerada junto com o mapa (#534) — mantê-la à mão deixava de fora toda feature
// que alguém esquecesse de listar.
const { width: windowWidth } = useWindowSize();

const store = useAutonomiaGuideStore();
const { pedido: pedidoDoCanal, consumir: consumirPedido } = usePedidoPendente();
const { messages } = store;

// #982 — o composer, para a tela de Automações abrir já gravando.
const composerRef = ref(null);
onMounted(() => {
  if (!props.comecarPorVoz) return;
  nextTick(() => composerRef.value?.gravar());
});

// #861 — o histórico (conversas anteriores e "Feito pelo Guia", #855) ocupa o
// lugar da conversa enquanto aberto.
const vendoHistorico = ref(false);
// #933 — "O que eu sei" ocupa o lugar da conversa enquanto aberto.
const vendoMemoria = ref(false);
// #3184 — por onde o histórico abriu: "Conversas anteriores" ou "Mudanças que
// o Guia fez". Decide a aba e o título.
const abaDoHistorico = ref('conversas');

const alternarHistorico = () => {
  vendoMemoria.value = false;
  abaDoHistorico.value = 'conversas';
  vendoHistorico.value = !vendoHistorico.value;
};

const abrirFeitos = () => {
  vendoMemoria.value = false;
  abaDoHistorico.value = 'feitos';
  vendoHistorico.value = true;
};

const alternarMemoria = () => {
  vendoHistorico.value = false;
  vendoMemoria.value = !vendoMemoria.value;
};

const tituloDoPainel = computed(() => {
  if (vendoMemoria.value) return t('AUTONOMIA_GUIDE.MEMORY.TITLE');
  if (vendoHistorico.value && abaDoHistorico.value === 'feitos')
    return t('AUTONOMIA_GUIDE.HEADER.CHANGES');
  if (vendoHistorico.value) return t('AUTONOMIA_GUIDE.HISTORY.TITLE');
  return t('AUTONOMIA_GUIDE.HEADER.NAME');
});
const chatContainer = ref(null);
const panelRef = ref(null);

const isSmallScreen = computed(
  () => windowWidth.value < wootConstants.SMALL_SCREEN_BREAKPOINT
);

const isEnabled = computed(
  () =>
    currentAccount.value(accountId.value)?.autonomia_guide_available === true
);

// Na tela que já traz a conversa embutida, o painel lateral não abre por cima.
const telaTemGuiaEmbutido = useTelaTemGuia();

const showPanel = computed(() => {
  if (props.embutido) return isEnabled.value;
  return isEnabled.value && isPanelOpen.value && !telaTemGuiaEmbutido.value;
});

// #3184 — abrir recolhe o menu e o Guia fica com o espaço devolvido. O Guia
// avisa o menu (menuEGuia.js); o embutido mora dentro de outra tela e não avisa.
const {
  coluna: guiaAoLado,
  largura: larguraDoPainel,
  estilo: estiloDoPainel,
} = useLarguraDoGuia({
  embutido: props.embutido,
  larguraDaTela: windowWidth,
});
if (!props.embutido) {
  useReservarEspaco(
    'aoLado',
    computed(() =>
      showPanel.value && guiaAoLado.value ? larguraDoPainel.value : 0
    )
  );
}

if (!props.embutido) {
  watch(
    showPanel,
    aberto => {
      menuEGuia.guiaAberto.value = aberto;
    },
    { immediate: true }
  );
  onBeforeUnmount(() => {
    menuEGuia.guiaAberto.value = false;
  });
}

const hasMessages = computed(() => messages.length > 0);
const ultimaDaPergunta = computed(
  () => messages.filter(item => !item.aviso && !item.naoEnviada).at(-1)?.id
);

// #4082 — a lista do que o Guia anotou, uma só de cada parte: a resposta mais nova fica com a parte que mostrou, e a
// de antes, com o que sobrou. -> { id da resposta: 'empresa', 'pessoa' ou 'tudo' }
const PARTES_DA_LISTA = {
  empresa: ['empresa'],
  pessoa: ['pessoa'],
  tudo: ['empresa', 'pessoa'],
};
const listasNasRespostas = computed(() => {
  const jaMostradas = new Set();
  const listas = {};
  [...messages].reverse().forEach(({ id, anotacoes }) => {
    const partes = (PARTES_DA_LISTA[anotacoes] || []).filter(
      parte => !jaMostradas.has(parte)
    );
    if (!partes.length) return;
    partes.forEach(parte => jaMostradas.add(parte));
    listas[id] = partes.length > 1 ? 'tudo' : partes[0];
  });
  return listas;
});
// Uma por conversa e por conta, a mesma da tela "O que o Guia anotou": o que ela começou numa continua na outra. A
// conversa apagada em outra aba ganha outro id com as mesmas mensagens, e a lista continua.
const listaDaConversa = shallowRef(novaListaAnotada());
watch(
  () => [accountId.value, store.conversaAtual(), messages[0]?.id],
  ([conta, conversa, primeira], [contaAntes, conversaAntes, primeiraAntes]) => {
    const outraConversa =
      primeira !== primeiraAntes && (!primeira || conversa !== conversaAntes);
    if (conta !== contaAntes || outraConversa)
      listaDaConversa.value = novaListaAnotada();
  }
);
// Ela pediu a mudança na conversa ("a cidade é Santos"), ou tocou em "Esquecer": a lista que está à vista acompanha.
const atualizarListas = () => {
  if (Object.keys(listasNasRespostas.value).length)
    emitter.emit(BUS_EVENTS.GUIDE_MEMORIA_UPDATED);
};
const esquecerLembranca = (respostaId, lembrancaId) => {
  store.esquecerLembranca(respostaId, lembrancaId);
  atualizarListas();
};
watch(
  () => messages.findLast(item => item.message_type === 'assistant')?.id,
  atualizarListas
);

// #697 — ao abrir, o painel sugere os artigos da Central sobre a tela aberta (a API já
// filtra pelo papel e pelos recursos da conta). Sem artigo da tela, ou sem resposta da
// Central, ficam as sugestões gerais: a lista nunca aparece vazia.
const MAX_SUGESTOES_DA_TELA = 3;
const artigosDaCentral = ref([]);
let centralPedida = false;

const carregarCentral = async () => {
  if (centralPedida) return;
  centralPedida = true;
  try {
    const { data } = await CentralDeAjudaAPI.get();
    artigosDaCentral.value = (data?.capitulos || []).flatMap(
      capitulo => capitulo.artigos || []
    );
  } catch {
    // tenta de novo na próxima abertura; até lá valem as sugestões gerais
    centralPedida = false;
  }
};

const sugestoesGerais = computed(() =>
  [
    t('AUTONOMIA_GUIDE.SUGGESTIONS.KANBAN'),
    t('AUTONOMIA_GUIDE.SUGGESTIONS.WHATSAPP'),
    t('AUTONOMIA_GUIDE.SUGGESTIONS.REPORTS'),
  ].map(texto => ({ rotulo: texto, pergunta: texto }))
);

const sugestoesDaTela = computed(() =>
  artigosDaCentral.value
    .filter(artigo => artigo.rota && artigo.rota === route.name)
    .slice(0, MAX_SUGESTOES_DA_TELA)
    .map(artigo => ({
      rotulo: artigo.titulo,
      pergunta: t('AUTONOMIA_GUIDE.SUGGESTION_ARTICLE', {
        titulo: artigo.titulo,
      }),
    }))
);

const suggestions = computed(() => {
  if (props.sugestoes?.length) return props.sugestoes;
  return sugestoesDaTela.value.length
    ? sugestoesDaTela.value
    : sugestoesGerais.value;
});

watch(
  showPanel,
  aberto => {
    if (aberto) carregarCentral();
  },
  { immediate: true }
);

const {
  aoFim,
  acompanharResposta,
  manterResposta,
  ficarAqui,
  mostrarFala,
  mostrarDoComeco,
  mostrarFalha,
  mostrarDecisao,
  pessoaRolou,
  pegouABarra,
  rolouPeloTeclado,
} = useRolagemDoGuia(chatContainer);

// A confirmação de apagar uma conversa (#861) abre fora do painel; clicar
// nela não é clicar fora do Guia.
const handleClickOutside = () => {
  if (document.querySelector('dialog[open]')) return;
  if (props.embutido) return;
  if (isSmallScreen.value && isPanelOpen.value) closePanel();
};
// #4086 — a barra da voz é do Guia: tocar nela não é tocar fora.
const foraDoPainel = [handleClickOutside, { ignore: ['[data-voz-na-tela]'] }];

// #4083 — com o painel fechado não há campo: o texto espera ele abrir.
const devolverAoCampo = async texto => {
  const conta = accountId.value;
  await quando(() => composerRef.value);
  if (accountId.value === conta) composerRef.value.devolver(texto);
};

// O envio, a busca da resposta e a conversa da tela.
const {
  isSending,
  ocupado,
  transcrevendo,
  podeEscreverNoMeio,
  pendentes,
  vagas,
  gravandoVoz,
  abrindoConversa,
  mostrarEsqueleto,
  falhouAoAbrir,
  andamento,
  telaAtual,
  semTelaNaProxima,
  abrirConversa,
  reabrirConversaAtual,
  abrirDoHistorico: abrirConversaDoHistorico,
  resetConversation,
  conversaApagada,
  recomecar,
  lugarDaPergunta,
  sendMessage,
  tentarDeNovo,
  enviarVoz,
  prenderTelaDaVoz,
  tentarVozDeNovo,
  reenviar,
  anexarArquivo,
  subirDeNovo,
  recado,
  esquecerRecado,
  avisarLimiteDeAnexos,
} = useRespostaDoGuia({
  embutido: props.embutido,
  isEnabled,
  aoPerguntar: () => {
    vendoHistorico.value = false;
    vendoMemoria.value = false;
  },
  aoContarExecucao: execucao => emit('execucao', execucao),
  aoDevolver: devolverAoCampo,
});

// #4083 — a que não foi enviada fica no fim, depois até da resposta em curso.
const naConversa = computed(() => messages.filter(m => !m.naoEnviada));
const naoEnviadas = computed(() => messages.filter(m => m.naoEnviada));

const abrirDoHistorico = id => {
  vendoHistorico.value = false;
  abrirConversaDoHistorico(id);
};

// #982 — respostas de um toque só depois da última fala do Guia, sem nada
// pendente: são resposta àquela fala.
const mostraRespostasRapidas = computed(() => {
  if (!props.respostasRapidas.length || ocupado.value) return false;
  const ultima = naConversa.value[naConversa.value.length - 1];
  return Boolean(ultima) && ultima.message_type !== 'user';
});

const {
  mostraBotoes,
  confirmarAcao,
  recusarAcao,
  consertarAcao,
  conferirAcao,
} = useAcaoDoGuia({
  aoConfirmar: nome => emit('acaoConfirmada', nome),
  // Com uma resposta a caminho nesta conversa, ela fica: o cartão tem o botão que leva.
  aoMudarDeConversa: id => !store.temPendente() && abrirConversaDoHistorico(id),
});

// #4083 — a conversa reaberta com uma ação que começou e não tem desfecho: o
// cartão busca o que aconteceu, sem toque de ninguém. Fica aqui, e não em
// `useAcaoDoGuia`, que a voz também usa, e só no painel à vista (a lateral segue
// montada atrás da conversa embutida): é ele que avisa a tela que embute o Guia,
// e ela relê o que mudou.
watch(
  () => showPanel.value && messages.find(item => item.acaoEstado === 'comecou'),
  item => item && conferirAcao(item),
  { immediate: true }
);

// #4212 — a pessoa tocou no cartão antigo numa aba que não tem o novo: a conversa volta
// com ele. Com uma resposta a caminho, ele pode ser ela.
watch(
  () => showPanel.value && !store.temPendente() && store.semACorrigida(),
  falta => falta && abrirConversaDoHistorico(store.conversaAtual()),
  { immediate: true }
);

// A que não foi enviada ainda não respondeu nada: o botão do conserto continua.
const respondida = item =>
  item.acaoSubstituida ||
  Boolean(item.acao.mudou) ||
  consertoRespondido(naConversa.value, item);

// Enquanto a tela confere no que deu, não há o que decidir: saem o título do
// que vai mudar e os botões.
//
// #4085 — a ação recusada que já deu lugar à próxima da fila também não pergunta
// mais: na tela há sempre uma só esperando resposta.
const temProxima = ({ acao }) => acao.fila?.posicao < acao.fila?.total;
// #4212 — a pessoa já tinha confirmado este pedido: o cartão chegou parado. O botão leva ao
// que ela confirmou (`onde_ver`), e mandar outra vez é escolha dela, embaixo. Se ainda falta
// algo neste, só o que já foi.
const parada = item => item.acao.ja_foi && item.acaoEstado === 'cancelada';
const outraVez = ({ acao }) =>
  t(
    confirmaNoPainel(acao) || textoParaCliente(acao)
      ? 'AUTONOMIA_GUIDE.ACTION.SEND_AGAIN'
      : 'AUTONOMIA_GUIDE.ACTION.DO_AGAIN'
  );
const deuLugar = item =>
  item.acaoEstado === 'cancelada' && temProxima(item) && !parada(item);
const { destino } = useLevarAteLa();
// No cartão que mudou de conversa, se a conversa nova foi apagada: a campanha que ficou.
const ondeVer = item => {
  const daParada = parada(item) && !respondida(item) && item.acao.onde_ver;
  const tela = item.acao.mudou ? item.acao.mudou.onde_ver : daParada;
  return tela && destino(tela.route_name, tela.params) ? tela : null;
};
const rotuloDeOndeVer = ({ route_name: rota }) => {
  if (rota.startsWith('campaigns_'))
    return 'AUTONOMIA_GUIDE.ACTION.SEE_CAMPAIGN';
  return rota === 'inbox_conversation'
    ? 'AUTONOMIA_GUIDE.ACTION.OPEN_CONVERSATION'
    : 'AUTONOMIA_GUIDE.GO_TO_SCREEN';
};
const decidindo = item =>
  mostraBotoes(item.acaoEstado) &&
  !item.acaoConferindo &&
  !deuLugar(item) &&
  !(parada(item) && item.acao.descricao.conserto) &&
  !respondida(item);
// Âmbar é só o cartão da vez. O já respondido fica neutro, para não parecer que
// ainda pergunta, também enquanto a tela confere no que deu.
const daVez = item =>
  ['aguardando', 'executando'].includes(item.acaoEstado) &&
  !item.acaoConferindo &&
  !respondida(item);
// Depois do "Não", o botão principal fica, sem chamar.
const botaoPrincipal = ({ acaoEstado }) =>
  acaoEstado === 'cancelada'
    ? { color: 'slate', variant: 'outline', class: '-outline-offset-1' }
    : { color: 'blue', variant: 'solid' };
// Apagar já traz o próprio aviso, em vermelho, de que não tem volta.
const apaga = ({ acao }) => acao.nome.startsWith('DELETE ');
// Depois da resposta, o de apagar sai. O da automação fica se ela foi ligada, para
// dizer como parar; na que não foi feita, pareceria que foi.
const avisoAVista = item =>
  daVez(item) ||
  (!apaga(item) && (decidindo(item) || item.acaoEstado === 'feita'));
// #4085 — na hora que passou são três botões: com a conversa muito baixa, eles
// encolhem até o mínimo de toque para o aviso caber.
const botaoBaixo = item =>
  item.acao.descricao.conserto?.agora &&
  '[@container(max-height:339.98px)]:min-h-11';

const { telasValidas, layoutMultiplo, chaveDaTela, navigateTo, abrirArtigo } =
  useNavegacaoDoGuia({
    semTelas: () => props.semTelas,
    cobreATela: () => !props.embutido && isSmallScreen.value && showPanel.value,
    closePanel,
  });

// #4084 — no computador o Guia fica ao lado e a resposta sobe para o começo: o
// primeiro passo é o que a pessoa vai fazer agora.
const FOLGA_NO_TOPO = 16;
// #4083 — quando há algo para conferir, os botões do servidor (`botao`) vêm em
// azul e os que o modelo sugeriu ficam discretos.
const corDaTela = (nav, item) =>
  !nav.botao && telasValidas(item).some(entrada => entrada.nav.botao)
    ? 'slate'
    : 'blue';
const irParaATela = (nav, item) => {
  navigateTo(nav, item);
  const lista = chatContainer.value;
  const fala = lista?.querySelector(`[data-fala="${item.id}"]`);
  if (!fala || !guiaAoLado.value) return;
  const distancia =
    fala.getBoundingClientRect().top - lista.getBoundingClientRect().top;
  lista.scrollTop += distancia - FOLGA_NO_TOPO;
  ficarAqui();
};

// Com um formulário aberto ao lado, a pessoa já está na tela: "Ir para a tela" sai.
const { temJanela, noMeio } = useJanelaAberta();
const jaEstaFazendo = computed(() => guiaAoLado.value && temJanela.value);
// #4083 — o botão de conferir fica: com o card de um cliente aberto, falta ver o do outro.
const mostraTela = ({ nav }) =>
  !jaEstaFazendo.value || Boolean(nav.botao && !noMeio.value);

// #4086 — a conversa por voz mora no painel lateral. Ela pede pelo mesmo `sendMessage`, e a tela da resposta abre
// sozinha, a não ser que a pessoa esteja no meio de alguma coisa.
const recursoDeVoz = useTemVoz();
const temVoz = computed(() => !props.embutido && recursoDeVoz.value);
const { estado: voz, escrever: escreverPelaVoz } = useVozDoGuia();
const conversandoPorVoz = computed(
  () =>
    temVoz.value &&
    [SITUACOES.LIGANDO, SITUACOES.LIGADA, SITUACOES.CAIU].includes(voz.situacao)
);
// Na conversa por voz, quem pergunta o que falta é a voz.
// Sem internet o pedido espera, e o botão continua na tela: tocar outra vez não pede de novo.
const consertosPedidos = new Set();
const consertar = (item, escolha) => {
  if (voz.guardou && consertosPedidos.has(item.id)) return;
  const perguntar = pedido => {
    if (!conversandoPorVoz.value) return sendMessage(pedido);
    consertosPedidos.add(item.id);
    return escreverPelaVoz(pedido);
  };
  consertarAcao(item, perguntar, escolha?.pedido);
};
const campanhaAEspera = item =>
  item.acao &&
  confirmaNoPainel(item.acao) &&
  !respondida(item) &&
  ['aguardando', 'executando'].includes(item.acaoEstado);
const confirmandoPorVoz = computed(
  () => conversandoPorVoz.value && messages.some(campanhaAEspera)
);
// Tocar no clipe tiraria o foco do texto, e o campo sumiria antes de o toque valer.
const segurarFoco = evento => {
  if (conversandoPorVoz.value && evento.target.closest('button'))
    evento.preventDefault();
};
// No celular, o topo fica igual durante a conversa por voz inteira: nada pula quando ela toca em "Sim".
const novoAssuntoNoMenu = computed(
  () => isSmallScreen.value && conversandoPorVoz.value
);
// Com um cartão à espera, o botão forte da tela é o dele.
const cartaoAEspera = computed(
  () => messages[messages.length - 1]?.acaoEstado === 'aguardando'
);
// Com o teclado do celular aberto sobra pouco: ficam a frase do que vai sair e o botão.
const digitando = useDigitando();
const poucoEspaco = computed(
  () => isSmallScreen.value && digitando.value && confirmandoPorVoz.value
);
const soOEssencial = item => poucoEspaco.value && campanhaAEspera(item);
// A mesma altura do `@container` do cartão, para o texto e a posição mudarem juntos.
const { height: alturaDaLista } = useElementSize(chatContainer);
const listaBaixa = computed(
  () => alturaDaLista.value > 0 && alturaDaLista.value < 440
);

// O que a pessoa precisa saber antes do "Sim". A campanha diz o dela: quantas
// pessoas recebem, o que falta ou até quando dá para cancelar.
const antesDoSim = item => {
  const { alcance, volta, conserto, aviso: avisado } = item.acao.descricao;
  const aviso = chave => t(`AUTONOMIA_GUIDE.ACTION_CARD.${chave}`);
  const juntar = (...frases) => frases.filter(Boolean).join(' ');
  if (parada(item))
    return juntar(
      t('AUTONOMIA_GUIDE.ACTION.ALREADY_SENT'),
      volta
        ? null
        : t('AUTONOMIA_GUIDE.ACTION.AGAIN_NO_UNDO', { botao: outraVez(item) })
    );
  // A frase com a quantidade sai com o teclado aberto, rola para fora na tela baixa, e ao retomar a campanha nem a traz.
  if (conserto)
    return (
      ((alcance || listaBaixa.value || soOEssencial(item)) &&
        conserto.sem_a_frase) ||
      conserto.falta
    );
  if (item.acaoEstado !== 'cancelada')
    return juntar(
      alcance,
      volta || (avisado && apaga(item) ? null : aviso('NO_UNDO'))
    );
  // Sem o alcance: "Vai para 640 pessoas" logo depois do "Não" parece que vai sair.
  return aviso(volta ? 'AFTER_NO' : 'NO_UNDO_AFTER_NO');
};

// Na hora que passou, a frase cresce com o nome da campanha ou da etiqueta, e o aviso já diz para quem vai: numa tela
// baixa ela rola junto, em vez de ficar cortada debaixo do aviso. Ao mudar, a etiqueta não está nela: numa tela larga, cabe antes.
const PRESA_SE_ALTA =
  '[@container(min-height:440px)]:sticky [@container(min-height:440px)]:-top-4';
const fraseSolta = ({ acao: { descricao } }) => {
  if (!descricao.conserto?.sem_a_frase) return '';
  return descricao.alcance
    ? `[@container(min-width:320px)_and_(min-height:340px)]:sticky [@container(min-width:320px)_and_(min-height:340px)_and_(max-height:439.98px)]:-top-[3.25rem] ${PRESA_SE_ALTA}`
    : PRESA_SE_ALTA;
};

// Uma frase comprida rola por dentro: o que ela precisa saber antes do "Sim" continua à vista.
const alturaDaFrase = item =>
  soOEssencial(item) && [
    'overflow-y-auto',
    vistaBaixa.value ? 'max-h-[3.75rem]' : 'max-h-[6.75rem]',
  ];
// Aí os dois botões dividem a linha, e o que ela precisa saber antes do "Sim" cabe junto.
//
// Na hora que passou são três: o de escolher outra hora fica com a linha dele, e os curtos dividem a outra, também com a
// conversa baixa, para o que vai sair e para quantos caber junto.
const larguraDoBotao = item => {
  if (soOEssencial(item)) return 'flex-auto !px-2';
  return item.acao.descricao.conserto?.agora
    ? 'w-full [@container(max-height:339.98px)]:w-auto [@container(max-height:339.98px)]:flex-auto [@container(max-height:339.98px)]:!px-2'
    : 'w-full';
};
// Na fila, em tela estreita, o "1 de 2" quebra o título em duas linhas. O topo preso sobe mais uma, e a frase aparece inteira.
const tituloEmDuasLinhas = ({ acao }) => {
  const { conserto } = acao.descricao;
  // A frase solta ainda rola junto nessas medidas: subiria por cima do cartão de cima.
  if (!acao.fila || (conserto && !conserto.agora) || fraseSolta({ acao }))
    return null;
  return conserto
    ? '[@container(max-width:319.98px)_and_(min-height:276px)_and_(max-height:439.98px)]:!-top-[4.5rem]'
    : '[@container(max-width:319.98px)_and_(min-height:276px)_and_(max-height:339.98px)]:!-top-[4.5rem]';
};
const linhaDosBotoes = item => {
  const agora = item.acao.descricao.conserto?.agora;
  if (soOEssencial(item) && agora)
    return ['flex-wrap gap-2', { 'mt-1': !vistaBaixa.value }];
  if (soOEssencial(item)) return 'flex-row-reverse flex-wrap gap-3 mt-1';
  return [
    'flex-col gap-3 mt-1',
    agora &&
      '[@container(max-height:339.98px)]:flex-row [@container(max-height:339.98px)]:flex-wrap',
  ];
};
// Escreve-se num lugar só, a barra, quando os dois campos disputam a tela: no celular, e com uma confirmação à espera.
// O que ela já começou no campo do painel, texto ou arquivo, continua à vista, e o campo não some debaixo do cursor.
const campoComFoco = ref(false);
const escreveNaBarra = computed(
  () =>
    conversandoPorVoz.value &&
    !pendentes.value.length &&
    !composerRef.value?.temTexto &&
    !campoComFoco.value &&
    (isSmallScreen.value || confirmandoPorVoz.value)
);
// Escondido, o campo mede zero: a altura dele se acerta quando volta.
watch(escreveNaBarra, async fora => {
  if (fora) return;
  await nextTick();
  composerRef.value?.adjustHeight();
});
if (!props.embutido) {
  usePonteDaVoz({
    enviar: sendMessage,
    reenviar,
    tentarDeNovo: falha => tentarDeNovo(falha, { sozinha: true }),
    lugar: lugarDaPergunta,
    podeEnviar: () =>
      !gravandoVoz.value &&
      !abrindoConversa.value &&
      (!ocupado.value || podeEscreverNoMeio.value),
    andamento,
    aoResponder: resposta => {
      // A confirmação abre aqui, no Guia: ir para a tela a tiraria da frente no celular.
      if (resposta.acao && confirmaNoPainel(resposta.acao)) return;
      const [tela] = telasValidas(resposta);
      if (tela && !temJanela.value && !telaEmUso())
        navigateTo(tela.nav, resposta);
    },
  });
}
// A barra cresce, o campo sai, o teclado abre: quem estava no fim da conversa continua no fim.
const PERTO_DO_FIM_PX = 40;
let listaAberta = null;
// O teclado sobe em etapas: a frase fica à vista até ele parar, ou até ela rolar por conta própria.
let trazendoAFrase = false;
watch(poucoEspaco, comecou => {
  trazendoAFrase = comecou;
});
useEventListener(
  chatContainer,
  ['wheel', 'touchmove', 'pointerdown'],
  () => {
    trazendoAFrase = false;
  },
  { passive: true }
);
const trazerAFrase = lista => {
  const frase = [...lista.querySelectorAll('[data-junto-do-botao]')].pop();
  if (!frase) return;
  lista.scrollTop +=
    frase.getBoundingClientRect().top - lista.getBoundingClientRect().top;
};
watch(alturaDaLista, (altura, antes) => {
  const lista = chatContainer.value;
  // Escondida atrás do histórico, a lista mede zero e guarda o lugar de quem lia.
  if (!lista || !altura) return;
  const acabouDeAbrir = lista !== listaAberta;
  listaAberta = lista;
  if (!conversandoPorVoz.value) return;
  const faltava = lista.scrollHeight - lista.scrollTop - antes;
  if (trazendoAFrase) trazerAFrase(lista);
  else if (acabouDeAbrir) aoFim();
  // Direto, sem `aoFim`: quem rolou por conta própria não volta a ser levado pela resposta que chega.
  else if (!poucoEspaco.value && antes && faltava <= PERTO_DO_FIM_PX)
    lista.scrollTop = lista.scrollHeight;
});
// O recado do microfone fica no fim da conversa até ela escrever ou tentar de novo.
const ultimaMensagem = () => messages[messages.length - 1]?.id || 0;
const recusouDepoisDe = ref(props.vozRecusada ? ultimaMensagem() : null);
const microfoneRecusado = computed(
  () =>
    recursoDeVoz.value &&
    voz.microfone !== MICROFONE.LIVRE &&
    recusouDepoisDe.value === ultimaMensagem()
);
watch(
  () => voz.recusas,
  async () => {
    // Quem mostra é a conversa que está na tela: o painel lateral, ou a embutida onde ele não aparece.
    if (props.embutido !== telaTemGuiaEmbutido.value) return;
    recusouDepoisDe.value = ultimaMensagem();
    await aoFim();
    // A conversa segue por escrito: o campo já espera.
    panelRef.value?.querySelector('textarea')?.focus();
  }
);
// A conversa da automação volta com outros balões, e o recado continua no fim dela.
let recadoFica = false;
watch(
  abrindoConversa,
  abrindo => {
    if (!props.embutido) return;
    if (abrindo) recadoFica = microfoneRecusado.value;
    else if (recadoFica) recusouDepoisDe.value = ultimaMensagem();
  },
  { flush: 'sync' }
);
// Com o microfone desligado, o do campo também não gravaria. Quando só a voz não abriu, ele grava uma mensagem.
const semGravar = computed(
  () =>
    temVoz.value ||
    (microfoneRecusado.value && voz.microfone !== MICROFONE.SEM_VOZ)
);
const convidaAEscrever = computed(() => {
  if (!temVoz.value)
    return microfoneRecusado.value ? t('GUIA_VOZ.PAINEL.ESCREVA') : '';
  const temBotao =
    [SITUACOES.DESLIGADA, SITUACOES.FIM].includes(voz.situacao) &&
    !voz.emLigacao;
  return temBotao &&
    ![MICROFONE.DESLIGADO, MICROFONE.SEM_VOZ].includes(voz.microfone)
    ? t('GUIA_VOZ.PAINEL.OU_ESCREVA')
    : t('GUIA_VOZ.PAINEL.ESCREVA');
});

// Só o número de mensagens não basta: o desfecho da ação ("Pronto, feito.")
// entra num cartão que já existe, sem criar mensagem nenhuma, e ficava abaixo
// da dobra. A assinatura abaixo muda também quando o estado da ação muda.
const scrollSignal = computed(() =>
  messages
    .map(
      item =>
        `${item.id}:${item.acaoEstado || ''}:${item.acaoResultado || ''}:${item.voz?.estado || ''}`
    )
    .join('|')
);

// Várias chegaram paradas: não há o que decidir, e a pessoa lê da primeira para baixo.
const primeiraDasParadas = () => {
  const itens = naConversa.value;
  const ehParada = item => item?.acao && parada(item);
  const ultima = itens.length - 1;
  if (!ehParada(itens[ultima])) return null;
  let lugar = ultima;
  while (itens[lugar].acao.fila?.posicao > 1 && ehParada(itens[lugar - 1]))
    lugar -= 1;
  return lugar < ultima ? itens[lugar] : null;
};
let paradaMostrada = null;
// O toque numa parada que tem outra embaixo: o desfecho aparece nela, e o botão da outra não pode cair sob o dedo.
const mexeuNumaParadaDeCima = (agora, antes) => {
  const sinais = antes.split('|');
  const lugar = agora.split('|').findIndex((sinal, i) => sinal !== sinais[i]);
  const item = messages[lugar];
  return (
    lugar < messages.length - 1 &&
    item?.acao?.ja_foi &&
    sinais[lugar]?.startsWith(`${item.id}:`)
  );
};

// #4083 — a fala do Guia aparece pelo começo (`useRolagemDoGuia`); o resto (a
// pergunta que saiu, o desfecho de um cartão) fica no fim.
watch(
  [scrollSignal, () => messages.length, () => naoEnviadas.value.length],
  ([sinal, , falhas], [sinalAntes, antes, falhasAntes]) => {
    if (falhas > falhasAntes) {
      mostrarFalha();
      return;
    }
    if (mexeuNumaParadaDeCima(sinal, sinalAntes)) return;
    const primeira = primeiraDasParadas();
    if (primeira && primeira.id !== paradaMostrada) {
      paradaMostrada = primeira.id;
      // Logo depois de responder a de cima, o desfecho dela continua à vista.
      if (primeira.chegouEm) mostrarFala(primeira.id);
      else mostrarDoComeco(primeira.id);
      return;
    }
    const nova = messages.reduce((a, b) => (b.id > a.id ? b : a), { id: 0 });
    const falouAgora =
      messages.length === antes + 1 && nova.message_type === 'assistant';
    // Pelo id: o `reduce` da store entrega outro embrulho do mesmo item.
    const ehAUltima =
      nova.id === naConversa.value[naConversa.value.length - 1]?.id;
    // #4086 — a voz manda tocar no botão da campanha, que fica no fim do cartão.
    const pedeOToque =
      conversandoPorVoz.value &&
      campanhaAEspera(nova) &&
      (ehAUltima || !nova.chegouEm);
    if (!falouAgora || pedeOToque) aoFim();
    else if (nova.chegouEm) mostrarFala(nova.id);
    // A que pede uma decisão chega com os botões à vista.
    else if (ehAUltima && !ocupado.value && nova.acao) mostrarDecisao();
    // Com outra pergunta já em curso, a pessoa ainda vai ler esta.
    else if (ehAUltima && !ocupado.value) acompanharResposta();
    else manterResposta();
  }
);
watch(ocupado, trabalhando => {
  if (trabalhando) aoFim();
});
// A lista chega depois da resposta e muda a altura da conversa.
const listaCarregou = () =>
  naConversa.value.at(-1)?.acao ? mostrarDecisao() : acompanharResposta();

// Esc fecha o painel de onde quer que o foco esteja (o painel é uma região
// lateral, não um modal, então o foco pode estar fora dele).
useEventListener(document, 'keydown', event => {
  if (props.embutido || event.key !== 'Escape' || !showPanel.value) return;
  // Com uma janela aberta, o Esc é dela.
  if (document.querySelector('dialog[open]')) return;
  closePanel();
});

// Ao abrir, o foco vai para a região — que tem nome — em vez de continuar no
// lançador, que some. Fechar devolve o foco ao lançador, e isso é feito lá,
// quando o painel fecha (a bolinha ou o botão do cabeçalho, #3192).
watch(showPanel, async aberto => {
  if (!aberto || props.embutido) return;
  await nextTick();
  // #4086 — a conversa por voz seguiu com o painel fechado: ele abre no fim dela, onde estão os botões.
  if (temVoz.value) aoFim();
  // Sem microfone, o foco vai para o campo.
  if (!microfoneRecusado.value) panelRef.value?.focus();
});

useAvisosNaConversa({
  embutido: props.embutido,
  showPanel,
  lista: chatContainer,
  abrindoConversa,
  conversaAVista: computed(
    () =>
      showPanel.value &&
      !vendoHistorico.value &&
      !vendoMemoria.value &&
      !mostrarEsqueleto.value &&
      !falhouAoAbrir.value
  ),
  isSending,
  temMensagemPorSair: () => messages.some(m => m.esperando || m.naoEnviada),
  falhouAoAbrir,
  abrirConversa,
  reabrirConversaAtual,
  voltarParaAConversa: () => {
    vendoHistorico.value = false;
    vendoMemoria.value = false;
  },
  ficarNaConversa: () => temVoz.value && voz.situacao !== SITUACOES.DESLIGADA,
});

// The guide thread is a global module-level singleton; clear it when switching accounts so the
// previous account's conversation never lingers on screen for a different account/operator.
watch(accountId, () => {
  vendoHistorico.value = false;
  vendoMemoria.value = false;
  recomecar();
  // A pergunta pronta que outra tela deixou era da conta anterior (#977).
  if (!props.embutido) consumirPedido();
  if (showPanel.value) reabrirConversaAtual();
});

// #859 — o modelo pronto que a pessoa escolheu na lista vira a primeira pergunta,
// uma vez só. Espera a conta dizer que o Guia está ligado.
let pedidoInicialEnviado = false;
watch(
  isEnabled,
  ligado => {
    const temAnexos = props.anexosIniciais.length > 0;
    if (!ligado || pedidoInicialEnviado) return;
    if (!props.pedidoInicial && !temAnexos) return;
    pedidoInicialEnviado = true;
    // A pergunta entra na conversa já, e sai quando os anexos terminarem de subir.
    props.anexosIniciais
      .slice(0, MAX_ANEXOS_POR_CONVERSA)
      .forEach(arquivo => anexarArquivo(arquivo));
    // Um deles não pode entrar: o pedido fica no campo, com o motivo.
    if (recado.value) {
      devolverAoCampo(props.pedidoInicial);
      emit('pedidoInicialEnviado');
      return;
    }
    if (sendMessage(props.pedidoInicial)) emit('pedidoInicialEnviado');
  },
  { immediate: true }
);

// Tela de uma automação que já existe: retoma a conversa em que ela foi montada
// ou mexida por último. Não interrompe pergunta em curso, e a conversa que já
// está na tela (a mesma que acabou de criar a automação) fica como está.
watch(
  () => [isEnabled.value, props.automacaoId, props.automacaoDoMotor],
  ([ligado, id]) => {
    if (!props.embutido || !ligado || !id) return;
    if (isSending.value || store.pendente()) return;
    abrirConversa(
      async () => {
        const resposta = props.automacaoDoMotor
          ? await AutonomiaGuideAPI.conversaDaAutomacao(id, { motor: true })
          : await AutonomiaGuideAPI.conversaDaAutomacao(id);
        const mesma =
          resposta.data?.id && resposta.data.id === store.conversaAtual();
        return mesma ? { data: {} } : resposta;
      },
      () => {
        falhouAoAbrir.value = true;
      }
    );
  },
  { immediate: true }
);

// #977 — pergunta pronta que outra tela (a Central de Ajuda) mandou pelo canal
// do Guia. A conversa embutida não ouve o canal.
//
// Mesma regra do campo de digitar: chegou com uma pergunta em curso, não fica
// guardada para sair depois — é descartada com o mesmo aviso. Senão o clique
// duplo mandaria a pergunta duas vezes, e uma pergunta velha sairia minutos
// depois, fora de contexto. Lê o valor atual, não o do aviso: se o envio logo
// abaixo já gastou o pedido, não há o que descartar.
watch(
  pedidoDoCanal,
  () => {
    if (props.embutido || !pedidoDoCanal.value || !ocupado.value) return;
    consumirPedido();
    useAlert(t('AUTONOMIA_GUIDE.SENDING'));
  },
  { immediate: true }
);

// Fechar o painel desiste do pedido que ainda não saiu.
watch(showPanel, aberto => {
  campoComFoco.value = false;
  if (!aberto && !props.embutido) consumirPedido();
});

// Sai uma vez, com o painel lateral aberto, o Guia ligado e nada em curso. A
// única espera é a que a própria abertura causa: a conversa guardada voltando
// (ela trocaria as mensagens e cortaria a resposta) e a pergunta dela que
// ainda esperava resposta.
//
// O pedido é gasto antes de enviar: se `sendMessage` recusar, ele não volta
// para a fila, senão tentaria de novo sem parar. Toda recusa possível aqui
// (gravação de voz no campo, anexo subindo) já avisa a pessoa por quê.
watch(
  () =>
    !props.embutido &&
    Boolean(pedidoDoCanal.value) &&
    showPanel.value &&
    !ocupado.value &&
    !abrindoConversa.value,
  pronto => {
    if (pronto) sendMessage(consumirPedido());
  },
  { immediate: true }
);

// Aberto por cima de uma gaveta da página, o Guia fica na frente dela.
const camada = computed(() => (temJanela.value ? 'z-[110]' : 'z-40'));
const classeDoPainel = computed(() =>
  props.embutido
    ? 'bg-n-surface-2 h-full w-full overflow-hidden flex rounded-xl border border-n-weak'
    : // #3184 — celular (abaixo de 768 px): tela cheia, por cima. Do tablet
      // para cima: coluna ao lado, com a largura de useLarguraDoGuia.
      'bg-n-surface-2 h-[calc(100%-var(--guia-embaixo,0px))] md:h-full overflow-hidden flex-col fixed top-0 ltr:right-0 rtl:left-0 w-full transition-transform duration-300 ease-in-out md:static md:shrink-0 ltr:border-l rtl:border-r border-n-weak shadow-lg md:shadow-none flex focus:outline-none'
);
</script>

<template>
  <div
    v-if="showPanel"
    ref="panelRef"
    v-on-click-outside="foraDoPainel"
    data-guia-painel
    :role="embutido ? 'region' : 'complementary'"
    :tabindex="embutido ? undefined : -1"
    :aria-label="$t('AUTONOMIA_GUIDE.A11Y.PANEL')"
    :class="[classeDoPainel, { [camada]: !embutido }]"
    :style="estiloDoPainel"
  >
    <div class="flex flex-col h-full text-sm leading-6 tracking-tight w-full">
      <GuideHeader
        v-if="!embutido"
        v-show="!poucoEspaco"
        :title="tituloDoPainel"
        :can-reset="hasMessages && !vendoHistorico && !vendoMemoria"
        :vendo-historico="vendoHistorico"
        :vendo-memoria="vendoMemoria"
        :novo-assunto-no-menu="novoAssuntoNoMenu"
        :pode-anexar="escreveNaBarra && !ocupado"
        @anexar="composerRef.escolherArquivo()"
        @reset="resetConversation"
        @historico="alternarHistorico"
        @feitos="abrirFeitos"
        @memoria="alternarMemoria"
        @close="closePanel"
      />

      <!-- `relative` nas três áreas que rolam: sem ele, os textos só para leitor de tela
           escapam delas e esticam a página inteira até uma área em branco. -->
      <div
        v-if="vendoHistorico"
        class="relative flex-1 flex px-4 py-4 overflow-y-auto"
      >
        <GuideHistorico
          :conversa-atual="store.conversaAtual()"
          :aba-inicial="abaDoHistorico"
          @aba="abaDoHistorico = $event"
          @abrir="abrirDoHistorico"
          @apagou="conversaApagada"
        />
      </div>

      <div
        v-else-if="vendoMemoria"
        class="relative flex-1 flex px-4 py-4 overflow-y-auto"
      >
        <GuideMemoria :lista="listaDaConversa" @perguntar="sendMessage" />
      </div>

      <!-- `isolate`: as camadas do cartão ficam aqui, e o menu do topo abre por cima. -->
      <div
        v-show="!vendoHistorico && !vendoMemoria"
        ref="chatContainer"
        role="log"
        aria-live="polite"
        :aria-busy="ocupado ? 'true' : 'false'"
        :aria-label="$t('AUTONOMIA_GUIDE.A11Y.LOG')"
        class="relative isolate flex-1 flex px-4 overflow-y-auto items-start bg-n-slate-2 [container-type:size]"
        :class="poucoEspaco ? 'pt-1 pb-2' : 'py-4'"
        @keydown="rolouPeloTeclado"
        @pointerdown.self="pegouABarra"
        @wheel.passive="pessoaRolou"
        @touchmove.passive="pessoaRolou"
      >
        <!-- #861 — reabrindo a conversa guardada: dois balões de esqueleto. -->
        <div
          v-if="mostrarEsqueleto"
          data-esqueleto
          class="flex-1 flex flex-col gap-4 w-full"
          role="status"
        >
          <span class="sr-only">{{
            $t('AUTONOMIA_GUIDE.HISTORY.OPENING')
          }}</span>
          <div
            class="self-end h-10 w-2/3 rounded-2xl bg-n-alpha-2 animate-pulse"
          />
          <div class="h-20 w-5/6 rounded-2xl bg-n-alpha-1 animate-pulse" />
        </div>
        <div
          v-else-if="falhouAoAbrir"
          data-falhou-ao-abrir
          class="flex-1 flex flex-col items-start gap-3 px-1 py-2"
        >
          <p class="mb-0 text-sm text-n-slate-12">
            {{ $t('AUTONOMIA_GUIDE.HISTORY.REOPEN_FAILED') }}
          </p>
          <Button
            :label="$t('AUTONOMIA_GUIDE.HISTORY.START_NEW')"
            icon="i-lucide-message-circle-plus"
            blue
            faded
            class="min-h-11"
            @click="resetConversation"
          />
        </div>
        <div
          v-else-if="hasMessages"
          class="space-y-4 flex-1 flex flex-col w-full"
        >
          <template v-for="item in naConversa" :key="item.id">
            <GuideUserMessage
              v-if="item.message_type === 'user'"
              :item="item"
              destaque
              @tentar-de-novo="tentarVozDeNovo(item)"
            />
            <div
              v-else
              data-fala-do-guia
              :data-fala="item.id"
              :data-aviso-id="item.aviso?.id"
              class="flex flex-col gap-2 w-full scroll-mt-4"
            >
              <!-- #935 — o Guia falou primeiro: um aviso do que ele mediu na conta. -->
              <span
                v-if="item.aviso"
                data-aviso
                class="inline-flex items-center self-start gap-1 px-2 py-0.5 rounded-full bg-n-amber-3 text-n-amber-11 text-xs font-medium"
              >
                <span class="i-lucide-bell-ring size-3" aria-hidden="true" />
                {{ $t('AUTONOMIA_GUIDE.AVISOS.SELO') }}
              </span>
              <!-- #4085 — a próxima ação da fila não tem fala: só o cartão. -->
              <div
                v-if="item.message.content || !item.acao"
                class="flex flex-col w-full"
              >
                <!-- #3158 — com gráfico do relatório, cada um no lugar do marcador. -->
                <GuideResposta
                  :message="item.message"
                  :graficos="item.graficos || []"
                  :sender-name="$t('AUTONOMIA_GUIDE.TITLE')"
                />
                <!-- A resposta não veio: um toque manda a mesma pergunta de
                     novo, sem precisar redigitar — ou, quando ela só se
                     perdeu no caminho, busca de novo a do mesmo pedido. Só na
                     última mensagem; o aviso que chega depois não conta. -->
                <Button
                  v-if="
                    (item.repetir || item.retomar) &&
                    item.id === ultimaDaPergunta &&
                    !ocupado
                  "
                  data-tentar-de-novo
                  :label="$t('AUTONOMIA_GUIDE.RETRY')"
                  icon="i-lucide-rotate-ccw"
                  slate
                  faded
                  class="self-start mt-2 ms-9 min-h-11"
                  @click="tentarDeNovo(item)"
                />
              </div>
              <!-- O que o Guia já fez neste turno, com o desfazer (#855). -->
              <GuideExecucao
                v-if="item.execucao"
                class="ms-9"
                :execucao="item.execucao"
              />
              <!-- #936 — o trabalho grande planejado neste turno: amostra, andamento e relatório. -->
              <GuideTarefa
                v-if="item.tarefa"
                class="ms-9"
                :tarefa-id="item.tarefa.id"
                @espera-resposta="mostrarFalha"
              />
              <!-- #3158 (B8b) — a revisão de conversas: andamento e, no fim, os motivos. -->
              <GuideRevisao
                v-if="item.revisao"
                class="ms-9"
                :revisao-id="item.revisao.id"
              />
              <!-- #933 — o que o Guia anotou neste turno, com "Esquecer". -->
              <GuideAnotei
                v-for="lembranca in item.lembrancas || []"
                :key="lembranca.id"
                class="ms-9"
                :lembranca="lembranca"
                @esqueceu="esquecerLembranca(item.id, $event)"
              />
              <!-- #4082 — "o que você sabe da minha empresa?": a lista viva, com corrigir e apagar. Ela chega depois da
                   resposta, e a tela fica no começo da última. -->
              <div
                v-if="listasNasRespostas[item.id] && !vendoMemoria"
                data-lista-anotada
                aria-live="off"
                class="md:ms-9 px-1 py-2 rounded-xl border border-n-weak bg-n-solid-1"
              >
                <GuideMemoria
                  :mostrar="listasNasRespostas[item.id]"
                  :lista="listaDaConversa"
                  @perguntar="sendMessage"
                  @carregou="listaCarregou"
                />
              </div>
              <!-- Ação que não tem volta: a pessoa lê o que vai acontecer, com
                   os valores, e só então confirma. Nada executa antes disso. -->
              <!-- #3184 — cartão próprio, âmbar, diferente dos botões de pergunta:
                   aqui a pessoa decide mudar algo na conta. -->
              <div
                v-if="item.acao"
                data-cartao-acao
                class="ms-9 rounded-xl border-2 p-4 flex flex-col gap-2"
                :class="
                  daVez(item)
                    ? 'border-n-amber-7 bg-n-amber-2'
                    : 'border-n-weak bg-n-solid-1'
                "
              >
                <!-- O que vai sair fica à vista até a pessoa responder: num cartão mais
                     alto que a tela, ela lê a mensagem sem perder o dia e a hora. Com a
                     conversa baixa (celular deitado), cobriria os botões: aí rola. Um pouco
                     mais alta, fica só a frase, e o título rola. Se falta algo, o topo é
                     mais alto e cobriria o que falta: rola antes. Na hora que passou, os dois
                     botões curtos dividem a linha e abrem lugar para a frase.
                     Com o teclado aberto, o que falta toma o lugar dele. -->
                <div
                  v-if="!(soOEssencial(item) && item.acao.descricao.conserto)"
                  data-o-que-muda
                  :data-junto-do-botao="campanhaAEspera(item) || undefined"
                  class="flex flex-col gap-2"
                  :class="
                    soOEssencial(item)
                      ? ['order-1', alturaDaFrase(item)]
                      : daVez(item)
                        ? [
                            'relative z-10 -mx-4 -mt-4 mb-1 px-4 pt-4 pb-1 rounded-t-xl bg-n-amber-2',
                            'after:absolute after:inset-x-0 after:top-full after:h-4 after:bg-gradient-to-b after:from-n-amber-2 after:from-50% after:to-transparent after:pointer-events-none',
                            fraseSolta(item) ||
                              (item.acao.descricao.conserto?.agora
                                ? '[@container(min-height:276px)]:sticky [@container(min-height:276px)_and_(max-height:439.98px)]:-top-[3.25rem] [@container(min-height:440px)]:-top-4'
                                : item.acao.descricao.conserto?.opcoes
                                  ? '[@container(min-height:480px)]:sticky [@container(min-height:480px)]:-top-4'
                                  : item.acao.descricao.conserto
                                    ? '[@container(min-height:340px)]:sticky [@container(min-height:340px)]:-top-4'
                                    : '[@container(min-height:276px)]:sticky [@container(min-height:276px)_and_(max-height:339.98px)]:-top-[3.25rem] [@container(min-height:340px)]:-top-4'),
                            tituloEmDuasLinhas(item),
                          ]
                        : 'mb-2'
                  "
                >
                  <!-- Recusada, ela já foi respondida: o "Sim" fica, sem a pergunta. -->
                  <div
                    v-if="
                      decidindo(item) &&
                      item.acaoEstado !== 'cancelada' &&
                      !soOEssencial(item)
                    "
                    class="flex items-baseline justify-between gap-3 text-sm font-semibold text-n-amber-12"
                  >
                    <p class="mb-0 text-sm">
                      {{ $t('AUTONOMIA_GUIDE.ACTION_CARD.TITLE') }}
                    </p>
                    <span
                      v-if="item.acao.fila"
                      data-posicao
                      class="shrink-0 tabular-nums"
                    >
                      {{
                        $t('AUTONOMIA_GUIDE.ACTION_CARD.POSITION', {
                          posicao: item.acao.fila.posicao,
                          total: item.acao.fila.total,
                        })
                      }}
                    </span>
                  </div>
                  <p
                    class="mb-0 text-base break-words text-pretty text-n-slate-12"
                  >
                    {{ item.acao.descricao.frase }}
                  </p>
                </div>
                <!-- O pedido literal, sempre visível: a frase acima pode
                     suavizar, isto não. É o que torna a confirmação informada —
                     por isso não fica no menor texto do cartão. No que mudou de
                     conversa não há o que confirmar: ele está no cartão de lá. -->
                <p
                  v-if="item.acao.descricao.detalhe && !item.acao.mudou"
                  class="mb-0 text-sm whitespace-pre-line break-words text-n-slate-11"
                >
                  {{ item.acao.descricao.detalhe }}
                </p>
                <!-- Criar ou mudar automação: como ela vai ficar, na língua do
                     resumo, com o que muda marcado. Outra ação com dados
                     compostos diz só quantos são — nunca a estrutura crua. -->
                <GuidePreviaAutomacao
                  v-if="ehAcaoDeAutomacao(item.acao.nome)"
                  :acao="item.acao"
                />
                <p
                  v-else-if="item.acao.descricao.ajustes > 0"
                  class="mb-0 text-sm text-n-slate-11"
                >
                  {{
                    $t('AUTONOMIA_GUIDE.ACTION.MORE_ADJUSTMENTS', {
                      n: item.acao.descricao.ajustes,
                    })
                  }}
                </p>
                <p
                  v-if="item.acao.descricao.aviso && avisoAVista(item)"
                  data-aviso
                  class="mt-4 text-sm font-medium break-words"
                  :class="
                    daVez(item)
                      ? 'relative z-20 pb-3 -mb-3 bg-n-amber-2 text-n-ruby-11'
                      : 'mb-0 text-n-slate-12'
                  "
                >
                  {{ item.acao.descricao.aviso }}
                </p>
                <!-- Cada estado tem o seu próprio ramo, nomeado. A primeira
                     versão usava `v-else` para "cancelada", então o estado
                     "executando" caía nele: quem clicava em Confirmar lia
                     "Você cancelou esta ação" enquanto a ação rodava. -->
                <p
                  v-if="item.acaoConferindo"
                  data-conferindo
                  class="flex items-start gap-2 mb-0 mt-4 text-sm text-n-slate-12"
                >
                  <span
                    class="i-lucide-loader-circle animate-spin size-4 shrink-0 mt-0.5"
                  />
                  {{ $t('AUTONOMIA_GUIDE.ACTION.CHECKING') }}
                </p>
                <p
                  v-else-if="item.acaoEstado === 'executando'"
                  class="flex items-center gap-2 mb-0 mt-4 text-sm text-n-slate-11"
                >
                  <span
                    class="i-lucide-loader-circle animate-spin size-4 shrink-0"
                  />
                  {{ $t('AUTONOMIA_GUIDE.ACTION.RUNNING') }}
                </p>
                <!-- #4085 — o mesmo pedido, feito em outra conversa: o cartão que vale é o de lá. -->
                <template
                  v-else-if="item.acaoEstado === 'cancelada' && item.acao.mudou"
                >
                  <p
                    data-mudou
                    class="mb-0 mt-2 text-sm font-medium break-words text-n-slate-12"
                  >
                    {{ $t(fraseDeQueMudou(item)) }}
                  </p>
                  <Button
                    v-if="item.acao.mudou.conversa_id"
                    :label="$t('AUTONOMIA_GUIDE.ACTION.SEE_NEW_CARD')"
                    blue
                    class="w-full min-h-12 mt-1"
                    @click="
                      abrirConversaDoHistorico(item.acao.mudou.conversa_id)
                    "
                  />
                </template>
                <p
                  v-else-if="
                    item.acaoEstado === 'cancelada' &&
                    !item.acaoSubstituida &&
                    !(parada(item) && decidindo(item))
                  "
                  class="mb-0 mt-4 text-sm"
                  :class="
                    parada(item)
                      ? 'font-medium text-n-slate-12'
                      : 'text-n-slate-11'
                  "
                >
                  {{
                    parada(item)
                      ? $t('AUTONOMIA_GUIDE.ACTION.ALREADY_SENT')
                      : $t('AUTONOMIA_GUIDE.ACTION.CANCELLED')
                  }}
                </p>
                <GuideAcaoSemCerteza
                  v-else-if="item.acaoEstado === 'sem_certeza'"
                  :tela="item.acaoTela"
                  :discreto="temProxima(item)"
                  @abrir="navigateTo"
                  @conferir="conferirAcao(item)"
                />
                <p
                  v-else-if="item.acaoResultado"
                  class="mb-0 mt-4 text-sm font-medium break-words"
                  :class="{
                    'text-n-teal-12': item.acaoEstado === 'feita',
                    'text-n-ruby-11': item.acaoEstado === 'falhou',
                    'text-n-slate-12': !['feita', 'falhou'].includes(
                      item.acaoEstado
                    ),
                  }"
                >
                  {{ item.acaoResultado }}
                </p>
                <!-- #3184 — só chega aqui o que o desfazer não alcança (o resto o
                     Guia faz direto, com desfazer por 5 dias). Dizer isso antes
                     do "Sim" é o que torna a decisão informada. -->
                <p
                  v-if="
                    decidindo(item) &&
                    item.acaoEstado !== 'executando' &&
                    antesDoSim(item)
                  "
                  data-sem-desfazer
                  :data-junto-do-botao="
                    (campanhaAEspera(item) &&
                      Boolean(item.acao.descricao.conserto)) ||
                    undefined
                  "
                  class="text-sm font-medium"
                  :class="[
                    daVez(item)
                      ? 'relative z-20 pb-3 -mb-3 bg-n-amber-2 text-n-amber-12'
                      : 'mb-0 text-n-slate-12',
                    {
                      'mt-4':
                        parada(item) ||
                        (daVez(item) && !item.acao.descricao.aviso),
                    },
                  ]"
                >
                  {{ antesDoSim(item) }}
                </p>
                <Button
                  v-if="ondeVer(item)"
                  data-onde-ver
                  :label="$t(rotuloDeOndeVer(ondeVer(item)))"
                  blue
                  class="w-full min-h-12 mt-1"
                  @click="navigateTo(ondeVer(item))"
                />
                <!-- Os botões e os avisos passam por cima do topo preso: uma frase muito
                     comprida nunca impede de responder nem esconde o que não tem volta. -->
                <div
                  v-if="decidindo(item)"
                  class="flex order-1"
                  :class="[
                    linhaDosBotoes(item),
                    { 'relative z-20 bg-n-amber-2': daVez(item) },
                  ]"
                >
                  <!-- Poucos para escolher: cada um é um botão, com o mesmo peso, e o nome
                       comprido quebra a linha em vez de sumir. -->
                  <template v-if="item.acao.descricao.conserto?.opcoes">
                    <Button
                      v-for="opcao in item.acao.descricao.conserto.opcoes"
                      :key="opcao.pedido"
                      data-opcao
                      :disabled="item.acaoEstado === 'executando'"
                      class="!h-auto min-h-12 py-2 bg-n-solid-1 -outline-offset-1"
                      :class="larguraDoBotao(item)"
                      :color="botaoPrincipal(item).color"
                      variant="outline"
                      @click="consertar(item, opcao)"
                    >
                      <span class="min-w-0 break-words">
                        {{ opcao.rotulo }}
                      </span>
                    </Button>
                  </template>
                  <Button
                    v-else-if="item.acao.descricao.conserto"
                    data-conserto
                    :label="item.acao.descricao.conserto.rotulo"
                    :disabled="item.acaoEstado === 'executando'"
                    v-bind="botaoPrincipal(item)"
                    class="min-h-12"
                    :class="[
                      item.acao.descricao.conserto.agora
                        ? 'w-full'
                        : larguraDoBotao(item),
                      botaoBaixo(item),
                    ]"
                    @click="consertar(item)"
                  />
                  <Button
                    v-else
                    :label="
                      parada(item)
                        ? outraVez(item)
                        : $t('AUTONOMIA_GUIDE.ACTION.CONFIRM')
                    "
                    :disabled="item.acaoEstado === 'executando'"
                    v-bind="
                      ondeVer(item)
                        ? { slate: true, link: true }
                        : botaoPrincipal(item)
                    "
                    :class="
                      ondeVer(item)
                        ? 'w-full min-h-11 underline underline-offset-4'
                        : ['min-h-12', larguraDoBotao(item)]
                    "
                    @click="confirmarAcao(item)"
                  />
                  <Button
                    v-if="item.acaoEstado !== 'cancelada'"
                    :label="
                      item.acao.descricao.conserto?.nao ||
                      (soOEssencial(item)
                        ? $t('GUIA_VOZ.CARTAO.AGORA_NAO')
                        : $t('AUTONOMIA_GUIDE.ACTION.CANCEL'))
                    "
                    :disabled="item.acaoEstado === 'executando'"
                    class="min-h-12 bg-n-solid-1 -outline-offset-1"
                    :class="[larguraDoBotao(item), botaoBaixo(item)]"
                    slate
                    outline
                    @click="recusarAcao(item)"
                  />
                  <!-- Raro: por último, sem pesar igual ao "Não". Só "Mandar agora" responde
                       à pergunta do cartão e ganha peso. -->
                  <Button
                    v-if="item.acao.descricao.conserto?.mesmo_assim"
                    data-mesmo-assim
                    :label="item.acao.descricao.conserto.mesmo_assim"
                    :disabled="item.acaoEstado === 'executando'"
                    :class="
                      item.acao.descricao.conserto.agora && daVez(item)
                        ? [
                            'min-h-12 bg-n-solid-1 -outline-offset-1',
                            larguraDoBotao(item),
                            botaoBaixo(item),
                          ]
                        : 'w-full min-h-11 underline underline-offset-4'
                    "
                    v-bind="
                      item.acao.descricao.conserto.agora && daVez(item)
                        ? { blue: true, outline: true }
                        : { slate: true, link: true }
                    "
                    @click="confirmarAcao(item)"
                  />
                </div>
              </div>

              <!-- Uma pergunta com várias partes ganha um botão por tela e um link por artigo
                   (#636). Com no máximo uma tela e um artigo, fica exatamente como antes — um
                   botão de cada, rótulo curto e fixo, que não estoura a largura do painel. Com
                   mais de um item numa lista, os botões de tela ficam soltos (o texto de cada um
                   já diz "Ir para", repetir isso num título de seção seria redundante — revisão
                   #637); só os links de artigo ganham título, porque "Ler: {título}" sozinho não
                   deixa óbvio que a lista inteira é "para ler depois". -->
              <div v-if="layoutMultiplo(item)" class="flex flex-col gap-3 ms-9">
                <div
                  v-if="telasValidas(item).length"
                  v-show="telasValidas(item).some(mostraTela)"
                  class="flex flex-wrap gap-3"
                >
                  <Button
                    v-for="(entrada, indice) in telasValidas(item)"
                    v-show="mostraTela(entrada)"
                    :key="chaveDaTela(entrada.nav)"
                    :label="
                      entrada.nav.botao ||
                      (entrada.nav.rotulo
                        ? $t('AUTONOMIA_GUIDE.GO_TO_SCREEN_NAMED', {
                            rotulo: entrada.nav.rotulo,
                          })
                        : $t('AUTONOMIA_GUIDE.GO_TO_SCREEN_NUMBERED', {
                            numero: indice + 1,
                          }))
                    "
                    icon="i-lucide-arrow-right"
                    trailing-icon
                    :color="corDaTela(entrada.nav, item)"
                    faded
                    class="max-w-full min-h-11 [&>span]:truncate"
                    @click="irParaATela(entrada.nav, item)"
                  />
                </div>
                <div
                  v-if="(item.artigos || []).length"
                  class="flex flex-col gap-1"
                >
                  <p class="mb-0 text-xs font-medium text-n-slate-11">
                    {{ $t('AUTONOMIA_GUIDE.READ_SECTION') }}
                  </p>
                  <Button
                    v-for="artigoItem in item.artigos"
                    :key="artigoItem.ref"
                    :label="
                      $t('AUTONOMIA_GUIDE.READ_ARTICLE_NAMED', {
                        titulo: artigoItem.titulo,
                      })
                    "
                    link
                    teal
                    justify="start"
                    class="max-w-full min-h-11 [&>span]:truncate"
                    @click="abrirArtigo(artigoItem)"
                  />
                </div>
              </div>
              <div
                v-else-if="
                  telasValidas(item).length || (item.artigos || []).length
                "
                class="flex flex-wrap gap-2 ms-9"
              >
                <!-- O rótulo vinha do título do fluxo, escrito para o manual
                     e longo demais para um painel estreito: ele estourava a
                     largura e levava a seta junto, deixando o botão com cara
                     de texto solto. Agora é frase curta e fixa, e o que
                     sobrar é cortado. #4083 — `botao` é o texto inteiro que o
                     servidor escreve quando a pessoa precisa conferir algo. -->
                <Button
                  v-if="telasValidas(item).length"
                  v-show="mostraTela(telasValidas(item)[0])"
                  :label="
                    telasValidas(item)[0].nav.botao ||
                    $t('AUTONOMIA_GUIDE.GO_TO_SCREEN')
                  "
                  icon="i-lucide-arrow-right"
                  trailing-icon
                  blue
                  faded
                  class="max-w-full min-h-11 [&>span]:truncate"
                  @click="irParaATela(telasValidas(item)[0].nav, item)"
                />
                <!-- Botão secundário, separado do de navegação: ele não leva
                     a lugar nenhum da conta, abre o artigo que a ferramenta
                     leu (#617). -->
                <Button
                  v-if="(item.artigos || []).length"
                  :label="$t('AUTONOMIA_GUIDE.READ_ARTICLE')"
                  icon="i-lucide-book-open"
                  trailing-icon
                  slate
                  faded
                  class="max-w-full min-h-11 [&>span]:truncate"
                  @click="abrirArtigo(item.artigos[0])"
                />
              </div>
            </div>
          </template>
          <div
            v-if="mostraRespostasRapidas"
            data-respostas-rapidas
            class="flex flex-wrap gap-2 ms-9"
          >
            <button
              v-for="resposta in respostasRapidas"
              :key="resposta.chave"
              type="button"
              :data-resposta="resposta.chave"
              class="inline-flex items-center px-4 text-[0.9375rem] font-medium rounded-xl min-h-11 ring-1 ring-inset ring-n-blue-6 bg-n-solid-1 text-n-blue-11 hover:bg-n-blue-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="
                resposta.pergunta
                  ? sendMessage(resposta.pergunta)
                  : emit('respostaRapida', resposta.chave)
              "
            >
              {{ resposta.rotulo }}
            </button>
          </div>
          <!-- #4083 — o que ele está fazendo e, no mesmo cartão, o texto surgindo. -->
          <GuideAoVivo
            v-if="ocupado && !transcrevendo"
            :andamento="andamento"
            @cresceu="acompanharResposta"
          />
          <GuideUserMessage
            v-for="item in naoEnviadas"
            :key="item.id"
            :item="item"
            destaque
            @reenviar="reenviar(item)"
          />
          <MicrofoneDesligado v-if="microfoneRecusado" no-meio />
        </div>
        <!-- #4086 — com a conversa por voz, o painel vazio é uma saudação e um exemplo. -->
        <div
          v-else-if="temVoz && !abrindoConversa"
          class="flex flex-col self-stretch flex-1 min-w-0"
        >
          <MicrofoneDesligado v-if="microfoneRecusado" />
          <OiDoGuia v-else />
        </div>
        <div
          v-else-if="!abrindoConversa"
          class="flex-1 flex flex-col gap-3 w-full"
        >
          <!-- #3184 — a primeira fala é do Guia: o que ele faz, num cartão dele. -->
          <div class="flex items-start gap-2 w-full" data-boas-vindas>
            <span
              class="grid place-content-center size-7 mt-3 shrink-0 rounded-lg bg-n-blue-3 text-n-blue-11"
              aria-hidden="true"
            >
              <span class="i-lucide-sparkles size-4" />
            </span>
            <div
              class="flex flex-col flex-1 gap-1 min-w-0 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3"
            >
              <h3 class="mb-0 text-base font-semibold text-n-slate-12">
                {{ $t('AUTONOMIA_GUIDE.WELCOME_TITLE') }}
              </h3>
              <p class="mb-0 text-base leading-relaxed text-n-slate-12">
                {{ introducao || $t('AUTONOMIA_GUIDE.KICK_OFF') }}
              </p>
            </div>
          </div>
          <div class="flex flex-col gap-2 ms-9">
            <p
              v-if="sugestoesDaTela.length"
              class="mb-0 text-sm font-medium text-n-slate-11"
            >
              {{ $t('AUTONOMIA_GUIDE.SUGGESTIONS_THIS_SCREEN') }}
            </p>
            <button
              v-for="(suggestion, i) in suggestions"
              :key="i"
              data-sugestao
              :disabled="ocupado || gravandoVoz"
              class="text-left text-[0.9375rem] font-medium text-n-blue-11 bg-n-solid-1 ring-1 ring-inset ring-n-blue-6 hover:bg-n-blue-2 rounded-xl px-4 py-2 min-h-11 transition-colors disabled:cursor-not-allowed disabled:opacity-60"
              @click="sendMessage(suggestion.pergunta)"
            >
              {{ suggestion.rotulo }}
            </button>
          </div>
          <MicrofoneDesligado v-if="microfoneRecusado" />
        </div>
      </div>

      <div
        v-show="!escreveNaBarra"
        data-campo-do-painel
        class="pb-3 border-t border-n-weak bg-n-solid-1"
        :class="temVoz ? 'px-4 pt-4' : 'px-4 pt-2'"
        @mousedown="segurarFoco"
        @focusin="campoComFoco = true"
        @focusout="campoComFoco = false"
      >
        <ConversarNoPainel v-if="temVoz" :discreto="cartaoAEspera" />
        <GuideEtiquetaTela
          :tela="telaAtual"
          :oculta="semTelaNaProxima"
          @remover="semTelaNaProxima = true"
        />
        <!-- Uma conta, um composer: trocar de conta descarta a gravação e o áudio que
             esperava a vez, que senão sairia na conta nova. -->
        <GuideComposer
          ref="composerRef"
          :key="accountId"
          class="mb-1 w-full"
          :is-busy="ocupado"
          :escreve-no-meio="podeEscreverNoMeio"
          :arquivos="pendentes"
          :on-enviar-voz="semGravar ? null : enviarVoz"
          :enviar-so-com-conteudo="semGravar"
          :placeholder="convidaAEscrever"
          :vagas="vagas"
          :recado="recado"
          :texto-ocupado="
            transcrevendo ? $t('AUTONOMIA_GUIDE.VOICE.TRANSCRIBING') : ''
          "
          @send="sendMessage"
          @sem-microfone="useAlert($t('AUTONOMIA_GUIDE.VOICE.NO_MIC'))"
          @gravacao-falhou="useAlert($t('AUTONOMIA_GUIDE.VOICE.RECORD_FAILED'))"
          @anexar="anexarArquivo"
          @subir-de-novo="subirDeNovo"
          @recado-lido="esquecerRecado"
          @gravando="gravandoVoz = $event"
          @falou="prenderTelaDaVoz"
          @limite-de-anexos="avisarLimiteDeAnexos"
          @remover="store.removeArquivo"
        />
      </div>
    </div>
  </div>
  <template v-else />
</template>
