<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useEventListener, useMediaQuery } from '@vueuse/core';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AutonomiaChannelsAPI from 'dashboard/api/autonomia/channels';
import { useConversaDeCriacao } from '../composables/useConversaDeCriacao';
import { useTesteDoAgente } from '../composables/useTesteDoAgente';
import { useCanaisOcupados } from '../composables/useCanaisOcupados';
import { useComecarAAtender } from '../composables/useComecarAAtender';
import { usePermissoesDaJornada } from '../composables/usePermissoesDaJornada';
import { useFase2 } from '../composables/useFase2';
import { useSalvarEquipe } from '../composables/useSalvarEquipe';
import { useAjudanteNaCriacao } from '../composables/useAjudanteNaCriacao';
import { useModeloDeRamo } from '../composables/useModeloDeRamo';
import { useSeguroDoCliente } from '../composables/useSeguroDoCliente';
import { FALTA } from '../utils/seguroDoCliente';
import {
  ATUACAO,
  ETAPA,
  PAPEL_AJUDANTE_NA_QUERY,
  PAPEL_AREA_NA_QUERY,
  atuacaoDaQuery,
  etapaDaQuery,
  exemploDoModelo,
  idDaQuery,
  modeloDaQuery,
  modeloDoTipo,
  papelDaQuery,
  caixasDaQuery,
  caixasNaQuery,
  perguntasDeTeste,
  perguntasDoAgente,
} from '../constants/criacao';
import { MODELO_DO_MEU_JEITO, MODELOS } from '../constants/modelos';
import {
  TIPO_DO_MODELO_DE_RAMO,
  ramoDaQuery,
} from '../constants/modelosDeRamo';
import {
  TRABALHANDO,
  canaisDoAgente,
  estadoDeAtendimento,
} from '../utils/estadoDoAgente';
import { caixasDaEquipe } from '../utils/ondeTrabalha';
import { fecharFrase, MAX_FOTO } from '../utils/pagina';
import {
  canalSugerido,
  horariosDasCaixas,
  temCanalParaEscolher,
  tipoDoCanalParaTexto,
} from '../utils/criacao';
import AgenteBotao from '../components/AgenteBotao.vue';
import AgenteConfirmacao from '../components/AgenteConfirmacao.vue';
import AgenteErro from '../components/AgenteErro.vue';
import AgenteGaveta from '../components/AgenteGaveta.vue';
import AgentesEtapas from '../components/AgentesEtapas.vue';
import CelularConversa from '../components/CelularConversa.vue';
import EtapaConte from '../components/criar/EtapaConte.vue';
import EtapaConfira from '../components/criar/EtapaConfira.vue';
import EtapaComece from '../components/criar/EtapaComece.vue';
import EtapaPronto from '../components/criar/EtapaPronto.vue';
import BaseDaCriacao from '../components/criar/BaseDaCriacao.vue';
import RamoJaSabe from '../components/criar/RamoJaSabe.vue';
import RamoNaConfira from '../components/criar/RamoNaConfira.vue';
import OpcaoDoSeguro from '../components/seguro/OpcaoDoSeguro.vue';
import FaltaUmPasso from '../components/seguro/FaltaUmPasso.vue';
import ConviteQuemRecebe from '../components/passagem/ConviteQuemRecebe.vue';
import GavetaQuemRecebe from '../components/passagem/GavetaQuemRecebe.vue';
import { usePassagemDoAgente } from '../composables/usePassagemDoAgente';
import EquipeCanais from '../components/onde/EquipeCanais.vue';
import ResumoOndeTrabalha from '../components/onde/ResumoOndeTrabalha.vue';
import AjudanteNaCriacao from '../components/onde/AjudanteNaCriacao.vue';
import { chaveDoTexto } from '../vitrine/catalogo';
import VitrineJaVem from '../vitrine/components/VitrineJaVem.vue';
import { useProntasDoConstrutor } from '../vitrine/useProntasDoConstrutor';

// #1181 PR2 — criar agente: Conte · Confira · Comece · Pronto (protótipo T03–T06), atrás da flag
// autonomia_agents_journey (o seletor da rota decide). A etapa vem da query (`?etapa=`), e só vale
// quando já dá para estar nela: sem a conversa fechada fica em Conte; Pronto só com o agente
// atendendo. #1504 — o teste é opcional: Comece só exige a conversa fechada (e um canal).
// - Computador: uma tela só. A conversa fica à esquerda e o celular à direita, que vira teste
//   quando a conversa fecha. Comece é a folha à direita.
// - Celular: uma etapa por tela, sem troca automática. Quando a conversa fecha, a barra embaixo
//   vira "Ver como {nome} responde". O CTA fica fixo embaixo, com 56 px.
// Modelo novo: a conversa abre ao montar (a IA fala primeiro). Assim que o rascunho existe, a query
// troca `?modelo=` por `?agente=`: F5 continua o mesmo rascunho em vez de criar outro (o modelo,
// daí em diante, vem do agent_type do rascunho).
// #1494 — Copiloto da equipe (`?atuacao=interno`): a conversa abre com actuation internal. Sem
// exemplo de cliente nem ideias de loja; o teste usa perguntas da equipe e o Comece só liga o agente,
// sem canal. Antes do rascunho existir, a atuação vem da query; depois, do próprio agente.
// #1503 — "Base de conhecimento de {nome}" só no Conte: no computador, na coluna da direita abaixo do
// exemplo; no celular, um botão "Base" ao lado de "Ver exemplo" abre a mesma caixa numa gaveta. A
// lista é a do clipe da conversa (conversa.base). Vale para o agente externo e para o copiloto.
// #1504 — "Fazer ajustes avançados" (no Confira) deixa o agente parado (status paused), sem ligar
// caixa nenhuma, e abre a página dele; vale para os dois tipos. Terminar depois é o "Voltar" do topo.
// #1543 — vinda da página "Criar agente" (mesma rota, a criação toma o lugar dela): o foco vai ao
// título da criação, para teclado e leitor de tela saberem que a tela mudou.
// #1433 (tema 13) — agente da equipe (`?papel=area`, só com a Fase 2), como no protótipo aprovado:
// ANTES da conversa, em página inteira, "Em quais canais…" (só os que têm principal atendendo; os
// outros bloqueados com o motivo) e "Confira como fica". A escolha vai para a URL (`?caixas=`, junto
// de `?papel=` e depois de `?agente=`): F5 não pergunta de novo. Depois, a conversa de sempre, com
// "Onde {nome} trabalha" no topo ("Alterar" volta aos passos). "Começar a trabalhar" grava os vínculos
// de área, que já ligam o agente, sem perguntar canal de novo. Pronto mostra "Onde {nome} trabalha".
// Tema 14 (#1434) — "Ajuda outros agentes" (`?papel=ajudante`, só com a Fase 2), no mesmo molde: antes da
// conversa, "Quem {nome} vai ajudar?" e "Quando chamar {nome}?" (useAjudanteNaCriacao). A conversa abre
// com `papel: 'ajudante'`; "Começar a ajudar" grava o vínculo e liga o agente, sem canal.
// #2881 — agente pronto por ramo de seguro (`?ramo=<chave>`, da fileira "Prontos para o seu ramo"): é um agente de
// vendas com o modelo do ramo por cima (useModeloDeRamo). A tela faz a primeira pergunta (o nome da corretora) e a
// conversa abre no servidor com a resposta, levando `modelo`; o Construtor só pergunta mais uma coisa (as seguradoras).
// No Confira, no lugar do "Já vem com estas ferramentas", entra o que o agente já traz (perguntas, documentos e
// ferramentas, que o dono pode mudar), e o teste usa as perguntas do ramo. Depois do rascunho a query fica só com
// `?agente=`: o bloco do ramo vem do `modelo_pronto` da conversa (ou do próprio rascunho, quando ele é reaberto sem
// conversa), não da URL.
const props = defineProps({
  focarTitulo: { type: Boolean, default: false },
});

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t } = useI18n();

