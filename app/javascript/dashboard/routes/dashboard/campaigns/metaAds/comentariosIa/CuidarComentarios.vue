<script setup>
import { computed, nextTick, reactive, ref, watch } from 'vue';
import { useEventListener, useLocalStorage } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useLiberarAcesso } from 'dashboard/routes/dashboard/seusPosts/useLiberarAcesso';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { SESSION_STORAGE_KEYS } from 'dashboard/constants/sessionStorage';
import SessionStorage from 'shared/helpers/sessionStorage';
import CuidarLigado from './CuidarLigado.vue';
import CuidarAjustes from './CuidarAjustes.vue';
import CuidarDono from './CuidarDono.vue';
import AvisoRedeQueFaltou from './AvisoRedeQueFaltou.vue';
import AvisoDoInstagram from './AvisoDoInstagram.vue';
import BotaoDoTopo from './BotaoDoTopo.vue';
import MandarNoPrivado from './MandarNoPrivado.vue';
import ResponderComentario from './ResponderComentario.vue';
import TopoDoCuidado from './TopoDoCuidado.vue';
import {
  FOR_WHOM_LIMIT,
  FRASE_DO_DONO_LIMIT,
  MOTIVOS,
  podeTentarDeNovo,
  useCuidado,
} from './useCuidado';
import { falaNoDirect, nomeDoAgente } from './filaDoCuidado';
import { ESPERAM_O_MATERIAL, nomeDoAutor, porRede } from './redes';
import { NO_COMENTARIO, NO_PRIVADO } from './quemResponde';
import {
  CONVITE,
  SO_SEGUIDOR,
  temLinkNoTexto,
  vaiSemMaterial,
} from './caminhoDoPrivado';
import { useCopiarLink } from './useCopiarLink';
import { useReconectar } from './useReconectar';
import { useRespostas } from './useRespostas';
import PedidoDeAviso from './venda/PedidoDeAviso.vue';
import QuandoTeAvisa from './venda/QuandoTeAvisa.vue';
import VenderNoPost from './venda/VenderNoPost.vue';
import { abrirOWhatsapp, marcarChamada } from './venda/chamarNoWhatsapp';
import { comoPainel, cuidadoPronto } from './venda/cuidadoPronto';
import { useAvisosDaVenda } from './venda/useAvisosDaVenda';
import { useVendaNoPost } from './venda/useVendaNoPost';

// Comentários que viram cliente (#2212): "Cuidar dos comentários" de um post (Seus posts, B1) ou de um anúncio (B2).
// Desligado, os três passos do dono (CuidarDono): a mensagem do privado, para quem, e como fica. Ligado ou pausado (#4059), uma fila só
// com quem espera a dona (CuidarLigado), a resposta e o privado em janelas aqui mesmo (ResponderComentario, MandarNoPrivado), e o resto
// em "Ajustes" (CuidarAjustes), que reabre os passos preenchidos. Os comentários que chegaram antes de ligar entram na fila como um
// grupo, com "Deixar com o agente". Nada automático.
// Com a venda (#4010, `sale` no Painel), a tela desligada é uma pergunta só (VenderNoPost), e os passos abrem por "Mudar a primeira
// mensagem"; ligada, "O que você vende" e "Quando Ana te avisa" ficam em Ajustes.
// Os dados vêm do Painel do servidor (useCuidado). Sem `canManage`, a tela mostra o estado e esconde a escrita.
const props = defineProps({
  // { kind: 'post' | 'ad', id, perfil }
  target: { type: Object, required: true },
  // O cabeçalho: { image_url, text, network } do post ou do anúncio, quando a página já leu. No post, também `link`, o endereço
  // dele na rede (#4009).
  post: { type: Object, default: null },
  // De onde a tela abriu: 'post' (o post em Seus posts) ou 'anuncio'.
  origin: { type: String, default: 'post' },
  // #2479: o texto do "Voltar" quando a tela foi aberta de outro lugar (Agentes); vazio, o de `origin`.
  backLabel: { type: String, default: '' },
  canManage: { type: Boolean, default: false },
  // #3492: no post, a caixa do Instagram do perfil (no anúncio vem do Painel, `inbox_id`), para reconectar a mesma.
  instagramInboxId: { type: Number, default: null },
  // #4010: no post da Página, a caixa dela, para "Conectar o Facebook" entrar de novo na mesma, sem sair da tela.
  facebookInboxId: { type: Number, default: null },
  // #2520: quais redes respondem por aqui (a flag dos comentários de cada uma). Fora delas, "Responder" abre o post na rede.
  redesQueRespondem: {
    type: Array,
    default: () => ['instagram', 'facebook'],
  },
});

const emit = defineEmits(['back']);

const { t } = useI18n();
const router = useRouter();
const KEY = 'META_ADS_COMMENTS_AI';

const {
  painel,
  naTela,
  resolver,
  devolver,
  tirarDosEscondidos,
  carregando,
  erro,
  motivo,
  salvando,
  falhaAoSalvar,
  carregar,
  salvar,
  pausar,
  voltar,
  vender,
  pararDeVender,
  previa,
  promessa,
  rascunho,
  foto,
  corrigirFoto,
  lerAntigos,
  privados,
  mandarPrivado,
  esquecerAConexao,
  deNovo,
  mandarDeNovo,
  mandarATodos,
  relerSemErro,
  foiAlcancado,
} = useCuidado(() => props.target);
// #2454: "O que eu vi na foto" no passo 1, só com a flag meta_ads_comentarios_ia.
const { isCloudFeatureEnabled, accountScopedRoute } = useAccount();
const comFoto = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.META_ADS_COMENTARIOS_IA)
);

const raiz = ref(null);
const changing = ref(false);
// 'painel', 'ajustes', 'outros' ou, com a venda, 'vender', 'avisos' e 'onde'; `caminho`: as telas por onde ela veio, para o "Voltar".
const tela = ref('painel');
const caminho = ref([]);
// A linha no alto com o que acabou de acontecer: { tom: 'verde' | 'azul' | 'neutro', texto, acao: { texto, tocar } }.
const recado = ref(null);
const FILA = `${KEY}.FILA`;

const on = computed(() => ['on', 'paused'].includes(painel.value?.care));
const BACK_KEY = { anuncio: 'BACK_AD', post: 'BACK_POST' };
// Sem o Painel e sem o post (o login da Página venceu, e a leitura voltou como erro), a caixa que veio diz a rede.
const network = computed(
  () =>
    painel.value?.network ||
    props.post?.network ||
    (props.facebookInboxId ? 'facebook' : 'instagram')
);
const NETWORK_ICON = {
  instagram: 'i-woot-instagram-color',
  facebook: 'i-ri-facebook-circle-fill text-n-blue-9',
  both: 'i-woot-instagram-color',
};
const fromKey = computed(() => {
  if (props.origin === 'anuncio') return porRede('FROM_AD', network.value);
  return network.value === 'facebook' ? 'FROM_PAGE' : 'FROM_POST';
});

// Por que não deu para ler: o código do servidor, no erro da leitura (motivo) ou no `status` do Painel que veio sem a
// lista (needs_login, meta_unavailable…). Com texto próprio quando a tela conhece o código; "Tentar de novo" só no que
// passa sozinho (a Meta fora do ar, a rede): o resto (sem post, sem caixa, sem login) não cura tentando.
const genericError = computed(() =>
  t(`${KEY}.SCREEN.${props.origin === 'anuncio' ? 'ERROR_AD' : 'ERROR'}`)
);
const problemText = code =>
  MOTIVOS.includes(code)
    ? t(`${KEY}.SCREEN.PROBLEM.${code}`)
    : genericError.value;
const canRetry = podeTentarDeNovo;
const painelStatus = computed(() =>
  painel.value?.status && painel.value.status !== 'ready'
    ? painel.value.status
    : null
);
// #2522: o aviso da rede que faltou (AvisoRedeQueFaltou). Desligado e sem poder ligar, a tela não mostra lista nem
// número: sem aviso.
const networkStatus = computed(() =>
  painel.value?.status === 'ready' && (on.value || props.canManage)
    ? painel.value.network_status
    : null
);

const focusHeading = async () => {
  await nextTick();
  raiz.value?.querySelector('[data-titulo-da-tela]')?.focus();
};
// Como as frases chamam o agente. Sem um nome só, "o agente".
const agente = computed(() => {
  const nome = nomeDoAgente(painel.value);
  return {
    Quem: nome || t(`${FILA}.AGENTE.INICIO`),
    quem: nome || t(`${FILA}.AGENTE.MEIO`),
    deQuem: nome
      ? t(`${FILA}.AGENTE.DELE`, { nome })
      : t(`${FILA}.AGENTE.DELE_SEM_NOME`),
  };
});
const nomesDe = item => {
  const nome = item.nome || (item.author && nomeDoAutor(item));
  return {
    Nome: nome || t(`${FILA}.ALGUEM.INICIO`),
    nome: nome || t(`${FILA}.ALGUEM.MEIO`),
  };
};
const avisar = (chave, extra = {}, tom = 'verde') => {
  recado.value = {
    tom,
    texto: t(`${FILA}.RECADO.${chave}`, { ...agente.value, ...extra }),
  };
};

