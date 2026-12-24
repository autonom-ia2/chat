<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { SESSION_STORAGE_KEYS } from 'dashboard/constants/sessionStorage';
import SessionStorage from 'shared/helpers/sessionStorage';
import Button from 'dashboard/components-next/button/Button.vue';
import FotoDoPost from './FotoDoPost.vue';
import RespostaDoFio from './RespostaDoFio.vue';
import AjustesDoFim from './AjustesDoFim.vue';
import AvisoSemPrivado from './AvisoSemPrivado.vue';
import OQueNaoRespondo from './OQueNaoRespondo.vue';
import PassoModo from './PassoModo.vue';
import ExemploNoComentario from './ExemploNoComentario.vue';
import PassoEntrega from './PassoEntrega.vue';
import ArquivoELink from './ArquivoELink.vue';
import MensagemFinal from './MensagemFinal.vue';
import CaminhoNoDirect from './CaminhoNoDirect.vue';
import {
  CONVITE,
  DIRETO,
  FRASE_LIMIT,
  SO_SEGUIDOR,
  TEXTOS,
  enderecoDoLink,
  longoParaBotao,
  temLinkNoTexto,
} from './caminhoDoPrivado';
import {
  NO_COMENTARIO,
  NO_PRIVADO,
  comEscolhido,
  podeSeguir,
  soComeca,
} from './quemResponde';
import { FOR_WHOM_LIMIT, FRASE_DO_DONO_LIMIT } from './useCuidado';
import { privadoLongoDemais } from 'dashboard/helper/privadoDoInstagram';
import MaterialDoPost from 'dashboard/routes/dashboard/autonomia/agentes/components/doPost/MaterialDoPost.vue';

// Comentários que viram cliente (#2212), com o dono escolhendo onde a IA responde (#3306): no comentário, no privado ou nos
// dois. Cada passo tem uma ação: o que fazer e quem responde → se pede para seguir (só no privado do Instagram) → a mensagem
// do privado, com arquivo e link (só com o privado) → como fica, com comentários do post (a Prévia do servidor), e "Ligar".
// Seguir é sempre escolha do dono: o recomendado convida sem travar ninguém (PassoEntrega). O resto já vem pronto e muda na
// última tela (OQueNaoRespondo e AjustesDoFim). Não há palavra-gatilho: o modelo lê cada comentário e decide (nunca lista de
// palavras, regra do Rodrigo de 20/09).
// No Facebook, o privado pelo Messenger só sai na Página com a pages_messaging concedida pela Meta (#2307; o servidor
// decide): com `private_available` false, só dá para responder no comentário, e a opção do privado diz o que falta.
// A mensagem do dono e a frase continuam: são o que vai no privado quando o agente não pode escrever.
const props = defineProps({
  // O Painel do servidor: message, para_quem, phrases, private_available, unanswered, modes, responders, agents e, com a
  // escrita, writes, temas, assunto_proibido e tom. Como o privado chega (#3306): follow_available, delivery, invite_text,
  // path_texts, button e file.
  data: { type: Object, required: true },
  // async (paraQuem, escrita, quem, mensagem) => Prévia ({ recebe, nao, dono, publico }) ou null quando não deu para ler.
  preview: { type: Function, required: true },
  // async () => o começo da mensagem escrito pela IA a partir da legenda do post, ou '' (Rascunho). Só no post do Seus
  // posts; sem ele (o anúncio), a mensagem abre vazia.
  draft: { type: Function, default: null },
  // #4039: async () => o post promete mandar algo a quem comentar? true, false ou null (não deu para perguntar).
  promise: { type: Function, default: null },
  // #2454, com a flag meta_ads_comentarios_ia: async () => a leitura da foto do post ("O que eu vi na foto") e
  // async texto => a correção do dono. Sem elas, o passo da mensagem fica sem a foto.
  photo: { type: Function, default: null },
  fixPhoto: { type: Function, default: null },
  noAnuncio: { type: Boolean, default: false },
  changing: { type: Boolean, default: false },
  // #3442: 'material' abre já no passo do "Arquivo para eu ler". #4039: NO_PRIVADO abre com o privado já marcado; 'mensagem', no passo
  // da mensagem, para pôr o arquivo ou o link que falta.
  abrirEm: { type: String, default: null },
  canSendOld: { type: Boolean, default: false },
  saving: { type: Boolean, default: false },
  // #4010: voltou de criar um agente, tendo criado ou não: o que ela já montou continua aqui.
  retomando: { type: Boolean, default: false },
  // #4010: o que o botão do fim faz, quando não é ligar nem guardar ("Começar a vender").
  rotulo: { type: String, default: '' },
});

// `criar`: ela vai sair para criar um agente (#4010: quem abriu guarda o que é dele).
const emit = defineEmits(['done', 'leave', 'criar']);