// Chaves estáticas: o gate do e-mail não aceita chave de tradução montada em tempo de execução.
const NOME_DO_CANAL = {
  WHATSAPP: () => t('AGENTS.JORNADA.CRIAR.CANAL.WHATSAPP'),
  INSTAGRAM: () => t('AGENTS.JORNADA.CRIAR.CANAL.INSTAGRAM'),
  SITE: () => t('AGENTS.JORNADA.CRIAR.CANAL.SITE'),
  EMAIL: () => t('AGENTS.JORNADA.CRIAR.CANAL.EMAIL'),
  FACEBOOK: () => t('AGENTS.JORNADA.CRIAR.CANAL.FACEBOOK'),
  TELEGRAM: () => t('AGENTS.JORNADA.CRIAR.CANAL.TELEGRAM'),
};
const CONVERSA_DO_MODELO = {
  SUPPORT: () => ({
    cliente: t('AGENTS.JORNADA.MODELOS.SUPPORT.CLIENTE'),
    agente: t('AGENTS.JORNADA.MODELOS.SUPPORT.AGENTE'),
  }),
  SDR: () => ({
    cliente: t('AGENTS.JORNADA.MODELOS.SDR.CLIENTE'),
    agente: t('AGENTS.JORNADA.MODELOS.SDR.AGENTE'),
  }),
  RECEPTION: () => ({
    cliente: t('AGENTS.JORNADA.MODELOS.RECEPTION.CLIENTE'),
    agente: t('AGENTS.JORNADA.MODELOS.RECEPTION.AGENTE'),
  }),
};

const celular = useMediaQuery('(max-width: 767px)');

const ramoPedido = ramoDaQuery(route.query);
const modeloPedido = ramoPedido
  ? TIPO_DO_MODELO_DE_RAMO
  : modeloDaQuery(route.query);
const idInicial = idDaQuery(route.query);
const atuacaoPedida = atuacaoDaQuery(route.query);

// O papel é lido ao abrir a conversa: a Fase 2 da conta pode chegar à store depois do setup.
let ajudanteNaCriacao = null;
const conversa = useConversaDeCriacao({
  modelo: modeloPedido,
  atuacao: atuacaoPedida,
  papel: () =>
    ajudanteNaCriacao?.ajudante.value ? PAPEL_AJUDANTE_NA_QUERY : null,
  ramo: ramoPedido,
});
const fase2 = useFase2();
// O rascunho ainda está sendo escrito pelo Construtor: só o id; quem diz "incompleto" é o 422.
// #1427 — na Fase 2 o servidor confere a foto (FotoConferida); a de mais de 5 MB nem sai do navegador. Fora dela, como
// na main. Lido a cada envio: a Fase 2 da conta pode chegar à store depois do setup.
const teste = useTesteDoAgente(
  computed(() => ({ id: conversa.agenteId.value })),
  {
    textoSoFoto: t('AGENTS.JORNADA.CRIAR.CONFIRA.FOTO'),
    tetoDaFoto: () => (fase2.value ? MAX_FOTO : 0),
  }
);
// O copiloto não tem canal: as caixas só são lidas para quem atende clientes (#1494).
const ocupacao = useCanaisOcupados({ aoMontar: false });
const {
  comecar: comecarAAtender,
  comecando,
  erro: erroDeComecar,
} = useComecarAAtender();
const { podeConectarCanal } = usePermissoesDaJornada();
const podeGerenciar = useCanManage('autonomia_manage');

const registros = useMapGetter('autonomiaAgents/getRecords');
const caixas = useMapGetter('inboxes/getInboxes');
const contaId = useMapGetter('getCurrentAccountId');
const contaDaStore = useMapGetter('accounts/getAccount');
// #2490: o canal que o dono pediu na conversa com o Construtor.
const estadoDaConversa = useMapGetter('autonomiaBuildThreads/getThreadState');

const abrindo = ref(Boolean(idInicial));
const falhouAoAbrir = ref(false);
const elegiveis = ref(null);
const resultado = ref(null);
const exemploAberto = ref(false);
const baseAberta = ref(false);
const internoComecando = ref(false);
const abrindoAjustes = ref(false);
const confirmarSaida = ref(null);
const titulo = ref(null);
const etapaConte = ref(null);
// O campo da conversa é da página: sobrevive à troca de tela no celular, recebe o rascunho de
// "Respondeu errado?" e o texto que não entrou (409).
const rascunhoDaConversa = ref('');

const agente = computed(
  () =>
    (registros.value || []).find(item => item.id === conversa.agenteId.value) ||
    conversa.agenteGerado.value ||
    null
);
const ramo = useModeloDeRamo({ pedido: ramoPedido, conversa, agente });
// #4066 — "Responder sobre o seguro do cliente": nasce desligada, e o teste recomeça quando ela muda.
const doSeguro = useSeguroDoCliente(agente, {
  aoMudar: () => {
    if (!teste.vazio.value) teste.marcarAtualizado();
  },
});
const respondeSobreSeguro = computed(
  () => doSeguro.seguro.value?.ligado === true
);
// O passo que falta, no Pronto. O canal ficou de fora por escolha da pessoa no Comece (a folha avisou).
const passoNoPronto = computed(() =>
  [FALTA.SEGUROS, FALTA.CONECTAR, FALTA.RECONECTAR].includes(
    doSeguro.falta.value
  ) && doSeguro.podeResolver.value
    ? doSeguro.falta.value
    : ''
);
// O rascunho nasce com o nome provisório do backend (Builder::NOME_PROVISORIO: 'Novo agente'). #3547: o
// Construtor grava nele o nome que o dono deu assim que o ouve, e a página relê o agente a cada turno.
// Com o provisório, a tela fala "do agente" (comparação exata, sem regex).
const NOME_DO_RASCUNHO = 'Novo agente';
const nomeProvisorio = valor =>
  [
    undefined,
    null,
    '',
    NOME_DO_RASCUNHO,
    t('AGENTS.JORNADA.COMUM.NOVO_AGENTE'),
  ].includes(valor);
const nomeDado = computed(() =>
  nomeProvisorio(agente.value?.name) ? '' : agente.value.name
);
const nome = computed(
  () => nomeDado.value || t('AGENTS.JORNADA.COMUM.NOVO_AGENTE')
);
const semNome = computed(() => !nomeDado.value);
// #4229 — no Pronto, quem recebe quando ele não souber. Um convite por vez: este se resolve ali; depois vem o passo do
// seguro. Quem não pode escolher vê primeiro o passo que pode dar.
const passagem = usePassagemDoAgente(conversa.agenteId, {
  nome,
  focar: 'pronto-titulo',
});
const conviteNoPronto = computed(
  () =>
    passagem.convida.value &&
    (passagem.podeEscolher.value || !passoNoPronto.value)
);
const modelo = computed(() =>
  modeloDoTipo(agente.value?.agent_type, modeloPedido)
);
const empresa = computed(() => contaDaStore.value?.(contaId.value)?.name || '');
const irPara = (proxima, { empilhar = false } = {}) => {
  const query = { ...route.query, etapa: proxima };
  return empilhar ? router.push({ query }) : router.replace({ query });
};