// O cuidado que só chama no privado, na rede que ainda não o libera, não tem o que fazer com os antigos. Antes de ligar
// não há escolha guardada, e responder no comentário sempre dá.
const semSaida = computed(
  () =>
    painel.value?.private_available === false &&
    painel.value?.modes?.length > 0 &&
    !painel.value.modes.includes(NO_COMENTARIO)
);
// Os comentários que chegaram antes de ligar: só quem pode mudar, com o que fazer com eles e nada lido ainda.
const canSendOld = computed(
  () =>
    props.canManage &&
    !changing.value &&
    !semSaida.value &&
    !painel.value?.read_old &&
    painel.value?.unanswered > 0
);

// O aviso diz por que não gravou: sem acesso (403), o texto que o servidor recusou (422) ou o resto (rede, servidor).
const AVISO_DA_FALHA = {
  acesso: () => t(`${KEY}.SCREEN.NO_ACCESS`),
  invalid_message: () => t(`${KEY}.DONO.WHAT.TOO_LONG`),
  invalid_para_quem: () =>
    t(`${KEY}.DONO.WHO.TOO_LONG`, { max: FOR_WHOM_LIMIT }),
  invalid_assunto_proibido: () =>
    t(`${KEY}.DONO.WHO.TOO_LONG`, { max: FRASE_DO_DONO_LIMIT }),
  invalid_tom: () =>
    t(`${KEY}.DONO.WHO.TOO_LONG`, { max: FRASE_DO_DONO_LIMIT }),
  invalid_agent: () => t(`${KEY}.QUEM.NOT_NOW`),
  invalid_path_texts: () => t(`${KEY}.DONO.WHAT.TOO_LONG`),
  invalid_button: () => t(`${KEY}.BOTAO.LINK_WRONG`),
  invalid_file: () => t(`${KEY}.ARQUIVO.FAILED`),
};
const avisarFalha = () => {
  const aviso = AVISO_DA_FALHA[falhaAoSalvar.value];
  useAlert(aviso ? aviso() : t(`${KEY}.SCREEN.SAVE_ERROR`));
};

// A frase escolhida no passo 3 vai primeiro; as outras do servidor seguem, sem repetir.
const phrasesWith = phrase => {
  const others = (painel.value?.phrases || []).filter(item => item !== phrase);
  return phrase ? [phrase, ...others] : others;
};

// "Mandar no privado" (#3489, #4039): { id } de uma pessoa ou { todos: true }. A janela mostra a mensagem antes de mandar.
const aMandar = ref(null);
const mandando = ref(false);
const falhouAoMandar = ref(false);
const esperaOMaterial = item => ESPERAM_O_MATERIAL.includes(item?.kind);
// Por cuidado, a mensagem que a dona escreveu para ir sem o material: enquanto for ela, a janela não pede o material de novo.
const semMaterial = useLocalStorage('cuidado-mensagem-sem-material', {});
const escritaSemMaterial = ref('');
// A mensagem dela já é a do cuidado, e o texto na janela é outro: mudou depois de um envio que falhou.
const mudouOTexto = computed(() => {
  const { care_id: care, message, file, button } = painel.value || {};
  const texto = escritaSemMaterial.value.trim();
  if (!texto || file || button) return false;
  return semMaterial.value[care] === message && texto !== message;
});
const faltaMaterial = computed(
  () =>
    Boolean(painel.value) &&
    vaiSemMaterial(painel.value) &&
    semMaterial.value[painel.value.care_id] !== painel.value.message
);
const recebemJuntas = computed(
  () => naTela.value?.to_see?.filter(item => item.can_send_all) || []
);
const paraQuemMandar = computed(() => {
  if (!aMandar.value) return null;
  return aMandar.value.todos
    ? recebemJuntas.value[0] || null
    : naTela.value?.to_see?.find(item => item.id === aMandar.value.id) || null;
});
const abrirMandar = destino => {
  falhouAoMandar.value = false;
  aMandar.value = destino;
  // Quem manda de verdade é o servidor, que confere outra vez na hora do toque; aqui, o número já é o de agora. Com
  // um texto que não foi, relê também para uma pessoa só: outra pode ter trocado a mensagem.
  if (destino.todos || mudouOTexto.value) relerSemErro();
};
const fecharMandar = () => {
  aMandar.value = null;
};
// O que se perdeu entre abrir a janela e agora (alguém respondeu, a pessoa apagou): a janela fecha.
watch(paraQuemMandar, item => {
  if (!item && !mandando.value) fecharMandar();
});
// Depois de ligar o envio ou de colocar o material, a janela de mandar abre sozinha: era isso que a pessoa queria.
const depoisDeGuardar = ref(null);
const continuarOEnvio = () => {
  const destino = depoisDeGuardar.value;
  depoisDeGuardar.value = null;
  if (!destino) return;
  const itens = naTela.value?.to_see || [];
  const daPessoa = itens.find(
    item => item.id === destino.id && item.can_send_private
  );
  const [primeira, segunda] = recebemJuntas.value;
  if (daPessoa) abrirMandar({ id: daPessoa.id });
  else if (segunda) abrirMandar({ todos: true });
  else if (primeira) abrirMandar({ id: primeira.id });
};

// `ligar`: o botão do fim disse que liga (no cuidado novo e no pausado, #3314); sem ele, o estado não muda.
const finishDono = async ({ phrase, ligar, ...cuidado }) => {
  const mudava = changing.value;
  const valeu = await salvar({
    ...cuidado,
    phrases: phrasesWith(phrase),
    status: ligar ? 'on' : undefined,
  });
  if (!valeu) {
    avisarFalha();
    return;
  }
  changing.value = false;
  tela.value = 'painel';
  if (!mudava) avisar('LIGOU');
  else avisar(ligar ? 'GUARDOU_E_VOLTOU' : 'GUARDOU');
  focusHeading();
  continuarOEnvio();
};

// Quem criou e ligou em Agentes chega aqui com `ligou`: só mostra o que já está ligado. Quem
// traz só o `agente` para um cuidado ligado veio trocar quem responde: abre na mudança (CuidarDono lê o resto).
const route = useRoute();
watch(
  () => painel.value?.care,
  care => {
    const { ligou, agente: trazido, ...query } = route.query;
    if (trazido && !ligou && on.value && props.canManage) changing.value = true;
    if (!ligou || care !== 'on' || recado.value) return;
    avisar('LIGOU');
    router.replace({ query });
  }
);

// #3442: "Arquivo para eu ler", pedido de dentro da gaveta do agente, abre os passos já no do material.
const abrirEm = ref(null);
const change = destino => {
  abrirEm.value = typeof destino === 'string' ? destino : null;
  changing.value = true;
  recado.value = null;
};
const leaveChanges = () => {
  abrirEm.value = null;
  depoisDeGuardar.value = null;
  changing.value = false;
  focusHeading();
};
const porOMaterial = () => {
  depoisDeGuardar.value = aMandar.value;
  fecharMandar();
  change('mensagem');
};
const ligarOEnvio = () => {
  depoisDeGuardar.value = { todos: true };
  change(NO_PRIVADO);
};

const irPara = destino => {
  caminho.value = destino === 'painel' ? [] : [...caminho.value, tela.value];
  tela.value = destino;
  recado.value = null;
  focusHeading();
};
const umaTelaAtras = () => {
  tela.value = caminho.value.at(-1) || 'painel';
  caminho.value = caminho.value.slice(0, -1);
  recado.value = null;
  focusHeading();
};
watch(
  () => props.target.id,
  () => {
    tela.value = 'painel';
    caminho.value = [];
    changing.value = false;
    recado.value = null;
    aMandar.value = null;
    escritaSemMaterial.value = '';
    depoisDeGuardar.value = null;
    // eslint-disable-next-line no-use-before-define
    respondendo.value = null;
  }
);

const deixarComOAgente = async () => {
  recado.value = null;
  if (await lerAntigos()) focusHeading();
  else avisarFalha();
};
// O privado que está indo, chegou, ou cujo comentário não precisa mais dele: a linha no alto conta o mais novo.
const recadoDoPrivado = computed(() => {
  const RECADO = {
    na_fila: ['MANDANDO', 'azul'],
    saiu: ['RECEBEU', 'verde'],
    sumiu: ['RESOLVIDO', 'neutro'],
  };
  const ultimo = Object.values(privados.value || {})
    .filter(({ fase }) => RECADO[fase])
    .at(-1);
  if (!ultimo) return null;
  const [chave, tom] = RECADO[ultimo.fase];
  const nomes = nomesDe({ author: ultimo.autor, network: ultimo.network });
  return { tom, texto: t(`${FILA}.RECADO.${chave}`, nomes) };
});
// O último envio para todos terminou, e alguém recebeu. Quem ficou de fora está na fila.
const recadoDoEnvio = computed(() => {
  const { retrying = [], retried = 0 } = painel.value?.queue || {};
  if (painel.value?.status !== 'ready' || retrying.length || !retried)
    return null;
  const chave =
    painel.value.delivery === SO_SEGUIDOR ? 'CONVITE_CHEGOU' : 'RECEBERAM';
  return {
    tom: 'verde',
    texto: t(`${FILA}.RECADO.${chave}`, { count: retried }, retried),
  };
});
const linhaDoAlto = computed(
  () => recado.value || recadoDoPrivado.value || recadoDoEnvio.value
);
const TOM = {
  verde: ['bg-n-teal-3 text-n-teal-12', 'i-lucide-check'],
  azul: ['bg-n-blue-3 text-n-blue-12', 'i-lucide-clock'],
  neutro: ['bg-n-alpha-2 text-n-slate-12', 'i-lucide-info'],
};
const comFase = fase =>
  Object.keys(privados.value || {}).filter(
    id => privados.value[id].fase === fase
  );
