<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { useLiberarAcesso } from 'dashboard/routes/dashboard/seusPosts/useLiberarAcesso';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import CuidarLigado from './CuidarLigado.vue';
import CuidarDono from './CuidarDono.vue';
import AvisoRedeQueFaltou from './AvisoRedeQueFaltou.vue';
import AvisoDoInstagram from './AvisoDoInstagram.vue';
import PrivadoPrevia from './PrivadoPrevia.vue';
import {
  FOR_WHOM_LIMIT,
  FRASE_DO_DONO_LIMIT,
  MOTIVOS,
  podeTentarDeNovo,
  useCuidado,
} from './useCuidado';
import { ESPERAM_O_MATERIAL, nomeDoAutor, porRede } from './redes';
import { NO_COMENTARIO, NO_PRIVADO } from './quemResponde';
import { SO_SEGUIDOR, vaiSemMaterial } from './caminhoDoPrivado';
import { useReconectar } from './useReconectar';

// Comentários que viram cliente (#2212): "Cuidar dos comentários" de um post (Seus posts, B1) ou de um anúncio (B2).
// Desligado, os três passos do dono (CuidarDono): a mensagem do privado, para quem, e como fica. Ligado ou pausado,
// o resultado, o que ficou com você e "Pausar" (CuidarLigado); "Mudar o que eu respondo" reabre os passos
// preenchidos. Os comentários que chegaram antes de ligar ficam com o dono: depois de ligar, a tela pergunta uma vez
// ("Ler e mandar" ou "Agora não"), e o botão continua no grupo deles. Nada automático.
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
  // A caixa da rede, para "Ver na caixa".
  inboxPath: { type: String, default: '' },
  // No anúncio (B2), a caixa vem do servidor (Painel `inbox_id`): a página diz como vira endereço.
  inboxPathOf: { type: Function, default: null },
  // #3492: no post, a caixa do Instagram do perfil (no anúncio vem do Painel, `inbox_id`), para reconectar a mesma.
  instagramInboxId: { type: Number, default: null },
  // #4010: no post da Página, a caixa dela, para "Conectar o Facebook" entrar de novo na mesma, sem sair da tela.
  facebookInboxId: { type: Number, default: null },
  // #2520: o "Ver no post" só quando a página tem para onde levar (CuidarLigado).
  canReply: { type: Boolean, default: true },
  // #4009: falso quando a página não sabe se os comentários aparecem no destino, e nulo enquanto lê (CuidarLigado).
  respostaCerta: { type: Boolean, default: true },
});

// 'reply': "Responder" no cuidado ligado, que leva ao comentário ({ id, network, responder }, #4039) no post ou no anúncio (#2479: mesmo quando o
// "Voltar" vai para Agentes). Quem usa esta tela precisa tratar os dois: sem `@reply`, o botão não faz nada.
const emit = defineEmits(['back', 'reply']);

const { t } = useI18n();
const router = useRouter();
const KEY = 'META_ADS_COMMENTS_AI';

const {
  painel,
  carregando,
  erro,
  motivo,
  salvando,
  falhaAoSalvar,
  carregar,
  salvar,
  pausar,
  voltar,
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
} = useCuidado(() => props.target);
// #2454: "O que eu vi na foto" no passo 1, só com a flag meta_ads_comentarios_ia.
const { isCloudFeatureEnabled, accountScopedRoute } = useAccount();
const comFoto = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.META_ADS_COMENTARIOS_IA)
);

const heading = ref(null);
const started = ref(null);
const oldDialog = ref(null);
const privadoDialog = ref(null);
// #3489: o comentário que o dono está prestes a chamar no privado (o diálogo mostra a prévia antes de mandar).
const aChamar = ref(null);
const changing = ref(false);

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
  heading.value?.focus();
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

// `ligar`: o botão do fim disse que liga (no cuidado novo e no pausado, #3314); sem ele, o estado não muda.
const finishDono = async ({ phrase, ligar, ...cuidado }) => {
  const wasChanging = changing.value;
  // Pergunta dos antigos só depois de ligar, e só se havia o que perguntar antes de gravar.
  const askOld = canSendOld.value;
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
  focusHeading();
  if (wasChanging) {
    useAlert(t(`${KEY}.ON.${ligar ? 'SAVED_AND_RESUMED' : 'SAVED'}`));
    return;
  }
  started.value = 'new';
  if (askOld) oldDialog.value?.open();
};