const irParaLista = () => router.push({ name: 'autonomia_agents_index' });

const voltarParaLista = () => {
  if (!conversa.agenteId.value) {
    irParaLista();
    return;
  }
  confirmarSaida.value?.abrir();
};

ajudanteNaCriacao = useAjudanteNaCriacao({
  agente,
  nome,
  fase2,
  conversa,
  idInicial,
  voltarParaLista,
  aoComecar: principais => {
    resultado.value = {
      canal: '',
      quando: 'always',
      saiu: '',
      ajuda: principais,
    };
    irPara(ETAPA.PRONTO);
  },
});
const ajudante = computed(() => ajudanteNaCriacao.ajudante.value);
const escolhendoAjuda = ajudanteNaCriacao.escolhendo;
const interno = computed(() =>
  agente.value
    ? agente.value.actuation === ATUACAO.INTERNA
    : atuacaoPedida === ATUACAO.INTERNA || ajudante.value
);
const atendendo = computed(
  // #1366: a mesma regra da lista: ativo, ligado e com onde trabalhar (#1433: ou na equipe).
  () => TRABALHANDO.includes(estadoDeAtendimento(agente.value))
);
const equipe = computed(
  () =>
    fase2.value &&
    !interno.value &&
    papelDaQuery(route.query) === PAPEL_AREA_NA_QUERY
);
const salvarEquipe = useSalvarEquipe();
const caixasDaEquipeNaQuery = computed(() => caixasDaQuery(route.query));
// Os passos do começo: agente da equipe que ainda não escolheu os canais (ou pediu "Alterar").
const escolhendoCanais = ref(
  equipe.value && !caixasDaQuery(route.query).length
);
// A conta (e a Fase 2) pode chegar à store depois de a página montar: os passos abrem quando ela chega.
watch(equipe, ligada => {
  if (ligada && !caixasDaQuery(route.query).length) {
    escolhendoCanais.value = true;
  }
});
const canaisDaEquipe = computed(() =>
  caixasDaEquipeNaQuery.value
    .map(id => ocupacao.canais.value.find(canal => canal.inbox_id === id))
    .filter(Boolean)
);

// Onde atender: a leitura L2 (com quem ocupa cada caixa). Se ela falhar, as caixas livres que o
// canal do agente já devolve (sem mostrar as ocupadas).
const semLeitura = computed(() => ocupacao.estado.value === 'erro');
const canais = computed(() =>
  semLeitura.value ? elegiveis.value || [] : ocupacao.canais.value
);
const horarios = computed(() =>
  horariosDasCaixas(canais.value, caixas.value, t)
);
// A conversa na tela traz a leitura mais nova; um rascunho reaberto (sem a thread) lê a que ficou no agente.
const canalPedido = computed(
  () =>
    estadoDaConversa.value?.canal_pedido ||
    agente.value?.config?.canal_pedido ||
    null
);
// #2858 F3: as ferramentas prontas que o Construtor escolheu (lista vazia = nenhuma combina). Mesma leitura do canal.
// #2881: com modelo de ramo, as ferramentas e a frase "Use quando" de cada uma são as do modelo. As que o dono tirou
// do "Já vem com" (`tiradas`, do servidor) viram "Agora não" no "Começar"; as que nunca entraram, não.
const chavesDe = itens => itens.map(item => item.fonte);
const prontas = useProntasDoConstrutor({
  agenteId: computed(() => conversa.agenteId.value),
  sugeridas: computed(() =>
    ramo.modelo.value
      ? chavesDe(ramo.ferramentas.value)
      : (estadoDaConversa.value?.ferramentas_sugeridas ??
        agente.value?.config?.ferramentas_sugeridas ??
        [])
  ),
  tambem: computed(() =>
    ramo.modelo.value
      ? chavesDe(ramo.tambem.value)
      : (estadoDaConversa.value?.ferramentas_tambem ??
        agente.value?.config?.ferramentas_tambem ??
        [])
  ),
  frases: ramo.frases,
  ficaramFora: ramo.tiradas,
});
const sugerido = computed(() =>
  canalSugerido(
    canais.value,
    conversa.agenteId.value,
    canalPedido.value,
    respondeSobreSeguro.value
      ? doSeguro.seguro.value.canais.map(({ id }) => id)
      : []
  )
);

const carregarElegiveis = async id => {
  try {
    const { data } = await AutonomiaChannelsAPI.get(id);
    elegiveis.value = (data?.eligible_inboxes || []).map(caixa => ({
      inbox_id: caixa.id,
      name: caixa.name,
      channel_type: caixa.channel_type,
      occupied_by: null,
    }));
  } catch {
    elegiveis.value = [];
  }
};

watch(
  () => [semLeitura.value, conversa.agenteId.value],
  ([semL2, id]) => {
    if (semL2 && id && elegiveis.value === null) carregarElegiveis(id);
  }
);

const rotuloComecar = computed(() => {
  if (ajudante.value) {
    return ajudanteNaCriacao.bloqueado.value
      ? ''
      : t('AGENTS.JORNADA.AJUDANTE.COMECAR');
  }
  if (interno.value) return t('AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_COPILOTO');
  if (equipe.value) return t('AGENTS.JORNADA.EQUIPE.COMECAR');
  if (ocupacao.estado.value === 'carregando') {
    return t('AGENTS.JORNADA.CRIAR.COMECE.COMECAR');
  }
  // #2489 (5b): sem uma única caixa certa, a pessoa escolhe no Comece; sem caixa nenhuma, a Confira
  // mostra o aviso de conectar um canal.
  if (!sugerido.value) {
    return temCanalParaEscolher(canais.value, conversa.agenteId.value)
      ? t('AGENTS.JORNADA.CRIAR.CONFIRA.ESCOLHER_CANAL')
      : '';
  }
  const tipo = tipoDoCanalParaTexto(sugerido.value);
  const canal = tipo.chave ? NOME_DO_CANAL[tipo.chave]() : tipo.nome;
  return t('AGENTS.JORNADA.CRIAR.CONFIRA.COMECAR_NO', { canal });
});

// Tema 14: o texto embaixo de Começar e a espera do botão, por tipo de agente.
const textoComecar = computed(() => {
  if (ajudante.value) {
    return t('AGENTS.JORNADA.AJUDANTE.COMECAR_TEXTO', { nome: nome.value });
  }
  return equipe.value
    ? t('AGENTS.JORNADA.EQUIPE.COMECAR_TEXTO', { nome: nome.value })
    : '';
});
const carregandoComecar = computed(() => {
  if (ajudante.value) {
    return (
      ajudanteNaCriacao.salvando.value || ajudanteNaCriacao.comecando.value
    );
  }
  if (equipe.value) return salvarEquipe.salvando.value;
  return !interno.value && ocupacao.estado.value === 'carregando';
});
const tituloDaConfiraNoCelular = computed(() => {
  if (ajudante.value) return t('AGENTS.JORNADA.CRIAR.CONFIRA.TITULO_AJUDANTE');
  return interno.value
    ? t('AGENTS.JORNADA.CRIAR.CONFIRA.TITULO_COPILOTO')
    : t('AGENTS.JORNADA.CRIAR.CONFIRA.TITULO');
});