const aCaminho = computed(() => comFase('na_fila'));
const naoSairam = computed(() =>
  Object.fromEntries(
    comFase('recusou').map(id => [id, privados.value[id].erro])
  )
);

// A conexão com a Meta venceu: "Conectar o Instagram" reconecta a mesma caixa e volta para esta tela (#3492). No
// anúncio, o `inbox_id` do Painel é o do Instagram quando o anúncio roda nele.
const caixaDoInstagram = computed(() => {
  if (props.instagramInboxId) return props.instagramInboxId;
  return props.origin === 'anuncio' && network.value !== 'facebook'
    ? painel.value?.inbox_id
    : null;
});
const reconectar = useReconectar({
  target: () => props.target,
  inboxId: caixaDoInstagram,
});
// A volta do login do Instagram (`conexao=ok|nao_deu`, Instagram::CallbacksController): o aviso fica na tela e o
// endereço perde o parâmetro, para recarregar não repetir o aviso.
const conexaoDaVolta = ref(
  ['ok', 'nao_deu'].includes(route.query.conexao) ? route.query.conexao : null
);
if (route.query.conexao) {
  const { conexao: _conexao, ...semConexao } = route.query;
  router.replace({ query: semConexao });
}
// A volta do login é deste alvo: outro anúncio ou post na mesma tela começa do primeiro passo.
watch(
  () => props.target.id,
  () => {
    conexaoDaVolta.value = null;
  }
);
// O caminho da mesma caixa só com a caixa conhecida: sem ela ('nova'), o botão mandaria criar uma caixa nova, e o
// Instagram ficaria em duas. Aí vale o texto de sempre.
const comCaixa = computed(() => reconectar.acao.value !== 'nova');
// O que travou a leitura: o status do Painel ou, sem Painel, o motivo do erro da leitura. No post, o login vencido com o
// post fora da memória chega como erro (422 `needs_permission`), e a tela precisa do mesmo caminho.
const statusDoBloqueio = computed(
  () => painelStatus.value || (erro.value ? motivo.value : null)
);
const TRAVAS_DO_INSTAGRAM = ['needs_login', 'needs_permission'];
// A lista inteira não veio por causa do Instagram. No anúncio nas duas redes o status pode ser o do Facebook: lá fica o
// texto de sempre.
const bloqueado = computed(
  () =>
    TRAVAS_DO_INSTAGRAM.includes(statusDoBloqueio.value) &&
    network.value === 'instagram' &&
    comCaixa.value
);
// #4010: o Facebook ou os Anúncios da Meta caíram: o aviso traz o botão que conecta de novo (quem não pode vê a quem pedir). O post
// da Página é lido com a caixa dela; o anúncio, com a conexão dos Anúncios da Meta (FacebookComments). Vale também quando a lista veio e
// só o privado que o dono pediu foi recusado por ela.
const privadoRecusadoPor = (rede, codigos) =>
  Object.values(privados.value || {}).some(
    estado => estado.network === rede && codigos.includes(estado.erro)
  );
const conexaoDoFacebook = computed(() =>
  props.origin === 'anuncio' ? 'meta_ads' : 'facebook'
);
const conexaoQueCaiu = computed(() => {
  if (bloqueado.value) return null;
  if (
    statusDoBloqueio.value === 'not_connected' ||
    ['instagram', 'facebook'].some(rede =>
      privadoRecusadoPor(rede, ['not_connected'])
    )
  )
    return 'meta_ads';
  const caiu =
    (network.value === 'facebook' &&
      TRAVAS_DO_INSTAGRAM.includes(statusDoBloqueio.value)) ||
    privadoRecusadoPor('facebook', TRAVAS_DO_INSTAGRAM);
  return caiu ? conexaoDoFacebook.value : null;
});
// O que deu a última entrada no Facebook nesta tela: 'voltou'; 'entrou', e ainda falta permissão; ou 'sem_pagina', a conta que entrou
// não liberou esta Página. Nos dois últimos, o próximo toque pede de novo o que faltou.
const noFacebook = ref(null);
// A resposta que o Facebook recusou pela conexão: a janela leva a entrar de novo.
const respostaSemFacebook = ref(false);
const entrandoNoFacebook = ref(false);
const { podeLiberar, liberar } = useLiberarAcesso({
  perfil: computed(() => ({
    rede: 'facebook',
    inboxId: props.facebookInboxId,
  })),
  precisa: computed(
    () =>
      Boolean(props.facebookInboxId) &&
      (conexaoQueCaiu.value === 'facebook' || respostaSemFacebook.value)
  ),
  reler: async () => {
    esquecerAConexao();
    await carregar();
    const voltou = !erro.value && painel.value?.status === 'ready';
    noFacebook.value = voltou ? 'voltou' : 'entrou';
    if (!voltou) return;
    respostaSemFacebook.value = false;
    avisar('CONEXAO_VOLTOU', { rede: 'Facebook' });
    focusHeading();
    // eslint-disable-next-line no-use-before-define
    enviarPendente();
  },
  semPagina: () => {
    noFacebook.value = 'sem_pagina';
  },
});
watch(
  () => props.target.id,
  () => {
    noFacebook.value = null;
  }
);
const conectarOFacebook = async () => {
  if (entrandoNoFacebook.value) return;
  entrandoNoFacebook.value = true;
  await liberar({ outraVez: Boolean(noFacebook.value) });
  entrandoNoFacebook.value = false;
};
// O Facebook entra aqui mesmo, na mesma caixa. A conexão de Anúncios da Meta que caiu se refaz em Campanhas › Anúncios.
const conectar = rede => {
  if (rede === 'meta_ads')
    return router.push(accountScopedRoute('campaigns_meta_ads_index'));
  return rede === 'facebook' ? conectarOFacebook() : reconectar.conectar();
};
const mexeNosAnuncios = usePermissionGranted('meta_ads_manage');
const podeReconectar = computed(() =>
  conexaoQueCaiu.value === 'meta_ads'
    ? mexeNosAnuncios.value
    : podeLiberar.value
);
const QUEDA_DO_FACEBOOK = { entrou: 'DE_NOVO', sem_pagina: 'SEM_PAGINA' };
// Quantas pessoas ainda iam receber quando a conexão caiu.
const faltavam = computed(() => {
  const { waiting = 0, retrying = [] } = painel.value?.queue || {};
  return waiting + retrying.length;
});
const queda = computed(() => {
  if (!conexaoQueCaiu.value) return null;
  const qual = conexaoQueCaiu.value === 'meta_ads' ? 'META_ADS' : 'FACEBOOK';
  const texto = chave => t(`${FILA}.QUEDA.${chave}`, agente.value);
  const apoio = () => {
    if (!podeReconectar.value) return texto('SEM_ACESSO');
    if (qual === 'META_ADS') return texto('META_ADS.TEXTO');
    if (QUEDA_DO_FACEBOOK[noFacebook.value])
      return texto(`FACEBOOK.${QUEDA_DO_FACEBOOK[noFacebook.value]}`);
    return faltavam.value
      ? t(
          `${KEY}.SCREEN.AVISO_IG.DESCONECTOU.NO_MEIO`,
          { count: faltavam.value, ...agente.value },
          faltavam.value
        )
      : texto('FACEBOOK.TEXTO');
  };
  return {
    frase: texto(`${qual}.TITULO`),
    apoio: apoio(),
    botao: podeReconectar.value ? texto(`${qual}.BOTAO`) : '',
  };
});
// Ou a lista veio, e o Instagram recusou o privado que o dono pediu: o mesmo caminho, num aviso só (o cartão aponta).
const privadoTravado = computed(
  () => comCaixa.value && privadoRecusadoPor('instagram', TRAVAS_DO_INSTAGRAM)
);
const instagramTravado = computed(
  () => bloqueado.value || privadoTravado.value
);
// A Meta dá o mesmo sinal para o login vencido e para a leitura de comentários ainda não liberada ao Instagram. Entrar de
// novo é o primeiro passo; quem já entrou (nesta volta, ou nos últimos 7 dias nesta caixa) e continua travado está
// esperando a liberação (o pedido pronto, AvisoDoInstagram).
const SETE_DIAS_MS = 7 * 24 * 60 * 60 * 1000;
const marcaDaEntrada = id => `cuidado-ig-entrou-${id}`;
const entrouHaPouco = id => {
  try {
    const quando = Number(window.localStorage.getItem(marcaDaEntrada(id)));
    return Boolean(quando) && Date.now() - quando < SETE_DIAS_MS;
  } catch {
    return false;
  }
};
const guardarMarca = (id, valor) => {
  try {
    if (valor) window.localStorage.setItem(marcaDaEntrada(id), valor);
    else window.localStorage.removeItem(marcaDaEntrada(id));
  } catch {
    // Sem o armazenamento do navegador, a tela só lembra nesta volta.
  }
};
watch(
  [caixaDoInstagram, conexaoDaVolta],
  ([id, volta]) => {
    if (id && volta === 'ok') guardarMarca(id, String(Date.now()));
  },
  { immediate: true }
);
// Voltou a ler: a marca sai, e a próxima queda começa de novo pelo "Entrar no Instagram".
watch(
  () => painel.value?.status === 'ready' && !instagramTravado.value,
  lendo => {
    if (lendo && caixaDoInstagram.value)
      guardarMarca(caixaDoInstagram.value, null);
  }
);
const jaEntrou = computed(
  () =>
    conexaoDaVolta.value === 'ok' ||
    Boolean(caixaDoInstagram.value && entrouHaPouco(caixaDoInstagram.value))
);
const estadoDoAviso = computed(() => {
  if (!instagramTravado.value) return null;
  if (reconectar.acao.value === 'pedir') return 'pedir';
  if (conexaoDaVolta.value === 'nao_deu') return 'nao_deu';
  return jaEntrou.value ? 'em_teste' : 'desconectou';
});
// Na volta do login, o foco vai para o aviso: o leitor de tela diz o que aconteceu.
const aviso = ref(null);
const focarAviso = async () => {
  await nextTick();
  aviso.value?.focar();
};
// Voltou do login do Instagram: o alto diz como ficou, e a resposta que esperava por ele sai.
const avisouAVolta = ref(false);
watch([() => painel.value?.status, estadoDoAviso], ([status, estado]) => {
  if (!conexaoDaVolta.value || avisouAVolta.value || !(status || estado))
    return;
  avisouAVolta.value = true;
  if (estado) {
    focarAviso();
    return;
  }
  if (conexaoDaVolta.value !== 'ok' || status !== 'ready') return;
  avisar('CONEXAO_VOLTOU', { rede: 'Instagram' });
  focusHeading();
  // eslint-disable-next-line no-use-before-define
  enviarPendente();
});