// Quem criou e ligou em Agentes chega aqui com `ligou`: só mostra o que já está ligado e faz a pergunta dos antigos. Quem
// traz só o `agente` para um cuidado ligado veio trocar quem responde: abre na mudança (CuidarDono lê o resto).
const route = useRoute();
watch(
  () => painel.value?.care,
  async care => {
    const { ligou, agente, ...query } = route.query;
    if (agente && !ligou && on.value && props.canManage) changing.value = true;
    if (!ligou || care !== 'on' || started.value) return;
    started.value = 'new';
    router.replace({ query });
    await nextTick();
    if (canSendOld.value) oldDialog.value?.open();
  }
);

// #3442: "Arquivo para eu ler", pedido de dentro da gaveta do agente, abre os passos já no do material.
const abrirEm = ref(null);
const change = destino => {
  abrirEm.value = typeof destino === 'string' ? destino : null;
  changing.value = true;
  started.value = null;
  focusHeading();
};
const leaveChanges = () => {
  abrirEm.value = null;
  changing.value = false;
  focusHeading();
};

const startOld = async () => {
  oldDialog.value?.close();
  const valeu = await lerAntigos();
  if (!valeu) {
    avisarFalha();
    return;
  }
  started.value = 'queued';
  focusHeading();
};

// #3489: "Chamar no privado" abre a prévia do que a pessoa vai receber; só "Mandar agora" pede o envio.
const itemAChamar = computed(() =>
  painel.value?.to_see?.find(item => item.id === aChamar.value)
);
const pedirPrivado = id => {
  aChamar.value = id;
  privadoDialog.value?.open();
};
const confirmarPrivado = () => {
  privadoDialog.value?.close();
  mandarPrivado(aChamar.value);
};
// #4039: "Mandar para as N pessoas" que pediram o material: a mesma prévia, com o número. Ao abrir, a tela lê de novo quem ainda espera; quem
// manda de verdade é o servidor, que confere outra vez na hora do toque.
const todosDialog = ref(null);
const aMandar = computed(
  () => painel.value?.to_see?.filter(item => item.can_send_all) || []
);
const pedirTodos = () => {
  todosDialog.value?.open();
  relerSemErro();
};
watch(
  () => aMandar.value.length,
  quantas => {
    if (!quantas) todosDialog.value?.close();
  }
);
// Falta o arquivo ou o link: o botão principal leva a pôr, no passo da mensagem, e mandar só o texto fica como segunda escolha.
const esperaOMaterial = computed(() =>
  ESPERAM_O_MATERIAL.includes(itemAChamar.value?.kind)
);
const faltaMaterial = computed(
  () => Boolean(painel.value) && vaiSemMaterial(painel.value)
);
const porOMaterial = () => {
  privadoDialog.value?.close();
  todosDialog.value?.close();
  change('mensagem');
};
// Quando o privado sai e o comentário deixa a lista, além do aviso do grupo, um aviso rápido com o nome.
watch(privados, (novo, antigo) => {
  Object.entries(novo)
    .filter(
      ([id, estado]) => estado.fase === 'saiu' && antigo?.[id]?.fase !== 'saiu'
    )
    .forEach(([, estado]) =>
      useAlert(
        t(`${KEY}.ON.SEND_PRIVATE.TOAST`, {
          nome: nomeDoAutor({ author: estado.autor, network: estado.network }),
        })
      )
    );
});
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
// da Página é lido com a caixa dela; o anúncio, com a conexão dos Anúncios da Meta (FacebookComments).
const conexaoQueCaiu = computed(() => {
  if (bloqueado.value) return null;
  if (statusDoBloqueio.value === 'not_connected') return 'meta_ads';
  if (
    network.value !== 'facebook' ||
    !TRAVAS_DO_INSTAGRAM.includes(statusDoBloqueio.value)
  )
    return null;
  return props.origin === 'anuncio' ? 'meta_ads' : 'facebook';
});
const privadoSemFacebook = computed(() =>
  Object.values(privados.value || {}).some(
    estado =>
      estado.network === 'facebook' && TRAVAS_DO_INSTAGRAM.includes(estado.erro)
  )
);
// O que deu a última entrada no Facebook nesta tela: 'voltou'; 'entrou', e ainda falta permissão; ou 'sem_pagina', a conta que entrou
// não liberou esta Página. Nos dois últimos, o próximo toque pede de novo o que faltou.
const noFacebook = ref(null);
const voltouOFacebook = ref(null);
const entrandoNoFacebook = ref(false);
const { podeLiberar, liberar } = useLiberarAcesso({
  perfil: computed(() => ({
    rede: 'facebook',
    inboxId: props.facebookInboxId,
  })),
  precisa: computed(
    () =>
      Boolean(props.facebookInboxId) &&
      (conexaoQueCaiu.value === 'facebook' || privadoSemFacebook.value)
  ),
  reler: async () => {
    esquecerAConexao();
    await carregar();
    noFacebook.value =
      !erro.value && painel.value?.status === 'ready' ? 'voltou' : 'entrou';
    await nextTick();
    voltouOFacebook.value?.focus();
  },
  semPagina: () => {
    noFacebook.value = 'sem_pagina';
    // A lista veio, e só o privado travou: não há o aviso do alto para dizer.
    if (conexaoQueCaiu.value !== 'facebook')
      useAlert(t(`${KEY}.SCREEN.PROBLEM_FACEBOOK_NO_PAGE`));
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
const QUEDA_DO_FACEBOOK = {
  entrou: 'PROBLEM_FACEBOOK_AGAIN',
  sem_pagina: 'PROBLEM_FACEBOOK_NO_PAGE',
};
const textoDaQueda = computed(() => {
  if (!conexaoQueCaiu.value) return problemText(statusDoBloqueio.value);
  const queda =
    conexaoQueCaiu.value === 'meta_ads'
      ? t(`${KEY}.SCREEN.PROBLEM_ADS`)
      : t(
          `${KEY}.SCREEN.${QUEDA_DO_FACEBOOK[noFacebook.value] || 'PROBLEM_FACEBOOK'}`
        );
  if (!podeReconectar.value) return `${queda} ${t(`${KEY}.QUEM.ASK`)}`;
  return conexaoQueCaiu.value === 'meta_ads'
    ? `${queda} ${t(`${KEY}.SCREEN.PROBLEM_ADS_GO`)}`
    : queda;
});
// Ou a lista veio, e o Instagram recusou o privado que o dono pediu: o mesmo caminho, num aviso só (o cartão aponta).
const privadoTravado = computed(
  () =>
    comCaixa.value &&
    Object.values(privados.value || {}).some(
      estado =>
        estado.network === 'instagram' &&
        TRAVAS_DO_INSTAGRAM.includes(estado.erro)
    )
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
  if (!instagramTravado.value)
    return conexaoDaVolta.value === 'ok' && painel.value ? 'voltou' : null;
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
// #4010: "Tentar de novo" para todos. A conexão que venceu tem o caminho no aviso do alto.
const tentarTodos = async (mandar = mandarDeNovo) => {
  await mandar();
  if (bloqueado.value) focarAviso();
};
const confirmarTodos = () => {
  todosDialog.value?.close();
  tentarTodos(mandarATodos);
};
const avisouAVolta = ref(false);
watch(estadoDoAviso, estado => {
  if (!estado || !conexaoDaVolta.value || avisouAVolta.value) return;
  avisouAVolta.value = true;
  focarAviso();
});

const pause = async () => {
  started.value = null;
  if (!(await pausar())) avisarFalha();
};
const resume = async () => {
  if (!(await voltar())) avisarFalha();
};

// Um item de "Esperando você" abre a conversa dele (conversation_path do servidor); "Ver na caixa", a caixa da rede.
const inboxDoPainel = computed(() =>
  props.inboxPathOf && painel.value?.inbox_id
    ? props.inboxPathOf(painel.value.inbox_id)
    : ''
);
const openInbox = path => {
  const destino = path || props.inboxPath || inboxDoPainel.value;
  if (destino) router.push(destino);
};
// No anúncio, a foto e o nome vêm do próprio painel: a gestão do anúncio pode estar desligada.
const cabecalho = computed(() => {
  const anuncio = painel.value?.ad;
  if (!anuncio) return props.post;
  return {
    image_url: anuncio.image_url,
    text: anuncio.name,
  };
});
const comResposta = computed(
  () => painel.value?.modes?.includes(NO_COMENTARIO) ?? false
);
// O que acontece com os antigos, conforme onde a IA responde.
const antigos = computed(() => {
  if (!comResposta.value) return `${KEY}.DONO.OLD_DIALOG`;
  return painel.value.modes.includes(NO_PRIVADO)
    ? `${KEY}.MODO.OLD_BOTH`
    : `${KEY}.MODO.OLD`;
});
// Só para quem segue: o que sai primeiro é o botão, e a mensagem depois.
const textoDosAntigos = computed(() =>
  painel.value.modes?.includes(NO_PRIVADO) &&
  painel.value.delivery === SO_SEGUIDOR
    ? `${KEY}.CAMINHO.${comResposta.value ? 'OLD_TEXT_BOTH' : 'OLD_TEXT'}`
    : `${antigos.value}.TEXT`
);
</script>

<template>
  <section
    data-ia-care-screen
    class="flex w-full max-w-3xl flex-col gap-5 pb-40 sm:pb-0"
  >
    <button
      type="button"
      data-ia-back
      class="inline-flex min-h-11 items-center gap-2 self-start rounded-xl border-0 bg-n-solid-1 px-4 text-sm font-medium text-n-slate-12 ring-1 ring-inset ring-n-weak transition hover:bg-n-alpha-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
      @click="emit('back')"
    >
      <span class="i-lucide-arrow-left size-4" aria-hidden="true" />
      {{ backLabel || $t(`${KEY}.SCREEN.${BACK_KEY[origin] || 'BACK_POSTS'}`) }}
    </button>

    <header class="flex items-center gap-4">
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
          ref="heading"
          tabindex="-1"
          class="m-0 text-xl font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ $t(`${KEY}.SCREEN.TITLE`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">
          {{ $t(`${KEY}.SCREEN.${fromKey}`) }}
        </p>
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
      class="flex flex-col gap-4 rounded-2xl bg-n-solid-1 p-6 ring-1 ring-inset ring-n-weak"
    >
      <p
        class="m-0 flex items-center gap-2 text-base font-medium text-n-slate-12"
      >
        <span
          class="i-lucide-sparkles size-5 animate-pulse text-n-violet-11"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.SCREEN.READING`) }}
      </p>
      <div class="flex animate-pulse flex-col gap-3" aria-hidden="true">
        <div class="h-8 w-2/3 rounded-lg bg-n-alpha-2" />
        <div class="h-24 rounded-xl bg-n-alpha-2" />
        <div class="h-16 rounded-xl bg-n-alpha-2" />
      </div>
    </div>

    <div
      v-else-if="erro === 'acesso'"
      data-ia-no-access
      class="flex flex-col items-start gap-3 rounded-2xl bg-n-solid-1 p-6 ring-1 ring-inset ring-n-weak"
    >
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ $t(`${KEY}.SCREEN.NO_ACCESS`) }}
      </p>
    </div>

    <div
      v-else-if="erro && !bloqueado && !conexaoQueCaiu"
      role="alert"
      data-ia-error
      class="flex flex-col items-start gap-3 rounded-2xl bg-n-solid-1 p-6 ring-1 ring-inset ring-n-weak"
    >
      <p class="m-0 text-base font-semibold text-n-slate-12">
        {{ problemText(motivo) }}
      </p>
      <Button
        v-if="canRetry(motivo)"
        icon="i-lucide-refresh-cw"
        :label="$t(`${KEY}.SCREEN.RETRY`)"
        class="!min-h-11 !rounded-xl"
        @click="carregar"
      />
    </div>

    <template v-else-if="painel || bloqueado || conexaoQueCaiu">
      <AvisoDoInstagram
        v-if="estadoDoAviso"
        ref="aviso"
        :estado="estadoDoAviso"
        :perfil="reconectar.perfil.value"
        :caixa-id="caixaDoInstagram"
        :indo="reconectar.indo.value"
        :falha="reconectar.falha.value"
        :so-privado="!bloqueado"
        @conectar="conectar('instagram')"
      />
      <p
        v-if="noFacebook === 'voltou' && !statusDoBloqueio"
        ref="voltouOFacebook"
        tabindex="-1"
        role="status"
        data-ia-facebook-back
        class="m-0 flex items-start gap-2 rounded-2xl bg-n-teal-3 p-4 text-sm font-medium leading-6 text-n-teal-12 focus:outline-none"
      >
        <span class="i-lucide-check mt-1 size-4 shrink-0" aria-hidden="true" />
        {{ $t(`${KEY}.SCREEN.FACEBOOK_BACK`) }}
      </p>
      <div
        v-if="statusDoBloqueio && !bloqueado"
        role="status"
        data-ia-painel-problem
        :data-status="statusDoBloqueio"
        class="flex flex-col items-start gap-3 rounded-2xl bg-n-amber-2 p-5 ring-1 ring-inset ring-n-amber-6"
      >
        <p
          class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12"
        >
          <span
            class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
            aria-hidden="true"
          />
          {{ textoDaQueda }}
        </p>
        <Button
          v-if="conexaoQueCaiu && podeReconectar"
          data-ia-painel-connect
          icon="i-lucide-plug"
          :label="
            conexaoQueCaiu === 'facebook'
              ? $t(`${KEY}.ON.SEND_PRIVATE.CONNECT.BUTTON`, {
                  rede: 'Facebook',
                })
              : $t(`${KEY}.ON.SEND_PRIVATE.CONNECT.ANUNCIOS_BUTTON`)
          "
          :is-loading="entrandoNoFacebook"
          class="!min-h-11 w-full !rounded-xl sm:w-auto"
          @click="conectar(conexaoQueCaiu)"
        />
        <Button
          v-else-if="canRetry(statusDoBloqueio)"
          icon="i-lucide-refresh-cw"
          :label="$t(`${KEY}.SCREEN.RETRY`)"
          :is-loading="carregando"
          class="!min-h-11 !rounded-xl"
          @click="carregar"
        />
      </div>
      <AvisoRedeQueFaltou
        :network-status="networkStatus"
        pode-tentar
        :carregando="carregando"
        @tentar="carregar"
      />
      <CuidarLigado
        v-if="painel && on && !changing"
        :data="painel"
        :started="started"
        :can-manage="canManage"
        :busy="salvando"
        :can-reply="canReply"
        :resposta-certa="respostaCerta"
        :link-do-post="post?.link || ''"
        :no-anuncio="origin === 'anuncio'"
        :privados="privados"
        :de-novo="deNovo"
        :aviso-no-alto="privadoTravado"
        :sem-leitura="bloqueado || Boolean(conexaoQueCaiu)"
        @pause="pause"
        @resume="resume"
        @reply="comentario => emit('reply', comentario)"
        @read-old="oldDialog?.open()"
        @send-private="pedirPrivado"
        @retry-all="tentarTodos()"
        @send-all="pedirTodos"
        @connect="conectar"
        @ver-aviso="focarAviso"
        @inbox="openInbox"
        @change="change"
      />

      <div
        v-else-if="painel && !canManage"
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

      <CuidarDono
        v-else-if="painel"
        :key="`${target.id}-${changing}`"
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

    <Dialog
      v-if="painel && painel.unanswered > 0"
      ref="oldDialog"
      :title="
        $t(
          `${KEY}.DONO.OLD_DIALOG.TITLE`,
          { count: painel.unanswered },
          painel.unanswered
        )
      "
      :description="
        $t(textoDosAntigos, { count: painel.unanswered }, painel.unanswered)
      "
    >
      <p
        v-if="painel.older"
        data-ia-old-older
        class="m-0 flex items-start gap-2 text-sm leading-6 text-n-slate-11"
      >
        <span class="i-lucide-clock mt-1 size-4 shrink-0" aria-hidden="true" />
        {{
          $t(
            comResposta
              ? `${KEY}.MODO.OLDER`
              : porRede(`${KEY}.OLD_DIALOG.OLDER`, network),
            { count: painel.older },
            painel.older
          )
        }}
      </p>
      <!-- Rodapé próprio: no celular, "Ler e mandar" cabe inteiro em cima, e "Agora não" fica embaixo. -->
      <template #footer>
        <div class="flex w-full flex-col gap-3 sm:flex-row-reverse">
          <Button
            type="button"
            data-ia-old-confirm
            :label="
              $t(
                `${antigos}.CONFIRM`,
                { count: painel.unanswered },
                painel.unanswered
              )
            "
            :is-loading="salvando"
            class="!min-h-11 w-full !rounded-xl"
            @click="startOld"
          />
          <Button
            type="button"
            variant="faded"
            color="slate"
            :label="$t(`${KEY}.DONO.OLD_DIALOG.BACK`)"
            class="!min-h-11 w-full !rounded-xl"
            @click="oldDialog?.close()"
          />
        </div>
      </template>
    </Dialog>

    <Dialog v-if="painel && on" ref="privadoDialog" width="lg">
      <PrivadoPrevia
        v-if="itemAChamar"
        :data="painel"
        :item="itemAChamar"
        :pediu-o-material="esperaOMaterial"
      />
      <!-- Rodapé próprio: no celular, "Mandar" cabe inteiro em cima, e "Voltar" fica embaixo. -->
      <template #footer>
        <div
          class="flex w-full flex-col gap-3"
          :class="!(esperaOMaterial && faltaMaterial) && 'sm:flex-row-reverse'"
        >
          <Button
            v-if="esperaOMaterial && faltaMaterial"
            type="button"
            data-ia-private-add-material
            icon="i-lucide-paperclip"
            :label="$t(`${KEY}.ON.SEND_PRIVATE.DIALOG.ADD_MATERIAL`)"
            class="!min-h-11 w-full !rounded-xl"
            @click="porOMaterial"
          />
          <Button
            type="button"
            data-ia-private-confirm
            :variant="esperaOMaterial && faltaMaterial ? 'faded' : 'solid'"
            :color="esperaOMaterial && faltaMaterial ? 'slate' : 'blue'"
            :label="
              $t(
                `${KEY}.ON.SEND_PRIVATE.DIALOG.${esperaOMaterial && faltaMaterial ? 'CONFIRM_TEXT_ONLY' : 'CONFIRM'}`
              )
            "
            class="!min-h-11 w-full !rounded-xl"
            @click="confirmarPrivado"
          />
          <Button
            type="button"
            :variant="esperaOMaterial && faltaMaterial ? 'link' : 'faded'"
            color="slate"
            data-ia-private-back
            :label="$t(`${KEY}.ON.SEND_PRIVATE.DIALOG.BACK`)"
            class="!min-h-11 w-full !rounded-xl"
            @click="privadoDialog?.close()"
          />
        </div>
      </template>
    </Dialog>

    <Dialog v-if="painel && on" ref="todosDialog" width="lg">
      <PrivadoPrevia
        v-if="aMandar.length"
        :data="painel"
        :item="aMandar[0]"
        :pessoas="aMandar.length"
        pediu-o-material
      />
      <template #footer>
        <div
          class="flex w-full flex-col gap-3"
          :class="!faltaMaterial && 'sm:flex-row-reverse'"
        >
          <Button
            v-if="faltaMaterial"
            type="button"
            data-ia-private-add-material
            icon="i-lucide-paperclip"
            :label="$t(`${KEY}.ON.SEND_PRIVATE.DIALOG.ADD_MATERIAL`)"
            class="!min-h-11 w-full !rounded-xl"
            @click="porOMaterial"
          />
          <Button
            type="button"
            data-ia-send-all-confirm
            :variant="faltaMaterial ? 'faded' : 'solid'"
            :color="faltaMaterial ? 'slate' : 'blue'"
            :label="
              $t(
                `${KEY}.ON.SEND_PRIVATE.DIALOG.ALL.${faltaMaterial ? 'CONFIRM_TEXT_ONLY' : 'CONFIRM'}`,
                { count: aMandar.length },
                aMandar.length
              )
            "
            class="!min-h-11 w-full !rounded-xl"
            @click="confirmarTodos"
          />
          <Button
            type="button"
            :variant="faltaMaterial ? 'link' : 'faded'"
            color="slate"
            data-ia-send-all-back
            :label="$t(`${KEY}.ON.SEND_PRIVATE.DIALOG.BACK`)"
            class="!min-h-11 w-full !rounded-xl"
            @click="todosDialog?.close()"
          />
        </div>
      </template>
    </Dialog>
  </section>
</template>