const etapaPedida = computed(() => etapaDaQuery(route.query));
const etapa = computed(() => {
  const pedida = etapaPedida.value;
  if (resultado.value) return ETAPA.PRONTO;
  if (pedida === ETAPA.PRONTO && atendendo.value) return ETAPA.PRONTO;
  if (!conversa.fechada.value) return ETAPA.CONTE;
  if (pedida === ETAPA.CONTE && celular.value) return ETAPA.CONTE;
  // O agente da equipe não tem Comece: os canais foram escolhidos no começo.
  if (
    pedida === ETAPA.COMECE &&
    !interno.value &&
    !equipe.value &&
    canais.value.length
  ) {
    return ETAPA.COMECE;
  }
  return ETAPA.CONFIRA;
});
const numeroDaEtapa = computed(
  () =>
    ({
      [ETAPA.CONTE]: conversa.fechada.value && !celular.value ? 2 : 1,
      [ETAPA.CONFIRA]: 2,
      [ETAPA.COMECE]: 3,
      [ETAPA.PRONTO]: 4,
    })[etapa.value]
);
const tituloDaPagina = computed(() => {
  if (celular.value && etapa.value === ETAPA.CONFIRA) {
    return tituloDaConfiraNoCelular.value;
  }
  return ramo.ativo.value
    ? t('AGENTS.JORNADA.RAMOS.CRIAR.TITULO', { ramo: ramo.ramo.value })
    : t('AGENTS.JORNADA.CRIAR.TITULO');
});
// #2881: com modelo de ramo, o teste usa as perguntas prontas do ramo. #4066: com a opção do seguro na tela, uma só, para
// o campo de escrever caber: a dela, com ela ligada (perguntada, sai), ou a primeira das de sempre.
const perguntaDoSeguro = computed(() =>
  t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.PERGUNTA')
);
const umaSoComAOpcao = perguntas =>
  doSeguro.seguro.value ? perguntas.slice(0, 1) : perguntas;
const perguntasProntasDoTeste = computed(() => {
  if (respondeSobreSeguro.value) {
    const feita = teste.mensagens.value.some(
      mensagem => mensagem.texto === perguntaDoSeguro.value
    );
    return feita ? [] : [perguntaDoSeguro.value];
  }
  return umaSoComAOpcao(
    ramo.perguntasDeTeste.value.length
      ? ramo.perguntasDeTeste.value
      : perguntasDoAgente(agente.value, ajudante.value)
  );
});
const perguntasDoModelo = computed(() =>
  respondeSobreSeguro.value
    ? []
    : umaSoComAOpcao(
        perguntasDeTeste(modelo.value, interno.value, ajudante.value)
      )
);

// Computador: ao fechar a conversa, a URL acompanha (Confira) sem trocar de tela.
watch(
  () => conversa.fechada.value,
  fechou => {
    if (fechou && !celular.value && etapaPedida.value === ETAPA.CONTE) {
      irPara(ETAPA.CONFIRA);
    }
  }
);

// Rascunho criado: a query passa a apontar para ele (F5 continua o mesmo).
watch(
  () => conversa.agenteId.value,
  id => {
    if (!id || String(route.query.agente) === String(id)) return;
    const {
      modelo: _modelo,
      type: _type,
      atuacao: _atuacao,
      ramo: _ramo,
      ...resto
    } = route.query;
    router.replace({ query: { ...resto, agente: String(id) } });
  }
);

// O Construtor mudou o agente depois de um teste: as respostas antigas já não valem.
watch(
  () => conversa.atualizacoes.value,
  () => teste.marcarAtualizado()
);

// #3547: o Construtor grava no rascunho o nome que o dono deu assim que o ouve. Ao fim de cada turno da
// entrevista, relê o agente (a lista da loja) para a tela mostrar esse nome antes do fechamento. O turno que fecha
// fica de fora: o status chega `ready` antes de a fase virar `reviewing`, e o fechamento já relê o agente.
const faseDaConversa = useMapGetter('autonomiaBuildThreads/getPhase');
watch(conversa.pensando, (agora, antes) => {
  if (
    agora ||
    !antes ||
    conversa.fechada.value ||
    faseDaConversa.value === 'reviewing' ||
    !conversa.agenteId.value
  ) {
    return;
  }
  store
    .dispatch('autonomiaAgents/show', conversa.agenteId.value)
    .catch(() => null);
});

// Tela nova leva o foco ao título, para teclado e leitor de tela acompanharem: Pronto sempre; no
// celular, cada etapa (é outra tela). No computador, Conte e Confira são a mesma tela e o foco fica
// onde a pessoa estava (no campo); Comece é a folha, que cuida do próprio foco.
watch(etapa, async nova => {
  await nextTick();
  if (nova === ETAPA.PRONTO) {
    passagem.carregar();
    document.getElementById('pronto-titulo')?.focus();
  } else if (celular.value && nova !== ETAPA.COMECE) {
    titulo.value?.focus();
  }
});

const exemplo = computed(() => {
  if (ramo.exemplo.value) return ramo.exemplo.value;
  const chave = exemploDoModelo(modelo.value);
  const hora = (MODELOS.find(item => item.i18n === chave) || {}).horario;
  const falas = CONVERSA_DO_MODELO[chave]();
  return [
    { de: 'cliente', texto: falas.cliente, hora },
    { de: 'agente', texto: falas.agente, hora },
  ];
});
const tituloDoExemplo = computed(() => {
  if (ajudante.value) return t('AGENTS.JORNADA.CRIAR.EXEMPLO.TITULO_AJUDANTE');
  return interno.value
    ? t('AGENTS.JORNADA.CRIAR.EXEMPLO.TITULO_COPILOTO')
    : t('AGENTS.JORNADA.CRIAR.EXEMPLO.TITULO');
});
const legendaDoExemplo = computed(() =>
  semNome.value
    ? t('AGENTS.JORNADA.CRIAR.EXEMPLO.LEGENDA_SEM_NOME')
    : t('AGENTS.JORNADA.CRIAR.EXEMPLO.LEGENDA', { nome: nome.value })
);
// O exemplo do agente que não fala com cliente é uma frase, não um celular.
const exemploInterno = computed(() => {
  if (ajudante.value && semNome.value) {
    return t('AGENTS.JORNADA.CRIAR.EXEMPLO.AJUDANTE_SEM_NOME');
  }
  return ajudante.value
    ? t('AGENTS.JORNADA.CRIAR.EXEMPLO.AJUDANTE', { nome: nome.value })
    : t('AGENTS.JORNADA.CRIAR.EXEMPLO.COPILOTO', { nome: nome.value });
});
// #2881: no agente de ramo, as ideias e o exemplo do campo são os da pergunta da vez (useModeloDeRamo).
const ideias = computed(() =>
  !idInicial && ramo.ativo.value ? ramo.ideias.value : []
);
// #3547: fora do ramo, as respostas prontas que o Construtor escreveu com a pergunta da vez (nunca botões fixos).
const opcoes = computed(() =>
  ramo.ativo.value ? [] : estadoDaConversa.value?.opcoes_de_resposta || []
);
const exemploDoCampo = computed(() => {
  if (idInicial) return '';
  if (ramo.ativo.value) return ramo.exemploDoCampo.value;
  if (ajudante.value) return t('AGENTS.JORNADA.CRIAR.CONTE.EXEMPLO_AJUDANTE');
  if (interno.value) return t('AGENTS.JORNADA.CRIAR.CONTE.EXEMPLO_COPILOTO');
  return modelo.value === MODELO_DO_MEU_JEITO
    ? t('AGENTS.JORNADA.CRIAR.CONTE.EXEMPLO_DO_MEU_JEITO')
    : '';
});