// "Mandar" na janela: aceito, ela fecha e a pessoa sai da fila. Recusado, a janela fica, e o mesmo botão tenta de novo; o que a conexão
// recusou, ou o comentário que não espera mais, a tela já mostra embaixo.
const DEIXA_A_JANELA = [
  'needs_login',
  'needs_permission',
  'not_connected',
  'not_waiting',
  'comment_not_found',
  'already_sent',
  'too_old',
];
// A que vai sem o material passa a ser a mensagem do cuidado: a anterior prometia o que não chega, também para quem pedir depois.
const guardarSemMaterial = async message => {
  const { care_id: care, para_quem: paraQuem, phrases } = painel.value;
  if (!(await salvar({ message, paraQuem, phrases }))) return false;
  semMaterial.value = { ...semMaterial.value, [care]: painel.value.message };
  return true;
};
const confirmarMandar = async texto => {
  const destino = aMandar.value;
  mandando.value = true;
  falhouAoMandar.value = false;
  recado.value = null;
  if (texto && !(await guardarSemMaterial(texto))) {
    mandando.value = false;
    falhouAoMandar.value = true;
    return;
  }
  const valeu = destino.todos
    ? await mandarATodos()
    : await mandarPrivado(destino.id);
  mandando.value = false;
  const codigo = destino.todos
    ? deNovo.value.erro
    : privados.value[destino.id]?.erro;
  if (!valeu && codigo && !DEIXA_A_JANELA.includes(codigo)) {
    falhouAoMandar.value = true;
    return;
  }
  escritaSemMaterial.value = '';
  // Fechou a janela e abriu outra enquanto esta ia: a nova fica.
  if (aMandar.value && aMandar.value !== destino) return;
  fecharMandar();
  focusHeading();
};
// #4010: "Mandar de novo" para todos sai direto: a mensagem já foi vista, e ninguém recebe duas vezes.
const mandarDeNovoATodos = async () => {
  recado.value = null;
  if (await mandarDeNovo()) focusHeading();
  else if (deNovo.value.erro) avisar('NAO_SAIU', {}, 'neutro');
};
const mandandoDeNovo = computed(
  () => deNovo.value.indo && deNovo.value.qual === 'mandarDeNovo'
);

// Responder (#4059): a janela aqui mesmo. A falha preserva o texto; a escrita nunca se repete sozinha.
const {
  textoDe,
  guardar,
  deixarPendente,
  tirarPendente,
  responder,
  mostrarDeNovo,
} = useRespostas(() => props.target);
// Só a volta do login que deu certo manda a resposta que esperava por ele. Quem desistiu no caminho a acha no rascunho.
if (conexaoDaVolta.value !== 'ok') tirarPendente();
watch(
  () => props.target.id,
  () => {
    tirarPendente();
    // eslint-disable-next-line no-use-before-define
    respostas.value = {};
  }
);
const respondendo = ref(null);
// Por comentário, como está a resposta: 'enviando', 'nao_saiu', 'nao_sei' (pode ter saído), 'nao_respondeu' (conferiu, e a rede segue fora),
// 'conferindo', 'caiu' (a conexão), 'nao_entrou' e 'sem_pagina' (tentou entrar e não deu) ou 'sem_permissao'. Fechar a janela no meio do envio não perde o resultado, e reabrir não manda duas vezes.
const respostas = ref({});
const marcarResposta = (id, estado) => {
  respostas.value = { ...respostas.value, [id]: estado };
};
const resposta = computed({
  get: () => (respondendo.value ? textoDe(respondendo.value.id) : ''),
  set: texto => guardar(respondendo.value.id, texto),
});
const respondeAqui = item => props.redesQueRespondem.includes(item.network);
// Quem pode entrar de novo, e onde: no Instagram e na Página, daqui; na conexão dos Anúncios, na tela dela.
const quedaDaResposta = item => {
  if (item.network === 'instagram')
    return reconectar.acao.value === 'instagram' ? 'caiu' : 'sem_acesso';
  if (conexaoDoFacebook.value === 'meta_ads')
    return mexeNosAnuncios.value ? 'caiu_fora' : 'sem_acesso';
  return podeLiberar.value ? 'caiu' : 'sem_acesso';
};
const estadoDaResposta = computed(() => {
  const item = respondendo.value;
  const estado = item && respostas.value[item.id];
  return estado === 'caiu' ? quedaDaResposta(item) : estado || '';
});
const DUVIDA = ['nao_sei', 'nao_respondeu'];
const abrirResposta = item => {
  if (!['enviando', 'conferindo', ...DUVIDA].includes(respostas.value[item.id]))
    marcarResposta(item.id, '');
  respondendo.value = item;
};
const fecharResposta = () => {
  respondendo.value = null;
  respostaSemFacebook.value = false;
  // Fechou sem entrar: a resposta fica no rascunho, e não sai sozinha depois.
  if (tirarPendente()) reconectar.desistir();
};
const saiuDaTela = (item, chave, tom) => {
  guardar(item.id, '');
  marcarResposta(item.id, '');
  resolver(item.id);
  // Quem esperava no Direct e foi respondido no comentário (#4010).
  if (item.sale_id) marcarChamada(item, true);
  avisar(chave, nomesDe(item), tom);
  relerSemErro();
  if (respondendo.value && respondendo.value.id !== item.id) return;
  fecharResposta();
  focusHeading();
};
const naLista = id => painel.value?.to_see?.some(item => item.id === id);
// A resposta não saiu, ou não se sabe. Com a janela já fechada, a linha do alto diz.
const ficouNaTela = (item, estado) => {
  marcarResposta(item.id, estado);
  if (respondendo.value?.id !== item.id)
    avisar(
      DUVIDA.includes(estado) ? 'NAO_SEI_SE_ENVIOU' : 'NAO_ENVIOU',
      nomesDe(item),
      'neutro'
    );
};
// O que o envio disse, quando ele disse alguma coisa.
const fecharOEnvio = (item, falha) => {
  if (falha === 'apagou') {
    saiuDaTela(item, 'APAGOU', 'neutro');
    return;
  }
  if (!falha) {
    saiuDaTela(item, props.origin === 'anuncio' ? 'ENVIOU_ANUNCIO' : 'ENVIOU');
    return;
  }
  if (falha === 'caiu' && item.network === 'facebook')
    respostaSemFacebook.value = true;
  ficouNaTela(
    item,
    ['caiu', 'sem_permissao'].includes(falha) ? falha : 'nao_saiu'
  );
};
// O último texto que foi para a rede, por comentário: é ele que se confere, mesmo com outro já escrito na janela.
const enviados = {};
const ESPERA_DO_ENVIO_MS = 8000;
// Sem a confirmação da rede, ela pode ter saído: a lista lida agora diz, antes de a pessoa mandar duas vezes. Fora da lista, o comentário
// não espera mais: pela resposta dela ou pela de um colega, e a tela não diz qual.
const verSeSaiu = async (item, { espera = 0, duvida = 'nao_sei' } = {}) => {
  const deQuem = props.target.id;
  let leu = await relerSemErro();
  if (espera && leu && naLista(item.id)) {
    // O envio pode ainda estar terminando: só a segunda leitura diz que não saiu.
    await new Promise(pronto => {
      setTimeout(pronto, espera);
    });
    if (deQuem !== props.target.id) return;
    leu = await relerSemErro();
  }
  if (deQuem !== props.target.id) return;
  if (!leu) {
    ficouNaTela(item, duvida);
    return;
  }
  if (naLista(item.id)) {
    ficouNaTela(item, 'nao_saiu');
    return;
  }
  if (foiAlcancado(item.created_time)) {
    saiuDaTela(item, 'RESOLVIDO');
    return;
  }
  // A lista não chega até este comentário. No Instagram, o servidor procura a que saiu antes de mandar, e nunca manda a segunda.
  const falha =
    item.network === 'instagram'
      ? await responder(item, enviados[item.id])
      : 'nao_sei';
  if (deQuem !== props.target.id) return;
  if (falha === 'nao_sei') ficouNaTela(item, duvida);
  else fecharOEnvio(item, falha);
};
const conferirResposta = async () => {
  const item = respondendo.value;
  marcarResposta(item.id, 'conferindo');
  await verSeSaiu(item, { duvida: 'nao_respondeu' });
};
// A internet voltou com a dúvida na tela: a tela confere sozinha.
useEventListener(window, 'online', () => {
  if (DUVIDA.includes(respostas.value[respondendo.value?.id]))
    conferirResposta();
});
const enviarResposta = async () => {
  const item = respondendo.value;
  const texto = textoDe(item.id).trim();
  if (!texto || respostas.value[item.id] === 'enviando') return;
  marcarResposta(item.id, 'enviando');
  const deQuem = props.target.id;
  enviados[item.id] = texto;
  const falha = await responder(item, texto);
  if (deQuem !== props.target.id) return;
  if (falha === 'nao_sei')
    await verSeSaiu(item, { espera: ESPERA_DO_ENVIO_MS });
  else fecharOEnvio(item, falha);
};
// "Entrar e enviar": a resposta fica guardada, e a volta do login a manda uma vez só.
const entrarEEnviar = async () => {
  const { network: rede, id } = respondendo.value;
  if (estadoDaResposta.value === 'caiu_fora') {
    conectar('meta_ads');
    return;
  }
  deixarPendente(id);
  await conectar(rede);
  // Ainda aqui, com a resposta esperando: o login não abriu, ou não valeu.
  if (respondendo.value?.id !== id || respostas.value[id] === 'enviando')
    return;
  if (rede === 'instagram') {
    if (!reconectar.falha.value) return;
    // O próximo passo é o botão da janela: a tela não vai ao login sozinha enquanto a pessoa escreve.
    reconectar.desistir();
  }
  marcarResposta(
    id,
    noFacebook.value === 'sem_pagina' ? 'sem_pagina' : 'nao_entrou'
  );
};
const leuARede = rede =>
  painel.value?.status === 'ready' &&
  painel.value.unread_recent !== 'failed' &&
  (painel.value.network_status?.[rede] ?? 'ready') === 'ready';