const { t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.DONO';
const RULES_MORE = ['SEVEN_DAYS', 'LIVE', 'REQUESTS'];

// O servidor não monta frase: o cuidado novo vem sem nenhuma, e a tela começa com a padrão, no idioma dela.
const phrases = computed(() =>
  props.data.phrases?.length
    ? props.data.phrases
    : [t('META_ADS_COMMENTS_AI.DONO.SEE.PHRASE_DEFAULT')]
);
const step = ref(1);
// Onde a IA responde. O cuidado novo começa com tudo o que a rede deixa.
const privadoLiberado = computed(() => props.data.private_available !== false);
const liberados = lista =>
  lista.filter(modo => modo !== NO_PRIVADO || privadoLiberado.value);
const guardados = liberados(props.data.modes || []);
const modos = ref(
  guardados.length ? guardados : liberados([NO_COMENTARIO, NO_PRIVADO])
);
// Quem vem do "Ligar o envio no privado" não escolhe de novo: ele já chega marcado, e a tela diz o que falta.
const vemLigar = props.abrirEm === NO_PRIVADO && privadoLiberado.value;
if (vemLigar && !modos.value.includes(NO_PRIVADO))
  modos.value = [...modos.value, NO_PRIVADO];
// Quem responde: o escolhido pelo dono, ou ninguém (vale o agente da caixa). Agentes traz para cá com `agente` e `modos`:
// quem pediu a um agente que já existe para cuidar deste post, ou quem acabou de criar um (`novo`). O endereço vale uma
// vez só: da próxima, vale o que foi gravado.
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { agente: deAgentes, novo, modos: marcados, ...semVolta } = route.query;
if (deAgentes) router.replace({ query: semVolta });
if (deAgentes && marcados) modos.value = liberados(marcados.split(','));
// Ele só é escolhido quando já pode responder: a lista do servidor diz quem pode.
const agenteTrazido = props.data.agents?.find(
  agente => agente.id === Number(deAgentes)
);
const agenteCriado = novo ? agenteTrazido : null;
const trazidoParado = Boolean(deAgentes && !agenteTrazido);
const agenteEscolhido = ref(
  agenteTrazido?.id ||
    props.data.responders?.find(rede => rede.escolhido)?.agente?.id ||
    null
);
// Quem volta da criação já escolheu o que fazer e quem responde: começa no passo seguinte.
if (agenteCriado && modos.value.includes(NO_PRIVADO)) step.value = 2;
const quemResponde = computed(() =>
  comEscolhido(
    props.data.responders || [],
    props.data.agents || [],
    agenteEscolhido.value
  )
);
// Quem continua a conversa depois da primeira mensagem, quando o escolhido não atende o privado.
const tudoNumaSo = computed(() => {
  const rede = quemResponde.value.find(soComeca);
  if (!rede) return t(`${KEY}.WHAT.ALL_IN_ONE`);
  return rede.direct
    ? t(`${KEY}.WHAT.ALL_IN_ONE_DIRECT`, { direct: rede.direct.name })
    : t(`${KEY}.WHAT.ALL_IN_ONE_YOURS`);
});
const noComentario = computed(() => modos.value.includes(NO_COMENTARIO));
const noPrivado = computed(() => modos.value.includes(NO_PRIVADO));
// O passo de seguir só existe onde dá para convidar e ver quem segue: no Instagram.
const comEntrega = computed(
  () => noPrivado.value && Boolean(props.data.follow_available)
);
const passos = computed(() =>
  [
    'modo',
    comEntrega.value && 'entrega',
    noPrivado.value && 'what',
    'see',
  ].filter(Boolean)
);
const total = computed(() => passos.value.length);
// #3442: o passo em que fica o "Arquivo para eu ler" (com mensagem no privado, o dela; sem, o último).
const passoDoMaterial = computed(
  () => passos.value.indexOf(noPrivado.value ? 'what' : 'see') + 1
);
if (props.abrirEm === 'material') step.value = passoDoMaterial.value;
if (props.abrirEm === 'mensagem' && noPrivado.value)
  step.value = passos.value.indexOf('what') + 1;
const passo = computed(() => passos.value[step.value - 1]);
// Como a frase padrão, os textos prontos acompanham o idioma que chega depois, enquanto o dono não os trocou.
const comPadrao = (gravado, padrao) => {
  const valor = ref(gravado || padrao());
  watch(padrao, (nova, antiga) => {
    if (valor.value === antiga) valor.value = nova;
  });
  return valor;
};
const entrega = ref(props.data.delivery || CONVITE);
const soSeguidor = computed(
  () => comEntrega.value && entrega.value === SO_SEGUIDOR
);
const comConvite = computed(
  () => comEntrega.value && entrega.value === CONVITE
);
const convitePadrao = () => t('META_ADS_COMMENTS_AI.ENTREGA.INVITE_DEFAULT');
const convite = comPadrao(props.data.invite_text, convitePadrao);
// Campo vazio ao sair volta ao texto pronto: o convite escolhido nunca vai em branco.
const conferirConvite = () => {
  if (!convite.value.trim()) convite.value = convitePadrao();
};
const textosPadrao = computed(() =>
  Object.fromEntries(
    TEXTOS.map(campo => [
      campo,
      t(`META_ADS_COMMENTS_AI.CAMINHO.DEFAULTS.${campo.toUpperCase()}`),
    ])
  )
);
const textosDoCaminho = ref({
  ...textosPadrao.value,
  ...props.data.path_texts,
});
watch(textosPadrao, (novos, antigos) => {
  textosDoCaminho.value = Object.fromEntries(
    Object.entries(textosDoCaminho.value).map(([campo, texto]) => [
      campo,
      texto === antigos[campo] ? novos[campo] : texto,
    ])
  );
});
// O que vai junto da mensagem: o link num botão e um arquivo de qualquer tipo.
const comLink = ref(Boolean(props.data.button));
const link = ref(props.data.button?.url || '');
const tituloDoLink = comPadrao(props.data.button?.title, () =>
  t('META_ADS_COMMENTS_AI.BOTAO.DEFAULT')
);
const arquivo = ref(props.data.file || null);
const enviando = ref(false);
const botao = computed(() => {
  const url = enderecoDoLink(link.value);
  if (!comLink.value || !url) return null;
  return {
    title: tituloDoLink.value.trim() || t('META_ADS_COMMENTS_AI.BOTAO.DEFAULT'),
    url,
  };
});
const arquivoELink = ref(null);
const message = ref(props.data.message || '');
// O post prometeu algo: a tela pede o arquivo ou o link pelo nome.
const prometido = ref(vemLigar || props.abrirEm === 'mensagem');
const soTextoNoPasso = computed(() =>
  prometido.value ? 'PROMISED_MISSING' : 'ONLY_TEXT'
);
const soTexto = computed(
  () =>
    !arquivo.value &&
    !enviando.value &&
    !comLink.value &&
    !temLinkNoTexto(message.value)
);
// O cuidado novo já começa com quem quer o que o post oferece; o dono muda na última tela. Como a frase padrão, ele
// acompanha o idioma que chega depois, enquanto o dono não o trocou.
const forWhomDefault = computed(() =>
  t('META_ADS_COMMENTS_AI.DONO.WHO.DEFAULT')
);
const forWhom = ref(props.data.para_quem || forWhomDefault.value);
watch(forWhomDefault, (nova, antiga) => {
  if (forWhom.value === antiga) forWhom.value = nova;
});
const writes = computed(() => Boolean(props.data.writes));
// O cuidado novo começa com a oferta marcada, como a frase acima; o que já tem "para quem" começa com os temas dele.
const temasIniciais = () => {
  if (props.data.temas?.length) return [...props.data.temas];
  return props.data.para_quem ? [] : ['offer'];
};
const temas = ref(temasIniciais());
const naoFalo = ref(props.data.assunto_proibido || '');
const tom = ref(props.data.tom || '');
const escrita = () =>
  writes.value
    ? { assuntoProibido: naoFalo.value.trim(), tom: tom.value.trim() }
    : undefined;
const quem = () => ({
  modes: [...modos.value],
  agent_id: agenteEscolhido.value,
});
const phrase = ref(phrases.value[0] || '');
const editingPhrase = ref(!phrase.value);
// A padrão muda com o idioma, que pode chegar depois de abrir a tela (endereço aberto direto): enquanto o dono não a
// trocou, a frase acompanha.
watch(phrases, (novas, antigas) => {
  if (phrase.value === antigas[0]) phrase.value = novas[0] || '';
});
const heading = ref(null);
// A mensagem do cuidado novo já vem com um começo escrito a partir do post. Enquanto a
// IA escreve, o campo espera; o que o dono digitar nesse meio tempo não é trocado. Sem começo, ou sem resposta em
// DRAFT_TIMEOUT_MS, o campo fica vazio, com o texto de sempre.
const DRAFT_TIMEOUT_MS = 15000;
const writing = ref(false);
const suggested = ref(false);
// Quem sai para criar um agente e volta acha tudo como deixou (guardado nesta aba, vale uma vez). Na mudança, só na volta
// da criação: sem ela, vale o que está gravado.
const montado = {
  message,
  suggested,
  forWhom,
  temas,
  naoFalo,
  tom,
  phrase,
  entrega,
  convite,
  textosDoCaminho,
  comLink,
  link,
  tituloDoLink,
  arquivo,
};
const GUARDADO = `${SESSION_STORAGE_KEYS.CUIDAR_COMENTARIOS}:${route.path}:${props.changing}`;
const deAntes = SessionStorage.get(GUARDADO);
SessionStorage.remove(GUARDADO);
if (deAntes && (deAgentes || props.retomando || !props.changing))
  Object.entries(deAntes).forEach(([campo, valor]) => {
    montado[campo].value = valor;
  });
const criarAgente = () => {
  emit('criar');
  SessionStorage.set(
    GUARDADO,
    Object.fromEntries(
      Object.entries(montado).map(([campo, { value }]) => [campo, value])
    )
  );
  const { fullPath } = router.resolve({
    path: route.path,
    query: { ...semVolta, modos: modos.value.join(',') },
  });
  router.push(
    accountScopedRoute(
      'autonomia_agents_builder',
      {},
      {
        comentarios: route.params.postId || route.params.adId,
        perfil: semVolta.perfil,
        volta: fullPath,
      }
    )
  );
};
const draftOrTimeout = () => {
  let timer;
  const timeout = new Promise(resolve => {
    timer = setTimeout(() => resolve(''), DRAFT_TIMEOUT_MS);
  });
  return Promise.race([props.draft(), timeout]).finally(() =>
    clearTimeout(timer)
  );
};
const pedirRascunho = async () => {
  if (!props.draft || !privadoLiberado.value) return;
  if (writing.value || message.value.trim()) return;
  writing.value = true;
  let texto = '';
  try {
    texto = await draftOrTimeout();
  } finally {
    writing.value = false;
  }
  if (!texto || message.value.trim()) return;
  message.value = texto;
  suggested.value = true;
};
onMounted(() => {
  if (!props.changing || vemLigar) pedirRascunho();
});
// A Prévia do último passo, lida de novo a cada vez que o passo abre (o "para quem" pode ter mudado).
const examples = ref(null);
const loadingExamples = ref(false);
const examplesFailed = ref(false);

const esperando = computed(() => loadingExamples.value && !examples.value);
// Com o convite, ele vai no fim da mesma mensagem: o primeiro privado de um comentário é um só.
const comOConvite = texto =>
  comConvite.value ? `${texto}\n\n${convite.value.trim()}` : texto;
const dm = computed(() => comOConvite(message.value.trim()));
// A Meta aceita até 1000 bytes (UTF-8) no texto do privado: acento e emoji ocupam mais de um byte, então a conta é em
// bytes, não em letras (dashboard/helper/privadoDoInstagram). Com botão (o do link, o do arquivo ou o do perfil), ela aceita
// 640 letras.
const tooLong = computed(
  () =>
    privadoLongoDemais(dm.value) ||
    ((comConvite.value || comLink.value || Boolean(arquivo.value)) &&
      longoParaBotao(dm.value))
);
const forWhomTooLong = computed(
  () => forWhom.value.trim().length > FOR_WHOM_LIMIT
);
// Sem a Prévia (falhou), o cartão de quem recebe aparece como exemplo, com o aviso de que não deu para ler.
const recebe = computed(() => {
  if (examples.value?.recebe) return examples.value.recebe;
  return examplesFailed.value ? { sample: true } : null;
});
const nao = computed(() => examples.value?.nao || null);
// #2458: o comentário sobre o assunto proibido, que fica com o dono.
const dono = computed(() => examples.value?.dono || null);
// #4039: quem pediu o que o post promete, com o cuidado só no comentário.
const material = computed(() =>
  noPrivado.value ? null : examples.value?.material || null
);
// O que a IA escreveria para o comentário que recebe; sem isso (frases fixas), a mensagem e a frase do dono.
const written = computed(() => recebe.value?.written || null);
const keptForOwner = computed(() => Boolean(recebe.value?.kept_for_owner));
// #2454: a resposta dentro de um comentário, com a flag meta_ads_comentarios_ia. A Meta decide se aceita o privado em resposta: a
// tela não o promete.
const resposta = computed(() => examples.value?.resposta || null);
const sample = computed(() => Boolean(recebe.value?.sample));
// O comentário de cima aparece uma vez só: quando ele é um dos exemplos, a resposta vai dentro do cartão dele ('recebe'
// ou 'nao'); senão (null), num cartão próprio, com o de cima como contexto, sem selo.
const respostaDentroDe = computed(() => {
  const id = resposta.value?.parent?.id;
  if (!id) return null;
  if (!sample.value && recebe.value?.id === id) return 'recebe';
  return nao.value?.id === id ? 'nao' : null;
});
const handle = comment =>
  comment.network === 'facebook' ? comment.author : `@${comment.author}`;
// Só no comentário, o que é do privado volta como estava guardado: o dono não viu nem decidiu nada dele agora.
const doPrivado = () =>
  noPrivado.value
    ? {
        message: message.value.trim(),
        paraQuem: forWhom.value.trim(),
        phrase: phrase.value.trim() || phrases.value[0] || '',
      }
    : {
        message: props.data.message || '',
        paraQuem: props.data.para_quem || '',
        phrase: '',
      };
// Só o que está valendo: os textos de um jeito que o dono não escolheu ficam como estavam. O arquivo vai quando mudou.
const comoEntrego = () => {
  if (!noPrivado.value) return undefined;
  const { blobId } = arquivo.value || {};
  return {
    delivery: comEntrega.value ? entrega.value : DIRETO,
    ...(comConvite.value && { invite_text: convite.value.trim() }),
    ...(soSeguidor.value && { path_texts: textosDoCaminho.value }),
    button: botao.value,
    ...((blobId || !arquivo.value) && { file: blobId || null }),
  };
};
const values = () => ({
  ...doPrivado(),
  escrita: writes.value
    ? {
        temas: [...(noPrivado.value ? temas.value : props.data.temas || [])],
        ...escrita(),
      }
    : undefined,
  quem: quem(),
  entrega: comoEntrego(),
  // O arquivo inteiro, para reabrir os passos antes de guardar (#4010).
  arquivo: (noPrivado.value && arquivo.value) || undefined,
});

// A Prévia classifica comentários com a IA: sem resposta em PREVIEW_TIMEOUT_MS, o último passo cai no "não deu para ler", em
// vez de girar para sempre. Voltar e abrir o passo de novo lê outra vez: só a resposta da leitura mais nova vale.
const PREVIEW_TIMEOUT_MS = 20000;
let examplesRead = 0;
const previewOrTimeout = paraQuem => {
  let timer;
  const timeout = new Promise(resolve => {
    timer = setTimeout(() => resolve(null), PREVIEW_TIMEOUT_MS);
  });
  return Promise.race([
    props.preview(
      paraQuem,
      escrita(),
      { ...quem(), ...comoEntrego() },
      noPrivado.value ? message.value.trim() : undefined
    ),
    timeout,
  ]).finally(() => clearTimeout(timer));
};
// `manter`: os exemplos ficam na tela enquanto a IA escreve de novo.
const loadExamples = async ({ manter = false } = {}) => {
  examplesRead += 1;
  const mine = examplesRead;
  if (!manter) examples.value = null;
  examplesFailed.value = false;
  loadingExamples.value = true;
  const result = await previewOrTimeout(forWhom.value.trim());
  if (mine !== examplesRead) return;
  loadingExamples.value = false;
  examples.value = result;
  examplesFailed.value = !result;
};
// #4039: quem deixa o cuidado só no comentário é avisado antes de guardar (AvisoSemPrivado). A pergunta vai uma vez; sem resposta, a
// próxima abertura do passo pergunta de novo.
const promete = ref(null);
let perguntando = false;
const verSePromete = async () => {
  if (!props.promise || promete.value !== null || perguntando) return;
  perguntando = true;
  promete.value = await props.promise();
  perguntando = false;
};
const naFila = computed(() => {
  if (!props.data.modes?.includes(NO_PRIVADO)) return 0;
  const { waiting = 0, retrying = [] } = props.data.queue || {};
  return waiting + retrying.length;
});
const desligaComFila = computed(
  () => !noPrivado.value && privadoLiberado.value && naFila.value > 0
);
// #3442: aberto direto no material, a Prévia do último passo carrega como se tivesse chegado pelo Continuar.
onMounted(() => {
  if (props.abrirEm !== 'material' || passo.value !== 'see') return;
  loadExamples();
  verSePromete();
});

const textoDoPasso = computed(() => (suggested.value ? 'SUGGESTED' : 'TEXT'));
const regraDaVez = computed(() => {
  if (!soSeguidor.value) return `${KEY}.RULES.ONCE`;
  return `META_ADS_COMMENTS_AI.CAMINHO.RULES.${props.noAnuncio ? 'ONCE_AD' : 'ONCE'}`;
});
const go = async next => {
  step.value = next;
  editingPhrase.value = !phrase.value.trim();
  if (passo.value === 'see') {
    loadExamples();
    if (!noPrivado.value) verSePromete();
  }
  await nextTick();
  heading.value?.focus();
};
const canGoOn = computed(() => {
  if (passo.value === 'modo')
    return (
      modos.value.length > 0 &&
      podeSeguir(quemResponde.value, noComentario.value)
    );
  if (passo.value === 'entrega') return true;
  return Boolean(message.value.trim() && !tooLong.value && !enviando.value);
});
// "Continuar" não apaga por falta do link: ele leva até o campo e diz o que falta.
const avancar = () => {
  if (passo.value === 'what' && comLink.value && !botao.value) {
    arquivoELink.value?.mostrarErro();
    return;
  }
  go(step.value + 1);
};
// Do aviso do último passo. O privado que já estava ligado volta como era, e a tela continua no fim; o que nunca foi, abre o primeiro passo
// que falta, dizendo o que já foi feito.
const ligouNoPasso = ref(null);
const ligarOPrivado = () => {
  const estavaLigado = desligaComFila.value;
  modos.value = [...modos.value, NO_PRIVADO];
  if (estavaLigado) {
    go(total.value);
    return;
  }
  prometido.value = true;
  pedirRascunho();
  go(2);
  ligouNoPasso.value = passo.value;
};
const seguirSoNoPrivado = () => {
  modos.value = [NO_PRIVADO];
  go(step.value + 1);
};
const caminhoLongo = computed(
  () =>
    soSeguidor.value &&
    Object.values(textosDoCaminho.value).some(texto => longoParaBotao(texto))
);
// Mudar um cuidado pausado: o botão principal guarda e volta a cuidar; guardar sem ligar é a segunda opção (#3314).
const pausado = computed(() => props.changing && props.data.care === 'paused');
// No celular, com os dois botões de guardar, "Passo anterior" vai embaixo, ao lado do botão redondo do menu.
const doisNoFim = computed(() => pausado.value && step.value === total.value);
// O texto comprido do botão também ocupa a linha toda.
const rotuloLongo = computed(
  () => desligaComFila.value && step.value === total.value
);
const linhaToda = computed(() => doisNoFim.value || rotuloLongo.value);
const rotuloDoFim = computed(() => {
  if (props.rotulo) return props.rotulo;
  if (pausado.value) return t('META_ADS_COMMENTS_AI.ON.SAVE_AND_RESUME');
  if (desligaComFila.value)
    return t('META_ADS_COMMENTS_AI.SEM_PRIVADO.QUEUE.SAVE');
  return props.changing
    ? t('META_ADS_COMMENTS_AI.ON.SAVE_CHANGES')
    : t(`${KEY}.START`);
});
const canStart = computed(
  () =>
    (!noPrivado.value || Boolean(forWhom.value.trim())) &&
    !forWhomTooLong.value &&
    naoFalo.value.trim().length <= FRASE_DO_DONO_LIMIT &&
    tom.value.trim().length <= FRASE_DO_DONO_LIMIT &&
    Boolean(phrase.value.trim() || phrases.value[0]) &&
    !caminhoLongo.value &&
    !props.saving
);
const LINK =
  'min-h-11 w-fit rounded-lg border-0 bg-transparent px-2 text-start text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand';
const FIELD =
  '!mb-0 w-full resize-none rounded-xl bg-n-solid-1 px-3 py-2 text-base leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand';
</script>

<template>
  <section
    data-ia-dono
    :data-ia-dono-step="step"
    class="flex flex-col gap-5 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
  >
    <div class="flex flex-col gap-2">
      <div
        class="flex gap-1.5"
        role="progressbar"
        :aria-valuenow="step"
        aria-valuemin="1"
        :aria-valuemax="total"
        :aria-label="$t(`${KEY}.STEP`, { step, total })"
      >
        <span
          v-for="bar in total"
          :key="bar"
          class="h-1.5 flex-1 rounded-full"
          :class="bar <= step ? 'bg-n-brand' : 'bg-n-alpha-2'"
        />
      </div>
      <p class="m-0 text-sm font-medium text-n-slate-11">
        {{ $t(`${KEY}.STEP`, { step, total }) }}
      </p>
    </div>

    <p
      v-if="agenteCriado && step === 2"
      data-ia-dono-criado
      role="status"
      class="m-0 flex items-start gap-2 rounded-xl bg-n-teal-3 px-4 py-3 text-sm font-medium leading-6 text-n-teal-12"
    >
      <span class="i-lucide-check mt-1 size-4 shrink-0" aria-hidden="true" />
      {{
        $t('META_ADS_COMMENTS_AI.QUEM.CREATED', {
          name: agenteCriado.name,
        })
      }}
    </p>
    <p
      v-if="ligouNoPasso && ligouNoPasso === passo"
      data-ia-dono-ligou
      role="status"
      class="m-0 flex items-start gap-2 rounded-xl bg-n-blue-2 px-4 py-3 text-sm font-medium leading-6 text-n-slate-12 ring-1 ring-inset ring-n-blue-4"
    >
      <span
        class="i-lucide-info mt-1 size-4 shrink-0 text-n-blue-11"
        aria-hidden="true"
      />
      {{
        $t(
          `META_ADS_COMMENTS_AI.SEM_PRIVADO.TURNED_ON.${passo === 'entrega' ? 'DELIVERY' : 'MESSAGE'}`
        )
      }}
    </p>
    <template v-if="passo === 'modo'">
      <div class="flex flex-col gap-1">
        <h3
          ref="heading"
          tabindex="-1"
          class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ $t('META_ADS_COMMENTS_AI.MODO.TITLE') }}
        </h3>
        <p
          v-if="vemLigar && noPrivado"
          data-ia-dono-privado-marcado
          class="m-0 flex items-start gap-2 text-base font-medium leading-6 text-n-slate-12"
        >
          <span
            class="i-lucide-check mt-1 size-4 shrink-0 text-n-blue-11"
            aria-hidden="true"
          />
          {{ $t('META_ADS_COMMENTS_AI.MODO.PRIVATE_PICKED') }}
        </p>
        <p v-else class="m-0 text-base leading-6 text-n-slate-11">
          {{ $t('META_ADS_COMMENTS_AI.MODO.TEXT') }}
        </p>
      </div>
      <p
        v-if="trazidoParado"
        role="status"
        data-ia-dono-trazido-parado
        class="m-0 flex items-start gap-2 rounded-xl bg-n-amber-2 px-4 py-3 text-sm leading-6 text-n-slate-12 ring-1 ring-inset ring-n-amber-6"
      >
        <span
          class="i-lucide-triangle-alert mt-1 size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        {{
          $t(`META_ADS_COMMENTS_AI.QUEM.${novo ? 'CREATED' : 'CHOSEN'}_STOPPED`)
        }}
      </p>
      <PassoModo
        v-model="modos"
        v-model:escolhido="agenteEscolhido"
        :redes="data.responders"
        :agentes="data.agents"
        :criado="agenteCriado?.id || null"
        :privado-liberado="privadoLiberado"
        :onde="noAnuncio ? 'anuncio' : 'post'"
        :com-arquivo="Boolean(data.writes && data.care_id) && canGoOn"
        @criar="criarAgente"
        @so-privado="seguirSoNoPrivado"
        @so-deste="go(passoDoMaterial)"
      />
    </template>

    <template v-else-if="passo === 'entrega'">
      <div class="flex flex-col gap-1">
        <h3
          ref="heading"
          tabindex="-1"
          class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ $t('META_ADS_COMMENTS_AI.ENTREGA.TITLE') }}
        </h3>
        <p class="m-0 text-base leading-6 text-n-slate-11">
          {{ $t('META_ADS_COMMENTS_AI.ENTREGA.TEXT') }}
        </p>
      </div>
      <PassoEntrega v-model="entrega" :network="data.network" />
    </template>

    <template v-else-if="passo === 'what'">
      <div class="flex flex-col gap-1">
        <h3
          ref="heading"
          tabindex="-1"
          class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
        >
          {{
            soSeguidor
              ? $t('META_ADS_COMMENTS_AI.CAMINHO.WHAT_TITLE')
              : $t(`${KEY}.WHAT.TITLE`)
          }}
        </h3>
        <p
          data-ia-dono-what-text
          class="m-0 text-base leading-6 text-n-slate-11"
        >
          {{ $t(`${KEY}.WHAT.${textoDoPasso}`) }}
        </p>
      </div>
      <p
        v-if="writing"
        data-ia-dono-writing
        role="status"
        class="m-0 flex items-center gap-2 text-sm font-medium text-n-slate-11"
      >
        <span
          class="i-lucide-sparkles size-4 animate-pulse text-n-violet-11"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.WHAT.WRITING`) }}
      </p>
      <!-- O campo cresce com a mensagem (field-sizing): no celular o começo inteiro aparece; acima do teto, rola.
             h-auto: o CSS base do painel fixa textarea em 4rem, e com altura fixa o field-sizing não age. -->
      <textarea
        id="ia-dono-message"
        v-model="message"
        data-ia-dono-message
        :aria-label="$t(`${KEY}.WHAT.TITLE`)"
        :aria-invalid="tooLong"
        :aria-busy="writing"
        :placeholder="writing ? '' : $t(`${KEY}.WHAT.PLACEHOLDER`)"
        :class="[
          FIELD,
          prometido ? 'min-h-[5.5rem]' : 'min-h-[8.5rem]',
          { 'animate-pulse bg-n-alpha-1': writing },
        ]"
        class="h-auto max-h-96 overflow-y-auto [field-sizing:content]"
      />
      <p
        v-if="tooLong"
        role="alert"
        data-ia-dono-too-long
        class="m-0 text-sm font-medium text-n-ruby-11"
      >
        {{ $t(`${KEY}.WHAT.TOO_LONG`) }}
      </p>
      <label
        v-if="comConvite"
        for="ia-dono-convite"
        class="flex flex-col gap-1.5 text-base font-semibold text-n-slate-12"
      >
        {{ $t('META_ADS_COMMENTS_AI.ENTREGA.INVITE_LABEL') }}
        <span class="text-sm font-normal leading-6 text-n-slate-11">
          {{ $t('META_ADS_COMMENTS_AI.ENTREGA.INVITE_HINT') }}
        </span>
        <input
          id="ia-dono-convite"
          v-model="convite"
          data-ia-dono-convite
          type="text"
          :maxlength="FRASE_LIMIT"
          :class="FIELD"
          class="min-h-12 !bg-n-solid-1 font-normal"
          @blur="conferirConvite"
        />
      </label>
      <ArquivoELink
        ref="arquivoELink"
        v-model:aberto="comLink"
        v-model:link="link"
        v-model:titulo="tituloDoLink"
        v-model:arquivo="arquivo"
        v-model:enviando="enviando"
        :message="dm"
        :direto="!soSeguidor"
        :perfil="comConvite"
        :prometido="prometido"
        :no-anuncio="noAnuncio"
      />
      <p v-if="!soSeguidor" class="m-0 text-sm text-n-slate-11">
        {{ tudoNumaSo }}
      </p>
      <FotoDoPost v-if="photo && fixPhoto" :read="photo" :fix="fixPhoto" />
    </template>

    <template v-else>
      <h3
        ref="heading"
        tabindex="-1"
        class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
      >
        {{
          soSeguidor
            ? $t('META_ADS_COMMENTS_AI.CAMINHO.TITLE')
            : $t(`${KEY}.SEE.TITLE`)
        }}
      </h3>

      <AvisoSemPrivado
        v-if="!noPrivado"
        :na-fila="naFila"
        :promete="promete === true"
        :privado-liberado="privadoLiberado"
        :no-anuncio="noAnuncio"
        @ligar="ligarOPrivado"
      />
      <p
        v-if="examplesFailed && (!noPrivado || soSeguidor)"
        role="alert"
        data-ia-dono-examples-failed
        class="m-0 text-sm font-medium text-n-amber-11"
      >
        {{ $t(`${KEY}.SEE.PREVIEW_ERROR`) }}
      </p>
      <template v-if="soSeguidor && !esperando">
        <CaminhoNoDirect
          v-model="textosDoCaminho"
          v-model:phrase="phrase"
          :comment="sample || keptForOwner ? null : recebe"
          :written-comment="keptForOwner ? '' : written?.comment || ''"
          :escrevendo="loadingExamples"
          :no-anuncio="noAnuncio"
          :com-facebook="data.network === 'both'"
          :message="dm"
          :button="botao"
          :file="arquivo"
        />
        <h4
          v-if="dono || keptForOwner"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{ $t('META_ADS_COMMENTS_AI.CAMINHO.OTHERS') }}
        </h4>
      </template>
      <ExemploNoComentario
        v-if="!noPrivado && !esperando"
        :exemplo="examples?.publico || null"
      />

      <div
        v-if="esperando"
        data-ia-dono-examples-loading
        role="status"
        aria-busy="true"
        class="flex flex-col gap-3"
      >
        <p
          class="m-0 flex items-center gap-2 text-sm font-medium text-n-slate-11"
        >
          <span
            class="i-lucide-sparkles size-4 animate-pulse text-n-violet-11"
            aria-hidden="true"
          />
          {{ $t(`${KEY}.SEE.LOADING`) }}
        </p>
        <div class="h-24 animate-pulse rounded-xl bg-n-alpha-2" />
      </div>

      <ol v-else class="m-0 flex list-none flex-col gap-3 p-0">
        <li
          v-if="recebe && noPrivado && (!soSeguidor || keptForOwner)"
          data-ia-dono-example="recebe"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
        >
          <p
            v-if="examplesFailed"
            role="alert"
            data-ia-dono-examples-failed
            class="m-0 text-sm font-medium text-n-amber-11"
          >
            {{ $t(`${KEY}.SEE.PREVIEW_ERROR`) }}
          </p>
          <p class="m-0 text-base leading-6 text-n-slate-12">
            <span
              v-if="!examplesFailed"
              class="block text-sm font-semibold text-n-slate-11"
            >
              {{ sample ? $t(`${KEY}.SEE.SAMPLE`) : handle(recebe) }}
            </span>
            {{ sample ? $t(`${KEY}.SEE.SAMPLE_TEXT`) : recebe.text }}
          </p>
          <!-- Quando o agente não saberia, o selo diz que fica com o dono, nunca "Chamo no privado". -->
          <span
            v-if="keptForOwner"
            data-ia-dono-kept-badge
            class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-amber-3 px-3 py-1 text-sm font-semibold text-n-amber-11"
          >
            <span class="i-lucide-hand size-4" aria-hidden="true" />
            {{ $t(`${KEY}.SEE.OWNER`) }}
          </span>
          <span
            v-else
            class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-teal-3 px-3 py-1 text-sm font-semibold text-n-teal-11"
          >
            <span class="i-lucide-send size-4" aria-hidden="true" />
            {{ $t(`${KEY}.SEE.GETS`) }}
          </span>
          <RespostaDoFio
            v-if="respostaDentroDe === 'recebe'"
            :resposta="resposta"
          />
          <p
            v-if="keptForOwner"
            data-ia-dono-kept
            class="m-0 text-sm leading-6 text-n-slate-11"
          >
            {{ $t(`${KEY}.SEE.KEPT`) }}
          </p>
          <div v-if="written?.comment" class="flex flex-col gap-1.5">
            <p class="m-0 text-sm font-semibold text-n-slate-11">
              {{ $t(`${KEY}.SEE.WRITTEN_COMMENT`) }}
            </p>
            <p
              data-ia-dono-written-comment
              class="m-0 w-fit rounded-2xl rounded-tl-md bg-n-alpha-2 px-4 py-2 text-sm leading-6 text-n-slate-12"
            >
              {{ written.comment }}
            </p>
          </div>
          <div v-if="!keptForOwner" class="flex flex-col gap-1.5">
            <p class="m-0 text-sm font-semibold text-n-slate-11">
              {{ $t(`${KEY}.SEE.${written ? 'WRITTEN_DM' : 'IN_DM'}`) }}
            </p>
            <MensagemFinal
              data-ia-dono-bubble
              :message="written?.dm ? comOConvite(written.dm) : dm"
              :perfil="comConvite"
              :button="botao"
              :file="arquivo"
              direto
              azul
            />
          </div>
          <div
            v-if="!keptForOwner && !written?.comment"
            class="flex flex-col gap-1.5"
          >
            <p class="m-0 text-sm font-semibold text-n-slate-11">
              {{ $t(`${KEY}.SEE.IN_COMMENT`) }}
            </p>
            <div
              v-if="!editingPhrase"
              class="flex flex-wrap items-center gap-2"
            >
              <p
                data-ia-dono-phrase
                class="m-0 rounded-2xl rounded-tl-md bg-n-alpha-2 px-4 py-2 text-sm leading-6 text-n-slate-12"
              >
                {{ phrase }}
              </p>
              <button
                type="button"
                data-ia-dono-phrase-edit
                :class="LINK"
                @click="editingPhrase = true"
              >
                {{ $t(`${KEY}.SEE.PHRASE_EDIT`) }}
              </button>
            </div>
            <div v-else class="flex flex-col gap-2">
              <input
                v-model="phrase"
                type="text"
                data-ia-dono-phrase-field
                :maxlength="FRASE_LIMIT"
                :aria-label="$t(`${KEY}.SEE.IN_COMMENT`)"
                :class="FIELD"
                class="min-h-11"
                @keydown.enter.prevent="editingPhrase = !phrase.trim()"
              />
              <Button
                variant="faded"
                color="slate"
                :label="$t(`${KEY}.SEE.PHRASE_DONE`)"
                :disabled="!phrase.trim()"
                class="!min-h-11 w-fit !rounded-xl"
                @click="editingPhrase = false"
              />
            </div>
          </div>
        </li>
        <li
          v-if="nao && respostaDentroDe === 'nao'"
          data-ia-dono-example="nao"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
        >
          <p class="m-0 text-base leading-6 text-n-slate-12">
            <span class="block text-sm font-semibold text-n-slate-11">
              {{ handle(nao) }}
            </span>
            {{ nao.text }}
          </p>
          <span
            class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-alpha-2 px-3 py-1 text-sm font-semibold text-n-slate-11"
          >
            <span class="i-lucide-minus size-4" aria-hidden="true" />
            {{ $t(`${KEY}.SEE.SKIPS`) }}
          </span>
          <RespostaDoFio :resposta="resposta" />
          <p class="m-0 text-sm leading-6 text-n-slate-11">
            {{ $t(`${KEY}.SEE.SKIPS_WHY`) }}
          </p>
        </li>
        <!-- #4039: pediu o que o post promete, e só pelo comentário não sai. Nunca "não se aplica". -->
        <li
          v-if="material"
          data-ia-dono-example="material"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
        >
          <p class="m-0 text-base leading-6 text-n-slate-12">
            <span class="block text-sm font-semibold text-n-slate-11">
              {{ handle(material) }}
            </span>
            {{ material.text }}
          </p>
          <span
            class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-amber-3 px-3 py-1 text-sm font-semibold text-n-amber-11"
          >
            <span class="i-lucide-hand size-4" aria-hidden="true" />
            {{ $t(`${KEY}.SEE.OWNER`) }}
          </span>
          <p class="m-0 text-sm leading-6 text-n-slate-11">
            {{ $t(`${KEY}.SEE.MATERIAL_WHY`) }}
          </p>
        </li>
        <li
          v-if="dono"
          data-ia-dono-example="dono"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
        >
          <p class="m-0 text-base leading-6 text-n-slate-12">
            <span class="block text-sm font-semibold text-n-slate-11">
              {{ handle(dono) }}
            </span>
            {{ dono.text }}
          </p>
          <span
            class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-amber-3 px-3 py-1 text-sm font-semibold text-n-amber-11"
          >
            <span class="i-lucide-hand size-4" aria-hidden="true" />
            {{ $t(`${KEY}.SEE.OWNER`) }}
          </span>
          <p class="m-0 text-sm leading-6 text-n-slate-11">
            {{ $t(`${KEY}.SEE.OWNER_WHY`, { assunto: naoFalo.trim() }) }}
          </p>
        </li>
        <li
          v-if="resposta && !respostaDentroDe"
          data-ia-dono-example="resposta"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak"
        >
          <p
            data-ia-dono-reply-parent
            class="m-0 text-base leading-6 text-n-slate-12"
          >
            <span class="block text-sm font-semibold text-n-slate-11">
              {{ handle(resposta.parent) }}
            </span>
            {{ resposta.parent.text }}
          </p>
          <RespostaDoFio :resposta="resposta" />
        </li>
      </ol>

      <template v-if="noComentario && noPrivado && !esperando">
        <h4 class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t('META_ADS_COMMENTS_AI.MODO.SEE.TITLE') }}
        </h4>
        <ExemploNoComentario :exemplo="examples?.publico || null" />
      </template>

      <OQueNaoRespondo
        v-if="!esperando"
        v-model="naoFalo"
        :no-comentario="noComentario"
        :escreve="writes"
        @change="loadExamples({ manter: true })"
      />
      <AjustesDoFim
        v-if="!esperando"
        v-model:for-whom="forWhom"
        v-model:temas="temas"
        v-model:tom="tom"
        :no-privado="noPrivado"
        :escreve="writes"
        :aberto="changing"
        @change="loadExamples({ manter: true })"
      />

      <!-- No celular, o aviso dos que já estão aqui fica no conteúdo, para o pé preso ficar baixo. -->
      <p
        v-if="canSendOld && !changing"
        class="m-0 text-sm leading-6 text-n-slate-12 sm:hidden"
      >
        {{ $t(`${KEY}.OLD_NOTE`, { count: data.unanswered }, data.unanswered) }}
      </p>
      <details v-if="noPrivado" data-ia-dono-rules class="group">
        <summary
          class="flex min-h-11 w-fit cursor-pointer list-none items-center gap-1 rounded-lg px-2 text-sm font-medium text-n-blue-11 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        >
          <span
            class="i-lucide-chevron-right size-4 transition-transform group-open:rotate-90"
            aria-hidden="true"
          />
          {{ $t(`${KEY}.RULES.MORE`) }}
        </summary>
        <ul
          class="m-0 mt-1 flex list-none flex-col gap-2 rounded-xl bg-n-alpha-1 p-4"
        >
          <li class="text-sm leading-6 text-n-slate-12">
            {{ $t(regraDaVez) }}
          </li>
          <template v-if="soSeguidor">
            <li
              v-for="rule in ['ALREADY', 'UNKNOWN', 'OTHER_TOPIC']"
              :key="rule"
              class="text-sm leading-6 text-n-slate-12"
            >
              {{ $t(`META_ADS_COMMENTS_AI.CAMINHO.RULES.${rule}`) }}
            </li>
          </template>
          <li
            v-for="rule in RULES_MORE"
            :key="rule"
            class="text-sm leading-6 text-n-slate-12"
          >
            {{ $t(`${KEY}.RULES.${rule}`) }}
          </li>
        </ul>
      </details>
    </template>

    <!-- #2487: o material só deste post, no cuidado que já existe. Sem mensagem no privado, ele fica na
           última tela. -->
    <section
      v-if="
        data.writes && data.care_id && passo === (noPrivado ? 'what' : 'see')
      "
      data-ia-dono-material
      class="flex flex-col gap-2 pt-4 border-0 border-t border-solid border-n-weak"
    >
      <h3 class="m-0 text-sm font-semibold text-n-slate-12">
        {{ $t('AGENTS.AGENTE_DO_POST.SABE.MATERIAL.ANEXAR_AGORA') }}
      </h3>
      <MaterialDoPost :care-id="data.care_id" pode-mudar />
    </section>

    <!-- A ação do passo fica presa ao pé: no último passo ela não some depois da prévia. No celular, o botão redondo do
           menu do painel ocupa o canto de baixo: o botão principal fica acima dele, e o link, ao lado. -->
    <div
      data-ia-dono-bar
      class="sticky bottom-0 z-10 -mx-5 -mb-5 flex flex-row flex-wrap items-center gap-2 rounded-b-2xl border border-solid border-n-weak bg-n-solid-1 px-5 pt-3 sm:-mx-6 sm:-mb-6 sm:flex-row sm:flex-wrap sm:items-center sm:gap-x-4 sm:px-6 sm:pb-4"
      :class="linhaToda ? 'pb-3' : 'pb-[4.5rem]'"
    >
      <p
        v-if="
          soTexto &&
          (passo === 'what' || (passo === 'see' && noPrivado && !soSeguidor))
        "
        data-ia-dono-so-texto
        class="order-first m-0 mb-1 w-full text-sm font-medium text-n-amber-11 sm:order-none"
      >
        {{
          $t(
            `META_ADS_COMMENTS_AI.ARQUIVO.${passo === 'what' ? soTextoNoPasso : 'ONLY_TEXT_SEE'}`
          )
        }}
      </p>
      <!-- Antes de ligar, junto do botão: o que acontece com as perguntas que já estão no post (a pergunta vem depois). -->
      <p
        v-if="passo === 'see' && canSendOld && !changing"
        data-ia-dono-old-note
        class="m-0 mb-2 hidden w-full text-sm leading-6 text-n-slate-12 sm:block"
      >
        {{ $t(`${KEY}.OLD_NOTE`, { count: data.unanswered }, data.unanswered) }}
      </p>
      <Button
        v-if="step < total"
        data-ia-dono-next
        icon="i-lucide-arrow-right"
        :label="$t(`${KEY}.NEXT`)"
        :disabled="!canGoOn"
        class="!min-h-12 flex-1 !rounded-xl sm:flex-none"
        @click="avancar"
      />
      <Button
        v-else
        data-ia-dono-start
        :icon="changing ? 'i-lucide-check' : 'i-lucide-sparkles'"
        :label="rotuloDoFim"
        :disabled="!canStart"
        :is-loading="saving"
        class="!min-h-12 !rounded-xl sm:w-auto sm:flex-none"
        :class="pausado || rotuloLongo ? 'w-full' : 'flex-1'"
        @click="emit('done', { ...values(), ligar: !changing || pausado })"
      />
      <Button
        v-if="doisNoFim"
        data-ia-dono-guardar-pausado
        variant="faded"
        color="slate"
        :label="$t('META_ADS_COMMENTS_AI.ON.SAVE_PAUSED')"
        :disabled="!canStart"
        class="!min-h-12 w-full !rounded-xl sm:w-auto"
        @click="emit('done', { ...values(), ligar: false })"
      />
      <button
        v-if="step > 1"
        type="button"
        data-ia-dono-previous
        class="sm:order-none sm:ms-0"
        :class="[LINK, linhaToda ? 'ms-auto' : 'order-first']"
        @click="go(step - 1)"
      >
        {{ $t(`${KEY}.PREVIOUS`) }}
      </button>
      <button
        v-else-if="changing"
        type="button"
        data-ia-dono-leave
        class="order-first sm:order-none"
        :class="LINK"
        @click="emit('leave')"
      >
        {{ $t('META_ADS_COMMENTS_AI.ON.LEAVE_CHANGES') }}
      </button>
    </div>
  </section>
</template>