const propsDaBase = computed(() => ({
  nome: nome.value,
  semNome: semNome.value,
  itens: conversa.base.value,
  estadoDoMaterial: conversa.estadoDoMaterial,
  podeGerenciar: podeGerenciar.value,
  erroAoLer: conversa.erroDaBase.value,
  falhaAoTirar: conversa.falhaAoTirar.value,
  fonteDoMaterial: conversa.fonteDoMaterial,
}));
// #3532 — o nome nos textos do material: "o agente" enquanto o rascunho não tem nome.
const nomeNosMateriais = computed(() =>
  semNome.value ? t('AGENTS.JORNADA.PAGINA.SABE.MOTIVO.O_AGENTE') : nome.value
);
// "Contar na conversa" na caixa da base: fecha a gaveta (no celular) e põe o cursor no campo da conversa.
const contarNaConversa = async () => {
  baseAberta.value = false;
  await nextTick();
  etapaConte.value?.focar();
};
const tituloDaBase = computed(() =>
  semNome.value
    ? t('AGENTS.JORNADA.CRIAR.BASE.TITULO_SEM_NOME')
    : t('AGENTS.JORNADA.CRIAR.BASE.TITULO', { nome: nome.value })
);

// A caixa some no Confira (no celular, a gaveta fecha junto com a etapa).
watch(etapa, nova => {
  if (nova !== ETAPA.CONTE) baseAberta.value = false;
});

const linkConectarCanal = computed(
  () => router.resolve({ name: 'settings_inbox_new' }).href
);

const sairDeixandoRascunho = () => {
  const ficou = Boolean(conversa.agenteId.value);
  const nomeAoSair = nome.value;
  irParaLista();
  if (ficou) {
    useAlert(t('AGENTS.JORNADA.CRIAR.SAIR.FEITO', { nome: nomeAoSair }));
  }
};

const perguntarNoTeste = ({ texto, anexos }) =>
  teste.enviar(texto, anexos || []);

// O campo já foi limpo; se o turno não entrou, o texto volta (a não ser que já tenham escrito outro).
const enviarNaConversa = async carga => {
  const entrou = await conversa.enviar(carga);
  if (!entrou && !rascunhoDaConversa.value) {
    rascunhoDaConversa.value = carga.texto;
  }
};

// Pergunta e resposta vão para o campo da conversa (como em Mudar conversando); a pessoa completa o
// porquê e manda.
const respondeuErrado = async () => {
  const errada = teste.ultima.value;
  if (!errada) return;
  rascunhoDaConversa.value = t(
    'AGENTS.JORNADA.CRIAR.CONFIRA.RESPONDEU_ERRADO_RASCUNHO',
    {
      pergunta: fecharFrase(errada.pergunta),
      nome: nome.value,
      resposta: fecharFrase(errada.resposta),
    }
  );
  if (celular.value) {
    irPara(ETAPA.CONTE, { empilhar: true });
    return;
  }
  await nextTick();
  etapaConte.value?.focar();
};

const ativarInterno = async () => {
  if (internoComecando.value) return;
  internoComecando.value = true;
  try {
    await store.dispatch('autonomiaAgents/update', {
      id: agente.value.id,
      enabled: true,
      status: 'active',
    });
    resultado.value = { canal: '', quando: 'always', saiu: '' };
    irPara(ETAPA.PRONTO);
  } catch {
    useAlert(
      t('AGENTS.JORNADA.CRIAR.COMECE.ERRO_INTERNO', { nome: nome.value })
    );
  } finally {
    internoComecando.value = false;
  }
};

// #1433: "Começar a trabalhar" do agente da equipe — relê onde ele já está (uma tentativa anterior
// pode ter entrado em parte) e grava: entra nas escolhidas (idempotente no servidor, e já liga o
// agente) e sai das que a tela não mostra mais. Recusado (ex.: o principal parou), a explicação do
// servidor aparece no topo com "Escolher os canais de novo". Sem caixas escolhidas, volta aos passos:
// nunca abre o Pronto sem vínculo.
const comecarNaEquipe = async () => {
  const id = conversa.agenteId.value;
  const escolhidas = caixasDaEquipeNaQuery.value;
  if (!escolhidas.length) {
    escolhendoCanais.value = true;
    return;
  }
  await ocupacao.carregar();
  const atuais = caixasDaEquipe(id, ocupacao.canais.value).map(
    canal => canal.inbox_id
  );
  const equipeEscolhida = canaisDaEquipe.value;
  const feito = await salvarEquipe.salvar({
    agenteId: id,
    nome: nome.value,
    entram: escolhidas,
    saem: atuais.filter(inboxId => !escolhidas.includes(inboxId)),
  });
  if (!feito) {
    ocupacao.carregar();
    return;
  }
  resultado.value = {
    canal: '',
    quando: 'always',
    saiu: '',
    equipe: equipeEscolhida,
  };
  irPara(ETAPA.PRONTO);
  ocupacao.carregar();
  try {
    await store.dispatch('autonomiaAgents/show', id);
  } catch {
    // O vínculo já foi gravado; a lista relê o agente ao abrir.
  }
};

// As que ficaram no "Já vem com" entram antes de o agente começar; a que falhar é avisada e a pessoa inclui depois
// pela gaveta de ferramentas.
// #2881: enquanto uma lista do ramo ainda está sendo gravada, o "Começar" espera. Sem isso a ferramenta entraria com
// a frase "Use quando" de antes, e o que o dono acabou de tirar não viraria "Agora não".
const gravandoListas = computed(() =>
  Object.values(ramo.gravando.value).some(Boolean)
);
const incluindoProntas = ref(false);
const incluirProntas = async () => {
  incluindoProntas.value = true;
  const falharam = await prontas.incluirTodas().finally(() => {
    incluindoProntas.value = false;
  });
  if (!falharam.length) return;
  useAlert(
    t('AGENTS.VITRINE.JA_VEM.FALHOU', {
      ferramentas: falharam
        .map(id => t(`AGENTS.VITRINE.FERRAMENTAS.${chaveDoTexto(id)}.NOME`))
        .join(', '),
    })
  );
};

// "Ver mais ferramentas": a vitrine já com este agente escolhido, numa aba nova, para a Confira continuar onde está.
const linkDaVitrine = computed(
  () =>
    router.resolve({
      name: 'autonomia_agents_vitrine',
      query: { agente: conversa.agenteId.value },
    }).href
);
const verMaisFerramentas = () =>
  window.open(linkDaVitrine.value, '_blank', 'noopener');

const abrirComece = async () => {
  // Um clique só: o segundo, enquanto as ferramentas entram, não começa de novo.
  if (incluindoProntas.value) return;
  await incluirProntas();
  if (ajudante.value) {
    ajudanteNaCriacao.comecar();
    return;
  }
  if (interno.value) {
    ativarInterno();
    return;
  }
  if (equipe.value) {
    comecarNaEquipe();
    return;
  }
  erroDeComecar.value = null;
  // Outra aba pode ter ocupado ou liberado uma caixa desde a última leitura.
  ocupacao.carregar();
  irPara(ETAPA.COMECE);
};

// De volta à janela (ex.: conectou um canal na outra aba): relê as caixas quando elas importam.
useEventListener(window, 'focus', () => {
  if (conversa.fechada.value && !interno.value) ocupacao.carregar();
});

const fecharComece = () => {
  if (comecando.value) return;
  irPara(ETAPA.CONFIRA);
};

const comecarNoCanal = async ({ inboxId, quando, troca }) => {
  const canal = canais.value.find(item => item.inbox_id === inboxId);
  const feito = await comecarAAtender({
    agente: agente.value,
    inboxId,
    troca,
    janela: quando,
  });
  if (!feito.ok) {
    ocupacao.carregar();
    return;
  }
  resultado.value = {
    canal: canal?.name || '',
    quando,
    saiu: troca?.nome || '',
  };
  irPara(ETAPA.PRONTO);
};