async function enviarPendente() {
  const pendente = tirarPendente();
  const item = naTela.value?.to_see?.find(({ id }) => id === pendente);
  if (!item) {
    // Entrou com a janela aberta, e o comentário já não espera: alguém respondeu, ou ele foi apagado.
    // Sem a leitura daquela rede (no anúncio, a outra pode ter vindo sozinha), não dá para saber: a resposta fica na janela, sem enviar.
    if (!pendente || respondendo.value?.id !== pendente) return;
    if (
      leuARede(respondendo.value.network) &&
      foiAlcancado(respondendo.value.created_time)
    )
      saiuDaTela(respondendo.value, 'RESOLVIDO', 'neutro');
    else ficouNaTela(respondendo.value, 'nao_saiu');
    return;
  }
  if (!textoDe(item.id).trim()) return;
  abrirResposta(item);
  await enviarResposta();
}

const mostrarNoPost = async item => {
  recado.value = null;
  const falha = await mostrarDeNovo(item);
  if (falha) {
    avisar('NAO_MOSTROU', {}, 'neutro');
    return;
  }
  tirarDosEscondidos(item.id);
  avisar(props.origin === 'anuncio' ? 'MOSTROU_ANUNCIO' : 'MOSTROU');
  relerSemErro();
  focusHeading();
};

// "Responder no Instagram" abre a rede: na volta, a tela lê de novo, e quem foi respondido por lá sai da fila.
const foiParaARede = ref(false);
useEventListener(document, 'visibilitychange', () => {
  if (document.hidden || !foiParaARede.value) return;
  foiParaARede.value = false;
  relerSemErro();
});

// Vender na conversa (#4010). A tela desligada pergunta "O que você vende?" e já traz o resto pronto; ligada, o mesmo campo abre de Ajustes.
const VENDA = `${KEY}.VENDA`;
const venda = reactive(
  useVendaNoPost({
    alvo: () => props.target,
    painel,
    vender,
    pararDeVender,
    falha: falhaAoSalvar,
    relerSemErro,
    caixa: caixaDoInstagram,
    // eslint-disable-next-line no-use-before-define
    aoComecar: () => comecouAVender(),
    // eslint-disable-next-line no-use-before-define
    aoFalhar: () => avisarFalhaDaVenda(),
    refazer: texto =>
      // eslint-disable-next-line no-use-before-define
      on.value ? guardarVenda(texto) : comecarNovo(texto),
  })
);
const avisos = reactive(useAvisosDaVenda());
watch(
  () => Boolean(venda.sale),
  tem => {
    if (tem) avisos.ler();
  },
  { immediate: true }
);
const avisarVenda = (
  chave,
  { nome = venda.nome, acao, tom = 'verde' } = {}
) => {
  recado.value = {
    tom,
    texto: t(`${VENDA}.RECADO.${chave}`, { nome, Nome: nome }),
    acao,
  };
};
const textoDaVenda = ref('');
watch(textoDaVenda, texto => venda.escreveu(texto));
// Tocou de novo: o recado do toque anterior sai.
watch(
  () => venda.estado,
  estado => {
    if (estado === 'indo') recado.value = null;
  }
);
// Saiu para criar um agente no meio da montagem: o que ela vende espera nesta aba, uma vez só. { texto, comecar }
const SAIU_PARA_CRIAR = `${SESSION_STORAGE_KEYS.CUIDAR_COMENTARIOS}:${route.path}:venda`;
const daVolta = ref(SessionStorage.get(SAIU_PARA_CRIAR));
SessionStorage.remove(SAIU_PARA_CRIAR);
// O campo, com o texto da volta, o que o servidor ainda tenta ou não conseguiu, o que já vale ou o da última vez.
const lerATelaDaVenda = () => {
  const doPedido = venda.retomar();
  textoDaVenda.value =
    daVolta.value?.texto ??
    doPedido ??
    (venda.sale.sells_text || venda.sale.last_text || '');
  daVolta.value = null;
};
const abrirVender = () => {
  lerATelaDaVenda();
  irPara('vender');
};
// "Alterar", na página do agente, abre direto no campo e volta para lá (?vende=).
const doAgente = Boolean(route.query.vende);
// "Continuar", em Seus posts, abre no mesmo campo (?venda=) e fica por aqui. Só na chegada: o cuidado que liga depois não abre de novo.
let abreNaVenda = doAgente || Boolean(route.query.venda);
const voltarDaqui = () => {
  if (tela.value === 'painel' || (doAgente && !caminho.value.length))
    emit('back');
  else umaTelaAtras();
};

// O cuidado novo: "O que você vende?" no lugar dos passos. Quem vem de Agentes já escolheu quem responde, e segue neles; quem saiu daqui
// para criar um volta aos passos da venda.
const deAgentes = Boolean(route.query.agente) && !daVolta.value;
const vendeAoLigar = computed(
  () =>
    Boolean(painel.value) &&
    !on.value &&
    props.canManage &&
    !deAgentes &&
    venda.disponivel
);
// Os passos abertos por cima: { em, comecar, retomando }. `comecar`: o botão do fim já liga, com o que ela vende. `retomando`: ela saiu daqui
// para criar um agente, e volta aonde estava, tendo criado ou não.
const passos = ref(
  daVolta.value && {
    em: null,
    comecar: daVolta.value.comecar,
    retomando: true,
  }
);
const guardarParaAVolta = () =>
  SessionStorage.set(SAIU_PARA_CRIAR, {
    texto: textoDaVenda.value,
    comecar: passos.value.comecar,
  });
const guardado = ref(null);
const mensagemPronta = ref('');
let preparando = null;
const lerAMensagem = async () => {
  const deQuem = props.target.id;
  const texto = painel.value.message || (await rascunho());
  if (deQuem === props.target.id) mensagemPronta.value = texto;
};
const noPrivado = computed(() => painel.value?.private_available !== false);
const cuidadoNovo = (vendendo = true) =>
  guardado.value ||
  cuidadoPronto(painel.value, t, {
    mensagem: noPrivado.value ? mensagemPronta.value : '',
    vendendo,
  });