// Parado (não rascunho) e sem canal: a página do agente abre com o interruptor desligado e a lista
// mostra "Parado". Nenhuma caixa é ligada aqui. Se não salvar, a pessoa continua no Confira.
const fazerAjustesAvancados = async () => {
  if (abrindoAjustes.value) return;
  const id = agente.value?.id;
  if (!id) {
    useAlert(
      t('AGENTS.JORNADA.CRIAR.CONFIRA.AJUSTES_ERRO', { nome: nome.value })
    );
    return;
  }
  abrindoAjustes.value = true;
  try {
    await store.dispatch('autonomiaAgents/update', {
      id,
      enabled: false,
      status: 'paused',
    });
    router.push({ name: 'autonomia_agent_panel', params: { agentId: id } });
  } catch {
    useAlert(
      t('AGENTS.JORNADA.CRIAR.CONFIRA.AJUSTES_ERRO', { nome: nome.value })
    );
  } finally {
    abrindoAjustes.value = false;
  }
};

const verAgente = () =>
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: conversa.agenteId.value },
  });

// Pronto depois de F5: o canal vem da L2 e o "quando" do agente.
const pronto = computed(() => {
  if (resultado.value) return resultado.value;
  const meu = canaisDoAgente(conversa.agenteId.value, ocupacao.canais.value)[0];
  return {
    canal: meu?.name || '',
    quando: agente.value?.config?.response_window || 'always',
    saiu: '',
    equipe: caixasDaEquipe(conversa.agenteId.value, ocupacao.canais.value),
    ajuda: agente.value?.ajuda || [],
  };
});

const abrirAgenteExistente = async () => {
  abrindo.value = true;
  falhouAoAbrir.value = false;
  try {
    const dados = await store.dispatch('autonomiaAgents/show', idInicial);
    if (dados?.actuation !== ATUACAO.INTERNA) ocupacao.carregar();
    const ativo = dados?.status === 'active' && dados?.enabled === true;
    // #1433: agente da equipe que já entrou em parte das caixas (gravação interrompida) fica ligado; a
    // criação continua no Confira para terminar, em vez de pular para a página dele.
    const equipeIncompleta =
      equipe.value && caixasDaEquipeNaQuery.value.length > 0;
    if (ativo && etapaPedida.value !== ETAPA.PRONTO && !equipeIncompleta) {
      router.replace({
        name: 'autonomia_agent_panel',
        params: { agentId: idInicial },
      });
      return;
    }
    if (!ativo) await conversa.continuar(dados);
    else await conversa.continuar({ ...dados, has_instruction: true });
  } catch {
    falhouAoAbrir.value = true;
  } finally {
    abrindo.value = false;
  }
};

// #1433: escolheu os canais (passo 2, "Confira como fica"): vão para a URL e a conversa começa.
const escolheuCanais = ({ escolhidas }) => {
  salvarEquipe.erro.value = null;
  router.replace({
    query: { ...route.query, caixas: caixasNaQuery(escolhidas) },
  });
  escolhendoCanais.value = false;
  if (!idInicial && !conversa.agenteId.value && !conversa.falas.value.length) {
    conversa.comecar();
  }
};

// Voltar do primeiro passo: com canais já escolhidos, volta à criação; sem, à página "Criar agente".
const voltarDosCanais = () => {
  if (caixasDaEquipeNaQuery.value.length) {
    escolhendoCanais.value = false;
    return;
  }
  if (conversa.agenteId.value) {
    voltarParaLista();
    return;
  }
  router.replace({ query: {} });
};

const alterarCanais = () => {
  ocupacao.carregar();
  escolhendoCanais.value = true;
};

onMounted(() => {
  if (props.focarTitulo) nextTick(() => titulo.value?.focus());
  conversa.limpar();
  if (idInicial) {
    abrirAgenteExistente();
    return;
  }
  if (atuacaoPedida !== ATUACAO.INTERNA && !ajudante.value) ocupacao.carregar();
  // #2881: no agente de ramo a tela pergunta primeiro; a conversa abre no servidor com a resposta.
  if (ramoPedido) {
    conversa.comecarComFala(ramo.falaDeAbertura.value);
    return;
  }
  // O agente da equipe e o ajudante escolhem antes: a conversa só começa depois (escolheuCanais, escolheuAjuda).
  if (!escolhendoCanais.value && !escolhendoAjuda.value) {
    conversa.comecar();
  }
});
</script>