watch(
  vendeAoLigar,
  vai => {
    if (!vai) return;
    lerATelaDaVenda();
    preparando = noPrivado.value ? lerAMensagem() : null;
  },
  { immediate: true }
);
const primeiraMensagem = computed(() => {
  if (!vendeAoLigar.value) return null;
  const { message, entrega } = cuidadoNovo();
  if (!message) return null;
  const convida = entrega?.delivery === CONVITE;
  return {
    message: convida ? `${message}\n\n${entrega.invite_text}` : message,
    button: entrega?.button || null,
    file: guardado.value?.arquivo || null,
    perfil: convida,
  };
});
const abrirPassos = (em = null, comecar = false) => {
  passos.value = { em, comecar };
  recado.value = null;
  focusHeading();
};
const mudarAPrimeira = async () => {
  await preparando;
  abrirPassos('mensagem');
};
// O post promete um material que ainda não está aqui, ou não há mensagem: os passos abrem no que falta, com o que ela vende guardado.
const falta = async cuidado => {
  if (!cuidado.quem.modes.length) return 'quem';
  if (guardado.value || !cuidado.quem.modes.includes(NO_PRIVADO)) return null;
  if (!cuidado.message) return 'mensagem';
  if (temLinkNoTexto(cuidado.message) || cuidado.entrega?.button) return null;
  return (await promessa()) ? 'mensagem' : null;
};
const ligando = ref(false);
const pedindoAviso = ref(false);
const avisoPronto = ref(false);
function comecouAVender() {
  const mudava = Boolean(caminho.value.length);
  passos.value = null;
  guardado.value = null;
  if (doAgente) {
    emit('back');
    return;
  }
  irPara('painel');
  avisoPronto.value = false;
  if (mudava && !avisos.falta) avisarVenda('GUARDOU');
  else if (!avisos.falta) avisarVenda('COMECOU');
  pedindoAviso.value = avisos.falta;
}
const avisarFalhaDaVenda = () => {
  // O que a tela já diz no lugar certo não vira aviso solto.
  if (!venda.estado) avisarFalha();
};
const ligarOCuidado = async (
  texto,
  { phrase, arquivo: _arquivo, ...resto }
) => {
  const cuidado = { ...resto, phrases: phrasesWith(phrase) };
  if (texto) {
    if (await venda.comecar({ texto, cuidado })) comecouAVender();
    else avisarFalhaDaVenda();
    return;
  }
  if (!(await salvar({ ...cuidado, status: 'on' }))) {
    avisarFalha();
    return;
  }
  passos.value = null;
  guardado.value = null;
  irPara('painel');
  avisar('LIGOU');
};
const comecarNovo = async texto => {
  if (ligando.value) return;
  ligando.value = true;
  const deQuem = props.target.id;
  try {
    await preparando;
    const cuidado = cuidadoNovo(Boolean(texto));
    const oQueFalta = await falta(cuidado);
    if (deQuem !== props.target.id) return;
    if (oQueFalta)
      abrirPassos(oQueFalta === 'mensagem' ? 'mensagem' : null, true);
    else await ligarOCuidado(texto, cuidado);
  } finally {
    ligando.value = false;
  }
};
const guardarPassos = async cuidado => {
  guardado.value = cuidado;
  if (!passos.value.comecar) {
    passos.value = null;
    focusHeading();
    return;
  }
  passos.value = null;
  await ligarOCuidado(textoDaVenda.value.trim(), cuidado);
};
const fecharPassos = () => {
  passos.value = null;
  focusHeading();
};

const venderDeNovo = texto => async () => {
  recado.value = null;
  if (await venda.comecar({ texto })) {
    avisarVenda('VOLTOU_A_VENDER');
    return;
  }
  // O servidor, ou a tela, continua tentando: o campo mostra como está.
  if (venda.estado) {
    textoDaVenda.value = texto;
    irPara('vender');
    return;
  }
  avisarVenda('NAO_DEU', {
    tom: 'neutro',
    acao: {
      texto: t(`${VENDA}.RECADO.DESFAZER`),
      tocar: venderDeNovo(texto),
    },
  });
};
const pararVenda = async () => {
  const { nome, sale } = venda;
  const pausado = painel.value.care === 'paused';
  if (!(await venda.pararDeVender())) {
    avisarFalha();
    return;
  }
  if (doAgente) {
    emit('back');
    return;
  }
  irPara('painel');
  pedindoAviso.value = false;
  avisarVenda(venda.soRecebe || pausado ? 'PAROU_DE_VENDER' : 'SEM_OFERTA', {
    nome,
    acao: pausado
      ? undefined
      : {
          texto: t(`${VENDA}.RECADO.DESFAZER`),
          tocar: venderDeNovo(sale.sells_text),
        },
  });
};
// "Guardar" no post ligado. Vazio é parar de vender; pausado, o mesmo toque volta a cuidar.
const guardarVenda = async texto => {
  if (!texto) {
    pararVenda();
    return;
  }
  const { care, message, para_quem: paraQuem, phrases, modes } = painel.value;
  const cuidado =
    care === 'paused'
      ? { message, paraQuem, phrases, quem: { modes } }
      : undefined;
  if (await venda.comecar({ texto, cuidado })) comecouAVender();
  else avisarFalhaDaVenda();
};

// "Cancelar": o servidor para de tentar e guarda o que ela escreveu para a próxima visita.
const cancelarVenda = async () => {
  if (!(await venda.pararDeVender())) {
    avisarFalha();
    return;
  }
  venda.largar();
  avisarVenda('CANCELOU');
};

const porDeVolta = async () => {
  const { nome } = venda;
  recado.value = null;
  const valeu = await venda.porDeVolta();
  avisarVenda(valeu ? 'VOLTOU_AO_DIRECT' : 'NAO_DEU', {
    nome,
    tom: valeu ? 'verde' : 'neutro',
  });
};
const tirarDoDirect = async () => {
  const { name: nome } = venda.atendente;
  recado.value = null;
  if (!(await venda.tirarDoDirect())) {
    avisarVenda('NAO_DEU', { tom: 'neutro' });
    return;
  }
  avisarVenda('SAIU_DO_DIRECT', {
    nome,
    acao: venda.podePorDeVolta
      ? { texto: t(`${VENDA}.RECADO.DESFAZER`), tocar: porDeVolta }
      : undefined,
  });
};
const pedirAviso = () => {
  recado.value = null;
  pedindoAviso.value = true;
  focusHeading();
};
const disseOnde = chave => {
  pedindoAviso.value = false;
  if (tela.value === 'onde') umaTelaAtras();
  avisoPronto.value = tela.value === 'painel';
  avisarVenda(chave);
  focusHeading();
};
watch(
  () => props.target.id,
  () => {
    venda.largar();
    passos.value = null;
    guardado.value = null;
    mensagemPronta.value = '';
    pedindoAviso.value = false;
    avisoPronto.value = false;
  }
);
// O Painel chegou, e a página do agente pediu o campo. O agente que ela saiu para criar também pode ter ligado o post: falta vender.
watch(
  () => painel.value?.care,
  care => {
    const abre = abreNaVenda || daVolta.value?.texto;
    if (care) abreNaVenda = false;
    if (!abre || !on.value || !props.canManage) return;
    if (tela.value !== 'painel') return;
    if (!venda.vende && !venda.disponivel) return;
    abrirVender();
    caminho.value = [];
  }
);

// Quem espera no Direct: com o WhatsApp, por lá; com o Direct aberto, na conversa; fechado, no comentário de onde a pessoa veio.
const aindaNaoFalei = pessoa => () => {
  devolver(falaNoDirect(pessoa));
  if (pessoa.sale_id) marcarChamada(pessoa, false);
  avisarVenda('VOLTOU_PARA_O_ALTO', {
    nome: pessoa.name || t(`${FILA}.ALGUEM.INICIO`),
    tom: 'neutro',
  });
};
const chamar = pessoa => {
  abrirOWhatsapp(pessoa);
  resolver(falaNoDirect(pessoa));
  if (pessoa.sale_id) marcarChamada(pessoa, true);
  avisarVenda('ABRIMOS', {
    nome: pessoa.name || t(`${FILA}.ALGUEM.MEIO`),
    acao: {
      texto: t(`${VENDA}.RECADO.AINDA_NAO`),
      tocar: aindaNaoFalei(pessoa),
    },
  });
};
const responderNoDirect = pessoa => {
  const { comment } = pessoa;
  const noComentario =
    !pessoa.direct_open &&
    comment?.comment_id &&
    props.canManage &&
    respondeAqui(comment);
  if (!noComentario) {
    router.push(pessoa.conversation_path);
    return;
  }
  const lido = painel.value.to_see?.find(({ id }) => id === comment.comment_id);
  abrirResposta({
    network: comment.network,
    text: pessoa.said || '',
    created_time: pessoa.at,
    ...lido,
    id: comment.comment_id,
    nome: pessoa.name,
    sale_id: pessoa.sale_id,
  });
};
const abrirAgentes = () =>
  router.push(accountScopedRoute('autonomia_agents_index'));
const verQuemQuis = () =>
  router.push(
    accountScopedRoute('home', {}, { quis_comprar: painel.value.care_id })
  );

// O que cada botão da fila faz. Com o Direct aberto, "Responder" é na conversa.
const FAZER = {
  chamar: ({ pessoa }) => chamar(pessoa),
  'responder-no-direct': ({ pessoa }) => responderNoDirect(pessoa),
  responder: ({ item }) => {
    if (item.direct_open && item.conversation_path)
      router.push(item.conversation_path);
    else abrirResposta(item);
  },
  abrir: ({ item }) => router.push(item.conversation_path),
  mandar: ({ id }) => abrirMandar({ id }),
  'mandar-todos': () => abrirMandar({ todos: true }),
  'de-novo': mandarDeNovoATodos,
  ligar: ligarOEnvio,
  'deixar-com-o-agente': deixarComOAgente,
};
const fazer = linha => {
  recado.value = null;
  FAZER[linha.acao](linha);
};
const mandarDaResposta = () => {
  const { id } = respondendo.value;
  fecharResposta();
  abrirMandar({ id });
};
// Quem não recebe mais no privado: o exemplo da resposta pede para a pessoa chamar no Direct.
const PEDE_O_DIRECT = [
  'failed',
  'expired',
  'material',
  'material_older',
  'unsure',
  ...ESPERAM_O_MATERIAL,
];
const pedeODirect = computed(
  () =>
    Boolean(respondendo.value) &&
    !respondendo.value.can_send_private &&
    PEDE_O_DIRECT.includes(respondendo.value.kind)
);

const pause = async () => {
  if (await pausar()) irPara('painel');
  else avisarFalha();
};
const resume = async () => {
  if (!(await voltar())) {
    avisarFalha();
    return;
  }
  irPara('painel');
  // Ela tinha saído do Direct: o mesmo toque a põe de volta (#4010).
  if (venda.vende && !venda.atendente && venda.podePorDeVolta) porDeVolta();
};
const abrirOAgente = agentId =>
  router.push(accountScopedRoute('autonomia_agent_panel', { agentId }));
const { copiado, copiar } = useCopiarLink();
const rotuloDosPassos = computed(() => {
  if (!passos.value?.comecar) return t(`${VENDA}.VENDER.BOTAO.GUARDAR`);
  return t(
    `${VENDA}.VENDER.BOTAO.${textoDaVenda.value.trim() ? 'VENDER' : 'RESPONDER'}`
  );
});

// No anúncio, a foto e o nome vêm do próprio painel: a gestão do anúncio pode estar desligada.
const cabecalho = computed(() => {
  const anuncio = painel.value?.ad;
  if (!anuncio) return props.post;
  return {
    image_url: anuncio.image_url,
    text: anuncio.name,
  };
});
const topoDoPost = computed(() => ({
  ...cabecalho.value,
  network: network.value,
}));
const nomeDoPost = computed(() => t(`${KEY}.SCREEN.${fromKey.value}`));
// O alto escuro toma o lugar do cabeçalho quando o cuidado está ligado, ou quando não deu para abrir.
const cuidando = computed(() => Boolean(painel.value) && on.value);
const comConexao = computed(
  () => Boolean(estadoDoAviso.value) || Boolean(queda.value)
);
// Sem a caixa da rede, o passo é conectar uma (quem não pode manda o link desta tela).
const SEM_CAIXA = ['no_inbox', ...TRAVAS_DO_INSTAGRAM];
const conectaCaixa = usePermissionGranted('inbox_manage');
const conectarUmaCaixa = () =>
  router.push(accountScopedRoute('settings_inbox_new'));
// A leitura que não veio, por um motivo que não é a conexão.
const naoAbriu = computed(() => {
  if (comConexao.value) return null;
  const codigo = statusDoBloqueio.value;
  if (!erro.value && !codigo) return null;
  if (erro.value === 'acesso')
    return { frase: t(`${KEY}.SCREEN.NO_ACCESS`), apoio: '' };
  const passa = canRetry(codigo);
  return {
    frase: t(`${FILA}.NAO_ABRIU.${passa ? 'TITULO' : 'FALTA'}`),
    apoio: passa
      ? t(
          `${FILA}.NAO_ABRIU.${network.value === 'facebook' ? 'FACEBOOK' : 'INSTAGRAM'}`
        )
      : problemText(codigo),
    tentar: passa,
    conectar: SEM_CAIXA.includes(codigo),
  };
});
// Desligado e sem conseguir ler, primeiro o que trava a leitura; os passos vêm depois.
const travou = computed(
  () => !changing.value && (comConexao.value || Boolean(naoAbriu.value))
);
const comTopo = computed(
  () =>
    !painel.value ||
    travou.value ||
    (on.value && !changing.value) ||
    (vendeAoLigar.value && !passos.value)
);
const voltarPara = computed(() => {
  if (
    doAgente ||
    (cuidando.value && !changing.value && tela.value !== 'painel')
  )
    return t(`${FILA}.VOLTAR`);
  return (
    props.backLabel ||
    t(`${KEY}.SCREEN.${BACK_KEY[props.origin] || 'BACK_POSTS'}`)
  );
});
</script>