<template>
  <div class="w-full h-full overflow-y-auto bg-n-background">
    <div
      v-if="escolhendoCanais"
      data-criar-onde
      class="flex flex-col w-full max-w-3xl gap-6 px-4 py-6 mx-auto md:px-6"
    >
      <button
        type="button"
        data-voltar-lista
        class="p-0 inline-flex items-center gap-1 text-sm font-semibold min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="voltarParaLista"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ t('AGENTS.JORNADA.CRIAR.VOLTAR') }}
      </button>
      <p class="m-0 text-sm font-semibold text-n-slate-11">
        {{ t('AGENTS.JORNADA.CRIAR.TITULO') }}
      </p>
      <EquipeCanais
        :nome="agente && !semNome ? nome : ''"
        :sem-nome="!agente || semNome"
        :agente-id="conversa.agenteId.value"
        :canais="ocupacao.canais.value"
        :caixas="caixas"
        :leitura="ocupacao.estado.value"
        :inicial="caixasDaEquipeNaQuery"
        :texto-final="t('AGENTS.JORNADA.EQUIPE.CONTINUAR')"
        @voltar="voltarDosCanais"
        @reler="ocupacao.carregar()"
        @pronto="escolheuCanais"
      />
    </div>

    <AjudanteNaCriacao
      v-else-if="escolhendoAjuda"
      parte="passos"
      :ajuda="ajudanteNaCriacao"
      :nome="nome"
      :sem-nome="!agente || semNome"
      :agente-id="conversa.agenteId.value"
    />

    <EtapaPronto
      v-else-if="etapa === ETAPA.PRONTO"
      :nome="nome"
      :canal="pronto.canal"
      :quando="pronto.quando"
      :saiu="pronto.saiu"
      :ultimo="teste.ultima.value"
      :empresa="empresa"
      :celular="celular"
      :interno="interno"
      :equipe="equipe"
      :ajudante="ajudante"
      :com-passo="
        conviteNoPronto ? passagem.podeEscolher.value : Boolean(passoNoPronto)
      "
      :quem-recebe="passagem.frase.value"
      :desconectado="doSeguro.falta.value === FALTA.RECONECTAR"
      :tipo-do-canal="doSeguro.seguro.value?.atende_no?.canal"
      @ver="verAgente"
      @voltar="irParaLista"
    >
      <section
        v-if="equipe"
        data-onde-pronto
        aria-labelledby="onde-pronto-titulo"
        class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
      >
        <h2
          id="onde-pronto-titulo"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{ t('AGENTS.JORNADA.ONDE.TITULO', { nome }) }}
        </h2>
        <ResumoOndeTrabalha :canais="pronto.equipe" :caixas="caixas" />
        <!-- #1433: aqui entra "Escolher de quais funis ele cuida", quando a tela do CRM existir (a rota
          vem do Multifunnel, #1447). Até lá, sem botão. -->
      </section>
      <AjudanteNaCriacao
        v-if="ajudante"
        parte="pronto"
        :ajuda="ajudanteNaCriacao"
        :nome="nome"
        :principais="pronto.ajuda"
      />
      <ConviteQuemRecebe
        v-if="conviteNoPronto"
        :nome="nome"
        :pode-escolher="passagem.podeEscolher.value"
        :sem-aviso="passagem.semAviso.value"
        @escolher="passagem.abrir"
      />
      <FaltaUmPasso
        v-else-if="passoNoPronto"
        :nome="nome"
        :falta="passoNoPronto"
        :canal="doSeguro.seguro.value.atende_no"
        @resolver="doSeguro.irResolver"
      />
    </EtapaPronto>

    <div
      v-else
      class="flex flex-col w-full gap-5 px-4 py-6 mx-auto max-w-6xl md:px-6"
      :class="celular ? '' : 'h-full'"
    >
      <button
        v-if="celular && etapa === ETAPA.CONFIRA"
        type="button"
        data-voltar-conversa
        class="p-0 inline-flex items-center gap-1 text-sm font-semibold min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="irPara(ETAPA.CONTE, { empilhar: true })"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ t('AGENTS.JORNADA.CRIAR.CONFIRA.VOLTAR_CONVERSA') }}
      </button>
      <button
        v-else
        type="button"
        data-voltar-lista
        class="p-0 inline-flex items-center gap-1 text-sm font-semibold min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="voltarParaLista"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ t('AGENTS.JORNADA.CRIAR.VOLTAR') }}
      </button>

      <div
        class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between"
      >
        <h1
          ref="titulo"
          tabindex="-1"
          class="m-0 text-2xl font-bold tracking-tight outline-none text-n-slate-12"
        >
          {{ tituloDaPagina }}
        </h1>
        <AgentesEtapas :atual="numeroDaEtapa" />
      </div>

      <section
        v-if="equipe && !abrindo"
        data-onde-criacao
        :aria-label="t('AGENTS.JORNADA.ONDE.TITULO', { nome })"
        class="flex items-start gap-3 p-4 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-2">
          <h2 class="m-0 text-sm font-semibold text-n-slate-11">
            {{
              semNome
                ? t('AGENTS.JORNADA.ONDE.TITULO_SEM_NOME')
                : t('AGENTS.JORNADA.ONDE.TITULO', { nome })
            }}
          </h2>
          <ResumoOndeTrabalha :canais="canaisDaEquipe" :caixas="caixas" />
        </div>
        <AgenteBotao
          v-if="!salvarEquipe.salvando.value"
          data-alterar-onde
          variante="fantasma"
          class="shrink-0"
          :aria-label="t('AGENTS.JORNADA.ONDE.MUDAR_ARIA', { nome })"
          @click="alterarCanais"
        >
          {{ t('AGENTS.JORNADA.PAGINA.ALTERAR') }}
        </AgenteBotao>
      </section>
      <AjudanteNaCriacao
        v-if="ajudante && !abrindo"
        parte="topo"
        :ajuda="ajudanteNaCriacao"
        :nome="nome"
        :sem-nome="semNome"
      />
      <AgenteErro
        v-if="equipe && salvarEquipe.erro.value"
        data-erro-equipe
        :titulo="salvarEquipe.erro.value.titulo"
        :garantia="salvarEquipe.erro.value.garantia"
        :acao="t('AGENTS.JORNADA.EQUIPE.ESCOLHER_DE_NOVO')"
        icone-acao="i-lucide-list"
        @acao="alterarCanais"
      />

      <p v-if="abrindo" role="status" class="m-0 text-sm text-n-slate-11">
        {{ t('AGENTS.JORNADA.CRIAR.CARREGANDO') }}
      </p>
      <AgenteErro
        v-else-if="falhouAoAbrir"
        data-erro-abrir
        :titulo="t('AGENTS.JORNADA.CRIAR.ERRO_ABRIR')"
        :garantia="t('AGENTS.JORNADA.CRIAR.ERRO_ABRIR_GARANTIA')"
        :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
        @acao="abrirAgenteExistente"
      />

      <div
        v-else
        class="grid grid-cols-1 min-w-0 min-h-0 gap-6 md:grid-cols-[minmax(0,1fr)_24rem] md:flex-1"
      >
        <EtapaConte
          v-if="!celular || etapa === ETAPA.CONTE"
          ref="etapaConte"
          v-model:rascunho="rascunhoDaConversa"
          :falas="conversa.falas.value"
          :estado-do-material="conversa.estadoDoMaterial"
          :fonte-do-material="conversa.fonteDoMaterial"
          :nome-do-agente="nomeNosMateriais"
          :pensando="conversa.pensando.value"
          :demorando="conversa.demorando.value"
          :falhou="conversa.falhou.value"
          :sem-credito="conversa.semCredito.value"
          :aviso="conversa.aviso.value"
          :falha-ao-subir="conversa.falhaAoSubir.value"
          :fechada="conversa.fechada.value"
          :respostas="conversa.respostas.value"
          :ideias="ideias"
          :opcoes="opcoes"
          :exemplo-do-campo="exemploDoCampo"
          :ideias-em-toda-pergunta="ramo.ativo.value"
          :celular="celular"
          :interno="interno"
          :ajudante="ajudante"
          @enviar="enviarNaConversa"
          @tentar-de-novo="conversa.tentarDeNovo"
          @tirar="conversa.tirar"
          @trocar="conversa.anexarArquivo"
        >
          <template v-if="celular" #barra>
            <AgenteBotao
              v-if="conversa.fechada.value"
              data-ver-como
              tamanho="xl"
              bloco
              icone-direita="i-lucide-arrow-right"
              @click="irPara(ETAPA.CONFIRA, { empilhar: true })"
            >
              {{ t('AGENTS.JORNADA.CRIAR.CONTE.VER_COMO', { nome }) }}
            </AgenteBotao>
            <!-- A base continua à mão no Conte, também depois que a conversa fecha. -->
            <div class="flex gap-2">
              <AgenteBotao
                v-if="!conversa.fechada.value"
                data-ver-exemplo
                variante="contorno"
                class="flex-1"
                icone="i-lucide-eye"
                @click="exemploAberto = true"
              >
                {{ t('AGENTS.JORNADA.CRIAR.CONTE.VER_EXEMPLO') }}
              </AgenteBotao>
              <AgenteBotao
                data-abrir-base
                variante="contorno"
                class="flex-1"
                icone="i-lucide-library-big"
                :aria-label="
                  t('AGENTS.JORNADA.CRIAR.BASE.BOTAO_ARIA', {
                    titulo: tituloDaBase,
                    n: conversa.base.value.length,
                  })
                "
                @click="baseAberta = true"
              >
                {{ t('AGENTS.JORNADA.CRIAR.BASE.BOTAO') }}
                <span
                  v-if="conversa.base.value.length"
                  data-contagem-base
                  aria-hidden="true"
                  class="grid px-1.5 text-xs font-semibold rounded-full min-w-5 h-5 place-items-center bg-n-blue-3 text-n-blue-11"
                >
                  {{ conversa.base.value.length }}
                </span>
              </AgenteBotao>
            </div>
          </template>
        </EtapaConte>

        <!-- No computador a coluna do teste rola sozinha, com "Começar a atender" sempre no pé dela. -->
        <div
          v-if="conversa.fechada.value && (!celular || etapa !== ETAPA.CONTE)"
          class="min-w-0"
          :class="celular ? '' : 'min-h-0 overflow-y-auto px-1 -mx-1'"
        >
          <EtapaConfira
            :nome="nome"
            :empresa="empresa"
            :perguntas="perguntasDoModelo"
            :perguntas-do-agente="perguntasProntasDoTeste"
            :interno="interno"
            :ajudante="ajudante"
            :mensagens="teste.mensagens.value"
            :digitando="teste.digitando.value"
            :problema="teste.aviso.value?.tipo ?? null"
            :aviso="teste.aviso.value"
            :atualizado="teste.atualizado.value"
            :respondidas="teste.respondidas.value"
            :conversa-pensando="conversa.pensando.value"
            :rotulo-comecar="rotuloComecar"
            :texto-comecar="textoComecar"
            :pode-conectar-canal="podeConectarCanal"
            :link-conectar-canal="linkConectarCanal"
            :celular="celular"
            :seguro-de-exemplo="respondeSobreSeguro"
            :abrindo-ajustes="abrindoAjustes"
            :carregando-canais="
              carregandoComecar || incluindoProntas || gravandoListas
            "
            @perguntar="perguntarNoTeste"
            @tentar-de-novo="teste.tentarDeNovo"
            @limpar="teste.limpar"
            @respondeu-errado="respondeuErrado"
            @comecar="abrirComece"
            @ajustes="fazerAjustesAvancados"
          >
            <template v-if="doSeguro.seguro.value" #opcoes>
              <OpcaoDoSeguro
                cartao
                :nome="nome"
                :seguro="doSeguro.seguro.value"
                :falta="doSeguro.falta.value"
                @alternar="doSeguro.alternar"
              />
            </template>
            <template #ferramentas>
              <RamoNaConfira
                v-if="ramo.modelo.value"
                :ramo="ramo"
                :prontas="prontas"
                :nome="nome"
                :pode-mudar="podeGerenciar"
                :link-da-vitrine="linkDaVitrine"
              />
              <VitrineJaVem
                v-else
                :nome="nome"
                :ids="
                  prontas.semPermissao.value
                    ? prontas.escolhidas.value
                    : prontas.visiveis.value
                "
                :sem-permissao="prontas.semPermissao.value"
                :tambem="prontas.combinaTambem.value"
                @tirar="prontas.tirar"
                @incluir-tambem="prontas.incluirTambem"
                @ver-mais="verMaisFerramentas"
              />
            </template>
          </EtapaConfira>
        </div>

        <aside
          v-else-if="!celular"
          data-exemplo
          aria-labelledby="exemplo-titulo"
          class="flex flex-col min-h-0 gap-4 md:overflow-y-auto md:pb-2"
        >
          <h2
            id="exemplo-titulo"
            class="m-0 text-lg font-semibold text-n-slate-12"
          >
            {{ tituloDoExemplo }}
          </h2>
          <p
            v-if="interno"
            data-exemplo-copiloto
            class="m-0 text-sm text-n-slate-11"
          >
            {{ exemploInterno }}
          </p>
          <template v-else>
            <CelularConversa
              tamanho="mini"
              :mensagens="exemplo"
              :selo="t('AGENTS.JORNADA.MODELOS.EXEMPLO')"
              :rotulo-sr="t('AGENTS.JORNADA.MODELOS.EXEMPLO_SR')"
            />
            <RamoJaSabe v-if="ramo.ativo.value" :ramo="ramo.ramo.value" />
            <p v-else data-legenda-exemplo class="m-0 text-sm text-n-slate-11">
              {{ legendaDoExemplo }}
            </p>
          </template>
          <template v-if="conversa.podeTestarAgora.value">
            <AgenteBotao
              data-testar-agora
              variante="contorno"
              class="w-fit"
              @click="conversa.testarAgora"
            >
              {{ t('AGENTS.JORNADA.CRIAR.CONTE.TESTAR_AGORA') }}
            </AgenteBotao>
            <p class="m-0 text-sm text-n-slate-11">
              {{ t('AGENTS.JORNADA.CRIAR.CONTE.TESTAR_AGORA_TEXTO') }}
            </p>
          </template>
          <BaseDaCriacao
            v-bind="propsDaBase"
            class="mt-2"
            @anexar="conversa.anexarArquivo"
            @site="conversa.anexarSite"
            @tirar="conversa.tirar"
            @reler="conversa.carregarBase"
            @contar="contarNaConversa"
          />
        </aside>
      </div>
    </div>

    <EtapaComece
      v-if="etapa === ETAPA.COMECE"
      :nome="nome"
      :agente-id="conversa.agenteId.value"
      :canais="canais"
      :horarios="horarios"
      :sem-leitura="semLeitura"
      :onde-inicial="sugerido?.inbox_id ?? null"
      :quando-inicial="agente?.config?.response_window || 'always'"
      :comecando="comecando"
      :erro="erroDeComecar"
      :seguro="doSeguro.seguro.value"
      @fechar="fecharComece"
      @comecar="comecarNoCanal"
    />

    <GavetaQuemRecebe
      v-if="passagem.aberta.value"
      :nome="nome"
      :opcoes="passagem.opcoes.value"
      :inicial="passagem.inicial.value"
      :tambem="passagem.leitura.value.tambem"
      :salvando="passagem.salvando.value"
      :falhou="passagem.falhou.value"
      @fechar="passagem.fechar"
      @salvar="passagem.salvar"
    />

    <AgenteGaveta
      v-if="exemploAberto"
      :titulo="tituloDoExemplo"
      @fechar="exemploAberto = false"
    >
      <p v-if="interno" class="m-0 text-sm text-n-slate-11">
        {{ exemploInterno }}
      </p>
      <template v-else>
        <CelularConversa
          tamanho="mini"
          :mensagens="exemplo"
          :selo="t('AGENTS.JORNADA.MODELOS.EXEMPLO')"
          :rotulo-sr="t('AGENTS.JORNADA.MODELOS.EXEMPLO_SR')"
        />
        <RamoJaSabe v-if="ramo.ativo.value" :ramo="ramo.ramo.value" />
        <p v-else data-legenda-exemplo class="m-0 text-sm text-n-slate-11">
          {{ legendaDoExemplo }}
        </p>
      </template>
      <template v-if="conversa.podeTestarAgora.value">
        <AgenteBotao
          variante="contorno"
          class="w-fit"
          @click="
            exemploAberto = false;
            conversa.testarAgora();
          "
        >
          {{ t('AGENTS.JORNADA.CRIAR.CONTE.TESTAR_AGORA') }}
        </AgenteBotao>
        <p class="m-0 text-sm text-n-slate-11">
          {{ t('AGENTS.JORNADA.CRIAR.CONTE.TESTAR_AGORA_TEXTO') }}
        </p>
      </template>
    </AgenteGaveta>

    <AgenteGaveta
      v-if="baseAberta"
      :titulo="tituloDaBase"
      @fechar="baseAberta = false"
    >
      <BaseDaCriacao
        v-bind="propsDaBase"
        na-gaveta
        @anexar="conversa.anexarArquivo"
        @site="conversa.anexarSite"
        @tirar="conversa.tirar"
        @reler="conversa.carregarBase"
        @contar="contarNaConversa"
      />
    </AgenteGaveta>

    <AgenteConfirmacao
      ref="confirmarSaida"
      :titulo="t('AGENTS.JORNADA.CRIAR.SAIR.TITULO')"
      :texto="t('AGENTS.JORNADA.CRIAR.SAIR.TEXTO', { nome })"
      :cancelar="t('AGENTS.JORNADA.CRIAR.SAIR.FICAR')"
      :confirmar="t('AGENTS.JORNADA.CRIAR.SAIR.SAIR')"
      :perigo="false"
      @confirmar="sairDeixandoRascunho"
    />
  </div>
</template>