<template>
  <section
    ref="raiz"
    data-ia-care-screen
    class="flex w-full flex-col gap-4 md:gap-6"
  >
    <button
      type="button"
      data-ia-back
      class="inline-flex min-h-11 items-center gap-2 self-start rounded-lg border-0 bg-transparent px-1 text-sm font-medium text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="voltarDaqui"
    >
      <span class="i-lucide-arrow-left size-4" aria-hidden="true" />
      {{ voltarPara }}
    </button>

    <p
      v-if="linhaDoAlto && !changing"
      role="status"
      data-ia-recado
      :data-tom="linhaDoAlto.tom"
      class="m-0 flex min-h-12 items-center gap-2 rounded-2xl px-4 py-2 text-base font-medium leading-6 md:px-6"
      :class="TOM[linhaDoAlto.tom][0]"
    >
      <span
        class="size-5 shrink-0"
        :class="TOM[linhaDoAlto.tom][1]"
        aria-hidden="true"
      />
      <span class="min-w-0 flex-1 break-words">{{ linhaDoAlto.texto }}</span>
      <button
        v-if="linhaDoAlto.acao"
        type="button"
        data-venda-recado-acao
        class="-me-2 min-h-11 shrink-0 border-0 bg-transparent px-2 text-base font-semibold text-inherit underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-current"
        @click="linhaDoAlto.acao.tocar()"
      >
        {{ linhaDoAlto.acao.texto }}
      </button>
    </p>

    <header v-if="!comTopo" class="flex items-center gap-4">
      <img
        v-if="cabecalho?.image_url"
        :src="cabecalho.image_url"
        alt=""
        class="size-16 shrink-0 rounded-xl object-cover"
      />
      <span
        v-else
        class="flex size-16 shrink-0 items-center justify-center rounded-xl bg-n-alpha-1"
        aria-hidden="true"
      >
        <span class="size-7" :class="NETWORK_ICON[network]" />
      </span>
      <div class="flex min-w-0 flex-col gap-1">
        <h2
          data-titulo-da-tela
          tabindex="-1"
          class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ $t(`${KEY}.SCREEN.TITLE`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">{{ nomeDoPost }}</p>
        <p
          v-if="cabecalho?.text"
          class="m-0 line-clamp-2 text-sm text-n-slate-12"
        >
          {{ cabecalho.text }}
        </p>
      </div>
    </header>

    <div
      v-if="carregando && !painel"
      data-ia-reading
      role="status"
      aria-busy="true"
      class="flex flex-col gap-4 md:gap-6"
    >
      <TopoDoCuidado
        :frase="$t(`${FILA}.ABRINDO`)"
        :post="topoDoPost"
        :nome="nomeDoPost"
      >
        <div
          class="h-36 rounded-2xl bg-white/[0.06] motion-safe:animate-pulse sm:h-28"
          aria-hidden="true"
        />
      </TopoDoCuidado>
      <div
        class="h-20 rounded-2xl bg-n-alpha-2 motion-safe:animate-pulse"
        aria-hidden="true"
      />
    </div>

    <template v-else>
      <AvisoDoInstagram
        v-if="estadoDoAviso && !(cuidando && tela !== 'painel') && !changing"
        ref="aviso"
        :estado="estadoDoAviso"
        :post="topoDoPost"
        :nome-do-post="nomeDoPost"
        :agente="agente"
        :perfil="reconectar.perfil.value"
        :caixa-id="caixaDoInstagram"
        :faltam="faltavam"
        :indo="reconectar.indo.value"
        :falha="reconectar.falha.value"
        @conectar="conectar('instagram')"
      />
      <TopoDoCuidado
        v-else-if="queda && !(cuidando && tela !== 'painel') && !changing"
        role="alert"
        data-ia-painel-problem
        :data-status="statusDoBloqueio"
        :frase="queda.frase"
        :apoio="queda.apoio"
        :post="topoDoPost"
        :nome="nomeDoPost"
      >
        <BotaoDoTopo
          v-if="queda.botao"
          data-ia-painel-connect
          :texto="queda.botao"
          icone="i-lucide-log-in"
          :indo="entrandoNoFacebook"
          @click="conectar(conexaoQueCaiu)"
        />
        <BotaoDoTopo
          v-else
          data-ia-copiar-link
          :texto="$t(`${FILA}.${copiado ? 'COPIADO' : 'COPIAR'}`)"
          :icone="copiado ? 'i-lucide-check' : 'i-lucide-link'"
          @click="copiar"
        />
      </TopoDoCuidado>
      <TopoDoCuidado
        v-else-if="naoAbriu && !(cuidando && tela !== 'painel') && !changing"
        role="alert"
        data-ia-error
        :data-status="statusDoBloqueio"
        :frase="naoAbriu.frase"
        :apoio="naoAbriu.apoio"
        :post="topoDoPost"
        :nome="nomeDoPost"
      >
        <template v-if="naoAbriu.conectar" #default>
          <BotaoDoTopo
            v-if="conectaCaixa"
            data-ia-conectar-caixa
            :texto="$t(`${FILA}.NAO_ABRIU.CONECTAR`)"
            @click="conectarUmaCaixa"
          />
          <BotaoDoTopo
            v-else
            data-ia-copiar-link
            :texto="$t(`${FILA}.${copiado ? 'COPIADO' : 'COPIAR'}`)"
            :icone="copiado ? 'i-lucide-check' : 'i-lucide-link'"
            @click="copiar"
          />
        </template>
        <template v-else-if="naoAbriu.tentar" #default>
          <BotaoDoTopo
            data-ia-tentar
            :texto="$t(`${KEY}.SCREEN.RETRY`)"
            icone="i-lucide-refresh-cw"
            :indo="carregando"
            @click="!carregando && carregar()"
          />
        </template>
      </TopoDoCuidado>

      <template v-if="painel">
        <VenderNoPost
          v-if="on && !changing && canManage && tela === 'vender'"
          :key="target.id"
          v-model="textoDaVenda"
          :nome="venda.nome"
          :quem-entra="venda.quemEntra"
          :vende="venda.vende"
          ligado
          :pausado="painel.care === 'paused'"
          :estado="venda.estado"
          :motivo="venda.motivo"
          :indo="salvando"
          :avisa-compra="avisos.avisos?.wants !== false"
          :exemplo="venda.exemplo"
          :post="topoDoPost"
          :nome-do-post="nomeDoPost"
          @comecar="guardarVenda"
          @tentar="venda.tentarAgora"
          @cancelar="cancelarVenda"
          @parar="pararVenda"
          @viu="venda.viu"
        />
        <QuandoTeAvisa
          v-else-if="on && !changing && tela === 'avisos'"
          :nome="venda.nome"
          :avisos="avisos"
          @onde="irPara('onde')"
        />
        <PedidoDeAviso
          v-else-if="on && !changing && tela === 'onde'"
          mudando
          :nome="venda.nome"
          :avisos="avisos"
          :post="topoDoPost"
          :nome-do-post="nomeDoPost"
          @pronto="disseOnde"
        />
        <CuidarAjustes
          v-else-if="on && !changing && canManage && tela !== 'painel'"
          :data="naTela"
          :post="topoDoPost"
          :nome-do-post="nomeDoPost"
          :agente="agente"
          :nomes-de="nomesDe"
          :no-anuncio="origin === 'anuncio'"
          :responde-aqui="respondeAqui"
          :link-do-post="post?.link || ''"
          :outros="tela === 'outros'"
          :venda="venda"
          :avisos="avisos"
          :busy="salvando"
          @mudar="qual => change(qual === 'mensagem' ? 'mensagem' : null)"
          @pausar="pause"
          @voltar-a-cuidar="resume"
          @outros="irPara('outros')"
          @fazer="fazer"
          @na-rede="foiParaARede = true"
          @mostrar="mostrarNoPost"
          @vender="abrirVender"
          @avisos="
            irPara(
              avisos.ligados.length && !avisos.temOnde && avisos.daParaEscolher
                ? 'onde'
                : 'avisos'
            )
          "
        />
        <template v-else-if="on && !changing">
          <CuidarLigado
            :data="naTela"
            :post="topoDoPost"
            :nome-do-post="nomeDoPost"
            :agente="agente"
            :nomes-de="nomesDe"
            :can-manage="canManage"
            :responde-aqui="respondeAqui"
            :link-do-post="post?.link || ''"
            :no-anuncio="origin === 'anuncio'"
            :indo="aCaminho"
            :nao-sairam="naoSairam"
            :mandando-de-novo="mandandoDeNovo"
            :busy="salvando"
            :sem-saida="semSaida"
            :sem-topo="comConexao || Boolean(naoAbriu)"
            :venda="venda"
            :avisos="avisos"
            :pedindo-aviso="pedindoAviso"
            :aviso-pronto="avisoPronto"
            @fazer="fazer"
            @na-rede="foiParaARede = true"
            @voltar-a-cuidar="resume"
            @escolher="change()"
            @abrir-agente="abrirOAgente"
            @abrir-agentes="abrirAgentes"
            @outros="irPara('outros')"
            @ajustes="irPara('ajustes')"
            @vender="abrirVender"
            @quiseram="verQuemQuis"
            @pedir-aviso="pedirAviso"
            @aviso-pronto="disseOnde"
            @tirar-do-direct="tirarDoDirect"
            @por-de-volta="porDeVolta"
          />
          <AvisoRedeQueFaltou
            :network-status="networkStatus"
            pode-tentar
            :carregando="carregando"
            @tentar="carregar"
          />
        </template>

        <template v-else-if="travou" />
        <div
          v-else-if="!canManage"
          data-ia-off-readonly
          class="flex flex-col gap-2 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
        >
          <p class="m-0 text-base font-semibold leading-6 text-n-slate-12">
            {{ $t(`${KEY}.SCREEN.OFF_READONLY.TITLE`) }}
          </p>
          <p class="m-0 text-sm leading-6 text-n-slate-11">
            {{ $t(`${KEY}.SCREEN.OFF_READONLY.TEXT`) }}
          </p>
        </div>

        <template v-else>
          <AvisoRedeQueFaltou
            :network-status="networkStatus"
            pode-tentar
            :carregando="carregando"
            @tentar="carregar"
          />
          <VenderNoPost
            v-if="vendeAoLigar && !passos"
            :key="`vender-${target.id}`"
            v-model="textoDaVenda"
            :nome="venda.nome"
            :quem-entra="venda.quemEntra"
            :estado="venda.estado"
            :motivo="venda.motivo"
            :indo="ligando || salvando"
            :avisa-compra="avisos.avisos?.wants !== false"
            :primeira="primeiraMensagem"
            :exemplo="venda.exemplo"
            :post="topoDoPost"
            :nome-do-post="nomeDoPost"
            @comecar="comecarNovo"
            @tentar="venda.tentarAgora"
            @cancelar="cancelarVenda"
            @primeira="mudarAPrimeira"
            @viu="venda.viu"
          />
          <CuidarDono
            v-else-if="vendeAoLigar"
            :key="`passos-${target.id}`"
            class="max-w-3xl"
            :data="comoPainel(painel, cuidadoNovo())"
            :preview="previa"
            :promise="promessa"
            :photo="comFoto ? foto : null"
            :fix-photo="comFoto ? corrigirFoto : null"
            :no-anuncio="origin === 'anuncio'"
            changing
            :abrir-em="passos.em"
            :retomando="passos.retomando"
            :rotulo="rotuloDosPassos"
            :saving="salvando || ligando"
            @done="guardarPassos"
            @leave="fecharPassos"
            @criar="guardarParaAVolta"
          />
          <CuidarDono
            v-else
            :key="`${target.id}-${changing}`"
            class="max-w-3xl"
            :data="painel"
            :preview="previa"
            :draft="target.kind === 'post' ? rascunho : null"
            :promise="promessa"
            :photo="comFoto ? foto : null"
            :fix-photo="comFoto ? corrigirFoto : null"
            :no-anuncio="origin === 'anuncio'"
            :changing="changing"
            :abrir-em="abrirEm"
            :can-send-old="canSendOld"
            :saving="salvando"
            @done="finishDono"
            @leave="leaveChanges"
          />
        </template>
      </template>
    </template>

    <ResponderComentario
      v-if="respondendo"
      :key="respondendo.id"
      v-model="resposta"
      :item="respondendo"
      :nome="nomesDe(respondendo).Nome"
      :estado="estadoDaResposta"
      :pode-mandar="Boolean(respondendo.can_send_private)"
      :pede-o-direct="pedeODirect"
      :no-anuncio="origin === 'anuncio'"
      @fechar="fecharResposta"
      @enviar="enviarResposta"
      @conferir="conferirResposta"
      @entrar="entrarEEnviar"
      @mandar="mandarDaResposta"
    />
    <MandarNoPrivado
      v-if="paraQuemMandar"
      :key="aMandar.id || 'todos'"
      v-model="escritaSemMaterial"
      :data="painel"
      :item="paraQuemMandar"
      :nome="nomesDe(paraQuemMandar).Nome"
      :pessoas="aMandar.todos ? recebemJuntas.length : 0"
      :falta-o-material="esperaOMaterial(paraQuemMandar) && faltaMaterial"
      :retomar-o-texto="mudouOTexto"
      :agente="agente"
      :indo="mandando"
      :erro="falhouAoMandar"
      @fechar="fecharMandar"
      @colocar="porOMaterial"
      @mandar="confirmarMandar"
    />
  </section>
</template>
