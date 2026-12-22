<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { createReusableTemplate } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import Button from 'dashboard/components-next/button/Button.vue';
import { intlLocale, relativeTime } from '../metaAdsHelpers';
import { ESPERAM_O_MATERIAL, linhaDoResultado, nomeDoAutor } from './redes';
import { linkSeguro } from '../../../seusPosts/seusPostsDados';
import CaminhoResultado from './CaminhoResultado.vue';
import SabeDoAgente from './SabeDoAgente.vue';
import { CONVITE, SO_SEGUIDOR } from './caminhoDoPrivado';
import {
  NO_COMENTARIO,
  NO_PRIVADO,
  NOMES,
  RELIGA_NA_PAGINA,
  frasesDeQuemResponde,
  semNada,
  soComeca,
  trava,
} from './quemResponde';

// Comentários que viram cliente (#2212): o post depois de ligado. O selo, o resultado (quem recebeu no privado e quem
// respondeu), "Esperando você" com o que a IA deixou com você, "Chegaram antes de você ligar" com o "Ler e mandar", e
// "Escondi" com o que ela escondeu, e "Pausar" com um toque, sem confirmação: pausar é seguro. "Mudar o que eu
// respondo" reabre os passos preenchidos, ligado ou pausado. Sem `canManage`, a tela mostra o estado e nenhum botão
// de escrita. #3489: em "Esperando você", onde o privado do agente resolve, o botão "Chamar no privado" (o servidor diz onde
// cabe, `can_send_private`): pede a confirmação com a prévia (CuidarComentarios) e o agente manda a mensagem com o texto e o
// botão, como faria sozinho. No celular, "Ver na caixa" e "Pausar" ficam presos ao pé, ao lado do botão redondo do menu do painel.
// #4039: quem pediu o material a um cuidado que não manda no privado, com o botão que leva a ligá-lo; ligado, "Mandar para as N pessoas",
// que pede a confirmação (CuidarComentarios) antes de mandar.
// #4010: com o limite de mensagens por hora da Meta, a tela diz quantas pessoas faltam e em quanto tempo termina. "Esperando você"
// sobe para o alto quando há alguém e, se a rede recusou mais de uma pessoa, traz um "Tentar de novo" para todas.
const props = defineProps({
  // #3492: o Instagram recusou o privado, e o caminho (entrar de novo na mesma caixa) está no aviso do alto
  // (AvisoDoInstagram): o cartão só diz quem ficou sem a mensagem e aponta para ele.
  avisoNoAlto: { type: Boolean, default: false },
  // #3492: o Instagram travou a leitura: nada sai, e o selo e "Ver na caixa" não fingem que está tudo andando.
  semLeitura: { type: Boolean, default: false },
  // O Painel do servidor.
  data: { type: Object, required: true },
  // Aviso logo depois de ligar ('new') ou de pedir o "Ler e mandar" ('queued').
  started: { type: String, default: null },
  canManage: { type: Boolean, default: false },
  busy: { type: Boolean, default: false },
  // #2520: sem a tela do post por dentro (Seus posts sem seus_posts_comentarios), sem o "Ver no post".
  canReply: { type: Boolean, default: true },
  noAnuncio: { type: Boolean, default: false },
  // #4009: falso quando não dá para saber se os comentários aparecem no destino do "Ver no anúncio", e nulo enquanto a página
  // lê o anúncio (CuidarAnuncioPage).
  respostaCerta: { type: Boolean, default: true },
  // #4009: o endereço do post na rede, para responder por lá quando não há a tela do post por dentro. No anúncio vem do Painel, um por
  // rede (`post_links`).
  linkDoPost: { type: String, default: '' },
  // #3489: o que a tela mostra no lugar do botão "Chamar no privado", por comentário (useCuidado.privados).
  privados: { type: Object, default: () => ({}) },
  // O pedido por todos de uma vez, o "Tentar de novo" (#4010) ou o "Mandar para as N pessoas" (#4039): { indo, erro, qual }
  // (useCuidado.deNovo).
  deNovo: {
    type: Object,
    default: () => ({ indo: false, erro: null, qual: null }),
  },
});

const emit = defineEmits([
  'pause',
  'resume',
  'inbox',
  'reply',
  'read-old',
  'change',
  'send-private',
  'retry-all',
  'send-all',
  'connect',
  'ver-aviso',
]);

const { locale, t } = useI18n();
const KEY = 'META_ADS_COMMENTS_AI.ON';
const on = computed(() => props.data.care === 'on');
const modos = computed(() => props.data.modes || [NO_PRIVADO]);
const noPrivado = computed(() => modos.value.includes(NO_PRIVADO));
const noComentario = computed(() => modos.value.includes(NO_COMENTARIO));
const soSeguidor = computed(
  () => noPrivado.value && props.data.delivery === SO_SEGUIDOR
);
// O que está ligado, em selos: no comentário, e como a pessoa recebe no privado.
const COMO_RECEBE = {
  [SO_SEGUIDOR]: {
    icon: 'i-lucide-lock-keyhole',
    key: 'META_ADS_COMMENTS_AI.ENTREGA.FOLLOWERS.TITLE',
  },
  [CONVITE]: {
    icon: 'i-lucide-user-plus',
    key: 'META_ADS_COMMENTS_AI.ENTREGA.INVITE.TITLE',
  },
};
const selos = computed(() => {
  const comentario = noComentario.value && {
    icon: 'i-lucide-message-circle-reply',
    key: 'META_ADS_COMMENTS_AI.MODO.BADGE_COMMENT',
  };
  const direto = noComentario.value && {
    icon: 'i-lucide-send',
    key: 'META_ADS_COMMENTS_AI.MODO.PRIVATE.TITLE',
  };
  const privado =
    noPrivado.value && (COMO_RECEBE[props.data.delivery] || direto);
  return [comentario, privado].filter(Boolean);
});
// Quem só vê o cuidado, ou não abre Agentes, lê o que houve, sem o caminho para religar.
const veAgentes = usePermissionGranted('autonomia_view');
const mudaAgentes = usePermissionGranted('autonomia_manage');
const podeReligar = computed(
  () => props.canManage && (veAgentes.value || mudaAgentes.value)
);
// Quem escreve as respostas, com a mesma frase do primeiro passo.
const quemResponde = computed(() =>
  props.data.responders?.length
    ? frasesDeQuemResponde(t, props.data.responders, {
        noComentario: noComentario.value,
        noPrivado: noPrivado.value,
        privadoLiberado: props.data.private_available !== false,
        podeAbrir: podeReligar.value,
        ligado: true,
      })
    : []
);
const semResposta = computed(() =>
  (props.data.responders || []).some(rede => trava(rede, noComentario.value))
);
// #3442: um agente só, respondendo: o caminho para ver e mudar o que ele sabe, sem sair daqui.
const quemSabe = computed(() => {
  const agentes = (props.data.responders || []).map(rede => rede.agente);
  const [primeiro] = agentes;
  if (!primeiro || semResposta.value) return null;
  return agentes.every(agente => agente?.id === primeiro.id) ? primeiro : null;
});
// O selo só diz "Sem responder" quando nada sai, em nenhuma rede. Parando só uma parte, o aviso embaixo diz qual.
const parou = computed(() => {
  if (props.semLeitura) return true;
  const redes = props.data.responders || [];
  return (
    redes.length > 0 && redes.every(rede => semNada(rede, noPrivado.value))
  );
});
const selo = computed(() => {
  if (!on.value) return 'BADGE_PAUSED';
  // #3492: parou por causa do Instagram, não porque alguém pausou: cinza, com a tomada, e sem o "Pausar" ao lado.
  if (props.semLeitura) return 'BADGE_SEM_LEITURA';
  return parou.value ? 'BADGE_STOPPED' : 'BADGE_ON';
});
const corDoSelo = computed(() => {
  if (props.semLeitura) return 'bg-n-slate-3 text-n-slate-11';
  return on.value && !parou.value
    ? 'bg-n-teal-3 text-n-teal-11'
    : 'bg-n-amber-3 text-n-amber-11';
});
const iconeDoSelo = computed(() => {
  if (props.semLeitura) return 'i-lucide-unplug';
  return on.value && !parou.value ? 'i-lucide-sparkles' : 'i-lucide-pause';
});
// O agente que parou e pode ser religado na página dele.
const { accountScopedRoute } = useAccount();
const parado = computed(
  () =>
    (props.data.responders || []).find(rede =>
      RELIGA_NA_PAGINA.includes(rede.motivo)
    )?.agente
);
const dicaDoResultado = computed(() => {
  const rede = (props.data.responders || []).find(soComeca);
  if (!rede) return t(`${KEY}.RESOLVED_HINT`);
  return rede.direct
    ? t(`${KEY}.REPLIED_DIRECT`, { direct: rede.direct.name })
    : t(`${KEY}.REPLIED_YOURS`);
});
const respondidos = computed(() => Number(props.data.results?.public) || 0);
const format = value =>
  new Intl.NumberFormat(intlLocale(locale.value)).format(value);
const handle = nomeDoAutor;
// O comentário entre aspas, como a pessoa o escreveu.
const citado = item => `“${item.text}”`;
// Há quanto tempo a pessoa espera (#2519): "há 3 horas", no idioma da tela.
const quando = item => relativeTime(item.created_time, locale.value);
// "Esperando você" sempre; "Escondi" só quando escondi algum. As perguntas que chegaram antes de ligar ficam num grupo
// próprio, com "Ler e mandar": quem disse "Agora não" depois de ligar ainda pode voltar atrás. O que a IA já leu depois
// de ligar e não era o caso (`skipped`) não é antigo nem volta para a fila: só com o privado, pode ser uma pergunta e
// fica em "Esperando você"; com a resposta no comentário, não era pergunta (elogio, emoji) e vai para um grupo próprio.
const BEFORE_KINDS = ['waiting', 'older'];
// Pedem atenção do dono: a reclamação e o privado que pode ter saído (conferir no direct antes de responder).
const ALERT_KINDS = ['complaint', 'unsure', 'not_caught', 'expired'];
// Com a resposta no comentário, o que ficou de fora tem outro motivo: não era pergunta, ou passou do prazo de responder.
const COM_RESPOSTA = { skipped: 'skipped_comment', older: 'older_comment' };
const toSee = computed(() => props.data.to_see || []);
// O azul fica no botão de cada cartão quando há comentários esperando: "Ver na caixa" só é o destaque quando a lista está vazia.
// Com gente saindo da fila (#4039), ela ainda vai aparecer: o destaque é ligar o envio de novo.
const saindoDaFila = computed(() => {
  const { waiting = 0, retrying = [] } = props.data.queue || {};
  return on.value && !noPrivado.value && !props.semLeitura
    ? waiting + retrying.length
    : 0;
});
const destaqueDaCaixa = computed(
  () =>
    on.value && !props.semLeitura && !toSee.value.length && !saindoDaFila.value
);
// #3489: "Chamar no privado" no comentário que ficou com o dono (o servidor diz onde cabe: `can_send_private`), só para quem
// pode mudar o cuidado. Enquanto o pedido está na fila, o botão dá lugar ao aviso; recusado, o aviso diz o que fazer e o botão
// volta (como "Tentar de novo"), menos onde ele não ajuda: o aviso manda mudar o cuidado. O resto (a Meta recusou esta pessoa) o servidor decide, em `can_send_private`. Com a conexão vencida, um aviso só no topo
// do grupo leva a conectar, e nenhum cartão oferece o botão enquanto isso (todos falhariam igual).
const CONEXAO = ['needs_login', 'needs_permission', 'not_connected'];
const PONTO = '·';
const SEM_BOTAO = ['no_private_mode', 'not_on'];
const { podeConectarCanal } = usePermissoesDaJornada();
const mexeNosAnuncios = usePermissionGranted('meta_ads_manage');
const renovaACaixa = usePermissionGranted('integration_manage');
const privadoDe = item => props.privados[item.id];
// O aviso fala de quem ficou sem a mensagem: só de quem pediu e a conexão recusou, pelo nome (um) ou pela conta (vários).
const chaveDaFalha = (codigo, anuncios) => {
  if (anuncios) return 'ANUNCIOS';
  return codigo === 'needs_permission' ? 'PERMISSION' : 'LOGIN';
};
const conexao = computed(() => {
  const falhas = Object.values(props.privados).filter(estado =>
    CONEXAO.includes(estado.erro)
  );
  if (!falhas.length) return null;
  const [achado] = falhas;
  // A conexão de Anúncios da Meta caiu (#3492): o caminho é refazer essa conexão, não o login do Instagram. No anúncio, é com ela
  // que o Facebook é lido (#4010).
  const anuncios =
    achado.erro === 'not_connected' ||
    (props.noAnuncio && achado.network === 'facebook');
  return {
    network: achado.network,
    anuncios,
    rede: NOMES[achado.network],
    chave: chaveDaFalha(achado.erro, anuncios),
    count: falhas.length,
    nome: nomeDoAutor({ author: achado.autor, network: achado.network }),
  };
});
// No Instagram com a caixa conhecida (#3492), o caminho está no aviso do alto: aqui, só quem ficou sem a mensagem.
const peloAviso = computed(
  () =>
    props.avisoNoAlto &&
    conexao.value?.network === 'instagram' &&
    !conexao.value.anuncios
);
// Cada conexão tem a chave de quem pode refazê-la: a dos Anúncios, a da caixa da Página (entra de novo na mesma) e a do Instagram.
const podeReconectar = computed(() => {
  if (conexao.value?.anuncios) return mexeNosAnuncios.value;
  return conexao.value?.network === 'facebook'
    ? renovaACaixa.value
    : podeConectarCanal.value;
});
const textoDoConectar = computed(() => {
  if (peloAviso.value) return t(`${KEY}.SEND_PRIVATE.CONNECT.NO_AVISO`);
  return podeReconectar.value
    ? t(`${KEY}.SEND_PRIVATE.CONNECT.AFTER`)
    : t('META_ADS_COMMENTS_AI.QUEM.ASK');
});
const rotuloDoConectar = computed(() =>
  conexao.value?.anuncios
    ? t(`${KEY}.SEND_PRIVATE.CONNECT.ANUNCIOS_BUTTON`)
    : t(`${KEY}.SEND_PRIVATE.CONNECT.BUTTON`, { rede: conexao.value?.rede })
);
// O cartão do privado recusado pelo Instagram já diz o que houve: o motivo da IA ("não mandei nada") só confundiria.
const mostraMotivo = item =>
  privadoDe(item)?.fase !== 'na_fila' &&
  !(peloAviso.value && CONEXAO.includes(privadoDe(item)?.erro));
const comBotao = item => props.canManage && item.can_send_private;
const mostraBotao = item =>
  comBotao(item) &&
  !conexao.value &&
  privadoDe(item)?.fase !== 'na_fila' &&
  !SEM_BOTAO.includes(privadoDe(item)?.erro);
const principal = mostraBotao;
// Onde a pessoa não tem como chamar no privado (a rede não libera, o cuidado está pausado), uma linha curta diz o caminho.
const SO_ERA_PRIVADO = [
  'unread',
  'not_caught',
  'waiting',
  'failed',
  'kept',
  'skipped',
];
// #4039: quem pediu o material a um cuidado que só responde no comentário. O servidor diz onde ligar o privado resolve
// (`can_turn_on_private`); mais de uma pessoa, um botão só, no alto do grupo.
const DO_MATERIAL = ['material', 'material_older', ...ESPERAM_O_MATERIAL];
const semPrivado = item => {
  if (!props.canManage || item.can_send_private || privadoDe(item))
    return false;
  return (
    SO_ERA_PRIVADO.includes(item.kind) &&
    (props.data.private_available === false || !on.value)
  );
};
// O material que não sai mais no privado (a rede não deixa, ou passou do prazo): o caminho é responder no comentário.
const respondeAli = item =>
  DO_MATERIAL.includes(item.kind) &&
  !item.can_send_private &&
  !item.can_turn_on_private;
const semPrivadoProMaterial = item =>
  respondeAli(item) && item.kind !== 'material_older' && !privadoDe(item);
// O bloco no alto de "Esperando você" para quem pediu o material. Cada um diz o que falta para ele sair: ligar o envio, voltar a cuidar
// ou, com tudo ligado, mandar. Os casos não se misturam: é o cuidado que muda. `botao`: o que o bloco faz por todos;
// `junta`: quando há mais de uma pessoa, os cartões iguais ficam recolhidos. O servidor traz um cartão por pessoa, e diz quem o botão de
// todos alcança (`can_send_all`): quem ficar de fora continua à vista, com o botão dele.
const esperamOEnvio = computed(() =>
  toSee.value.filter(
    item => ESPERAM_O_MATERIAL.includes(item.kind) && mostraBotao(item)
  )
);
const recebemJuntas = computed(() =>
  esperamOEnvio.value.filter(item => item.can_send_all)
);
const mandaATodas = computed(() => recebemJuntas.value.length > 1);
const queremOMaterial = computed(() => {
  if (mandaATodas.value) return recebemJuntas.value;
  if (esperamOEnvio.value.length) return esperamOEnvio.value;
  return toSee.value.filter(
    item => item.can_turn_on_private || item.kind === 'material_paused'
  );
});
// Quem estava na fila quando o privado foi desligado esperava uma mensagem, não sempre um material.
const tituloDoBloco = pendente => {
  if (queremOMaterial.value.some(item => item.kind === 'queue_off'))
    return 'WAITING_TITLE';
  return pendente ? 'PENDING_TITLE' : 'TITLE';
};
const blocoDoMaterial = computed(() => {
  const [primeiro] = queremOMaterial.value;
  if (!primeiro) return null;
  if (mandaATodas.value)
    return {
      title: tituloDoBloco(true),
      text: 'PENDING_ALL_TEXT',
      botao: 'mandar',
      junta: true,
    };
  if (esperamOEnvio.value.length)
    return { title: tituloDoBloco(true), text: 'PENDING_TEXT' };
  const varias = queremOMaterial.value.length > 1;
  // Quem não pode mudar o cuidado lê a quem pedir, mesmo com uma pessoa só: o cartão não tem botão.
  if (!props.canManage)
    return {
      title: tituloDoBloco(false),
      text: primeiro.can_turn_on_private ? 'ASK' : 'ASK_PAUSED',
      junta: varias,
    };
  if (!varias) return null;
  return primeiro.can_turn_on_private
    ? {
        title: tituloDoBloco(false),
        text: 'TEXT',
        botao: 'ligar',
        junta: true,
      }
    : {
        title: tituloDoBloco(false),
        text: 'PAUSED',
        botao: 'voltar',
        junta: true,
      };
});
const noBloco = item =>
  Boolean(blocoDoMaterial.value) && queremOMaterial.value.includes(item);
const botaoNoCartao = item =>
  props.canManage &&
  !blocoDoMaterial.value &&
  queremOMaterial.value.includes(item);
const vendoOMaterial = ref(false);
// #4009: no recado de quem é próximo não há "Chamar no privado": responder ao comentário é a ação do cartão, com cara de botão. Sem o
// post por dentro, ou sem a certeza de que os comentários aparecem lá, o botão abre o post na rede; sem o endereço dele, uma linha
// diz por onde responder.
const pedeResposta = item => item.kind === 'close_person' && props.canManage;
const respondeAqui = item => pedeResposta(item) && props.respostaCerta;
const respondeNoApp = item =>
  pedeResposta(item) &&
  (!props.canReply || props.respostaCerta === false) &&
  !item.conversation_path;
const linkNaRede = item =>
  props.linkDoPost || linkSeguro(props.data.post_links?.[item.network]);
// Na rede, a pessoa cai no post e ainda procura o comentário: a linha diz de quem ele é.
const ondeResponder = item => {
  const dados = {
    rede: NOMES[item.network],
    quem: item.author ? handle(item) : t(`${KEY}.THIS_COMMENT`),
  };
  if (linkNaRede(item))
    return t(`${KEY}.FIND_ON_NETWORK${item.author ? '' : '_NO_NAME'}`, dados);
  return t(`${KEY}.ANSWER_IN_APP${props.noAnuncio ? '_AD' : ''}`, dados);
};
// Também não recebeu, e não está na conta do "Mandar para as N pessoas": o cartão diz por quê.
const proximaForaDoEnvio = item =>
  item.close_person && mandaATodas.value && esperamOEnvio.value.includes(item);
// Ao lado do "Mandar para as N pessoas", o botão dela diz que é só para ela, com contorno: o azul cheio fica com o envio de todos.
const rotuloDoPrivado = item => {
  if (privadoDe(item)?.erro) return `${KEY}.SEND_PRIVATE.RETRY`;
  return `${KEY}.SEND_PRIVATE.${proximaForaDoEnvio(item) ? 'THIS_PERSON' : 'BUTTON'}`;
};
const ariaDoPrivado = item =>
  proximaForaDoEnvio(item)
    ? t(`${KEY}.ANSWER_ARIA`, {
        acao: t(rotuloDoPrivado(item)),
        nome: handle(item),
      })
    : t(`${KEY}.SEND_PRIVATE.ARIA`, { nome: handle(item) });
const comAviso = item => comBotao(item) || Boolean(privadoDe(item));
const textoDoPrivado = item => {
  const estado = privadoDe(item);
  if (estado?.fase === 'na_fila')
    return t(`${KEY}.SEND_PRIVATE.QUEUED`, { nome: handle(item) });
  // A conexão vencida é explicada uma vez, no aviso do grupo.
  if (!estado?.erro || CONEXAO.includes(estado.erro)) return '';
  return t(`${KEY}.SEND_PRIVATE.ERRORS.${estado.erro}`, {
    rede: NOMES[item.network],
    ver: t(`${KEY}.${props.noAnuncio ? 'SEE_ON_AD' : 'SEE_ON_POST'}`),
  });
};
// O que saiu da lista depois de o pedido sair ("Pronto") ou sem ser por ele ("já foi respondido"): um aviso fixo no topo
// de "Esperando você", que não morre com o cartão.
const avisos = computed(() =>
  Object.entries(props.privados)
    .filter(([, estado]) => ['saiu', 'sumiu'].includes(estado.fase))
    .map(([id, estado]) => ({ id, ...estado }))
);
const textoDoAviso = aviso =>
  aviso.fase === 'saiu'
    ? t(`${KEY}.SEND_PRIVATE.DONE`, {
        nome: nomeDoAutor({ author: aviso.autor, network: aviso.network }),
      })
    : t(`${KEY}.SEND_PRIVATE.GONE`);
// Quando o botão some (o pedido foi para a fila, a recusa chegou, o comentário saiu da lista), o foco vai ao aviso que o
// substitui: quem usa o teclado ou o leitor de tela não fica sem lugar.
const avisoDoGrupo = ref(null);
const guardarAvisoDoGrupo = (grupo, elemento) => {
  if (grupo.key === 'waiting') avisoDoGrupo.value = elemento;
};
const avisosDoCartao = {};
const guardarAviso = (id, elemento) => {
  if (elemento) avisosDoCartao[id] = elemento;
  else delete avisosDoCartao[id];
};
watch(
  () => props.privados,
  async (novo, antigo) => {
    await nextTick();
    const mudou = Object.keys(novo).filter(
      id => novo[id].fase !== antigo?.[id]?.fase
    );
    const noGrupo = mudou.some(
      id =>
        ['saiu', 'sumiu'].includes(novo[id].fase) ||
        CONEXAO.includes(novo[id].erro)
    );
    if (noGrupo) {
      avisoDoGrupo.value?.focus();
      return;
    }
    const aviso = mudou.find(id =>
      ['na_fila', 'recusou'].includes(novo[id].fase)
    );
    if (aviso) avisosDoCartao[aviso]?.focus();
  }
);
// #3489: onde o botão existe, o motivo fala dele ("chame no privado"), e não manda só responder no comentário.
const COM_PRIVADO = [
  'skipped',
  'unread',
  'not_caught',
  'no_private',
  'kept',
  'waiting',
  'failed',
  ...ESPERAM_O_MATERIAL,
];
const textoDoMotivo = item => {
  // Quem só vê não é a pessoa que o recado espera.
  if (item.kind === 'close_person' && !props.canManage)
    return `${KEY}.KIND.close_person_view`;
  if (proximaForaDoEnvio(item)) return `${KEY}.CLOSE_PERSON_MATERIAL`;
  if (noComentario.value && COM_RESPOSTA[item.kind])
    return `${KEY}.KIND.${COM_RESPOSTA[item.kind]}`;
  if (comBotao(item) && COM_PRIVADO.includes(item.kind))
    return `${KEY}.${conexao.value ? 'KIND_PRIVADO_SEM_CONEXAO' : 'KIND_PRIVADO'}.${item.kind}`;
  return `${KEY}.KIND.${item.kind}`;
};
// #4010: os que a rede recusou e ainda não ganharam outra tentativa. Um só fica no cartão dele, com o botão de sempre; com mais de um,
// um botão para todos, e a lista recolhida. Com a conexão vencida todos falhariam igual: o caminho é conectar.
const [DefineGrupo, Grupo] = createReusableTemplate();
const recusados = computed(() =>
  props.canManage && !props.semLeitura && !conexao.value
    ? toSee.value.filter(item => item.can_retry)
    : []
);
const paraTodos = computed(() => recusados.value.length > 1);
const vendoTodos = ref(false);
// A lista longa começa curta: os primeiros, e um botão para o resto.
const PRIMEIROS = 5;
const vendoOResto = ref(false);
// O cartão de quem o botão de todos resolve não repete o motivo nem o botão.
const peloDeTodos = item => paraTodos.value && recusados.value.includes(item);
const recolhido = item =>
  (peloDeTodos(item) && !vendoTodos.value) ||
  (noBloco(item) && blocoDoMaterial.value.junta && !vendoOMaterial.value);
// Quem está no bloco do material vem abaixo do que já estava à vista, e cada parte começa curta por si: abrir a lista não esconde uma
// reclamação, e os cartões de que o bloco fala não ficam no resto. Quem acabou de ser chamado sai do bloco, mas não muda de lugar.
const noFimDaLista = item =>
  noBloco(item) || ESPERAM_O_MATERIAL.includes(item.kind);
const partes = group => {
  if (group.key !== 'waiting') return [group.items];
  const aVista = group.items.filter(item => !recolhido(item));
  return [
    aVista.filter(item => !noFimDaLista(item)),
    aVista.filter(noFimDaLista),
  ];
};
const doGrupo = group => partes(group).flat();
const daLista = group =>
  group.key === 'waiting' && !vendoOResto.value
    ? partes(group).flatMap(parte => parte.slice(0, PRIMEIROS))
    : doGrupo(group);
const oResto = group => doGrupo(group).length - daLista(group).length;
// A rede deste cuidado, para o aviso dizer quem limita ou recusou. O anúncio no Facebook é lido pelos Anúncios da Meta: quem volta é
// a Meta, não o Facebook.
const rede = computed(() => props.data.network || 'instagram');
const pelosAnuncios = computed(
  () =>
    props.data.status === 'not_connected' ||
    (props.noAnuncio && rede.value === 'facebook')
);
const aRede = computed(() =>
  t(`${KEY}.QUEUE.WHO_MIDDLE.${pelosAnuncios.value ? 'both' : rede.value}`)
);
const quemLimita = computed(() => t(`${KEY}.QUEUE.WHO.${rede.value}`));
const contado = (chave, count, extra = {}) =>
  t(chave, { count: format(count), ...extra }, count);
const verNoPost = computed(() =>
  t(`${KEY}.${props.noAnuncio ? 'SEE_ON_AD' : 'SEE_ON_POST'}`)
);
const erroDoPedido = qual =>
  props.deNovo.erro && (props.deNovo.qual || 'mandarDeNovo') === qual
    ? t(`${KEY}.SEND_PRIVATE.ERRORS.${props.deNovo.erro}`, {
        rede: quemLimita.value,
        ver: verNoPost.value,
      })
    : '';
const erroDoDeNovo = computed(() => erroDoPedido('mandarDeNovo'));
// A internet caiu no toque: não dá para saber se o pedido chegou, e tocar de novo não manda duas vezes (quem confere é o servidor).
const erroDoEnvio = computed(() =>
  props.deNovo.erro === 'rede' && props.deNovo.qual === 'mandarATodos'
    ? t(`${KEY}.MATERIAL.NOT_STARTED`)
    : erroDoPedido('mandarATodos')
);
const blocoComErro = computed(
  () => blocoDoMaterial.value?.botao === 'mandar' && Boolean(erroDoEnvio.value)
);
// Os avisos da fila, no alto: o "Tentar de novo" em andamento e quem espera a vez no limite por hora. Pausado, a fila fica parada
// até o cuidado voltar.
const fila = computed(() => props.data.queue || {});
const mandandoDeNovo = computed(() => fila.value.retrying?.length || 0);
const avisosDaFila = computed(() => {
  if (props.semLeitura) return [];
  const { waiting = 0, hours = 0 } = fila.value;
  const parados = waiting + mandandoDeNovo.value;
  if (!on.value)
    return parados
      ? [
          {
            key: 'paused',
            icon: 'i-lucide-pause',
            title: contado(`${KEY}.QUEUE.PAUSED`, parados),
            text: t(`${KEY}.QUEUE.PAUSED_HINT`),
          },
        ]
      : [];
  // #4039: o dono desligou o privado com gente na fila. O servidor tira um por vez: até lá, ninguém recebe, e a tela não promete.
  if (!noPrivado.value)
    return saindoDaFila.value
      ? [
          {
            key: 'leaving',
            icon: 'i-lucide-clock',
            title: contado(`${KEY}.QUEUE.LEAVING`, saindoDaFila.value),
            text: contado(`${KEY}.QUEUE.LEAVING_HINT`, saindoDaFila.value),
            // Quem já voltou para o dono traz o mesmo botão no bloco ou no cartão.
            ligar: props.canManage && !queremOMaterial.value.length,
          },
        ]
      : [];
  return [
    mandandoDeNovo.value && {
      key: 'retrying',
      icon: 'i-lucide-loader-circle motion-safe:animate-spin',
      // Quem pediu o material não recebeu nada antes: não é "de novo".
      title: contado(
        `${KEY}.${fila.value.first_send ? 'MATERIAL' : 'RETRY_ALL'}.GOING`,
        mandandoDeNovo.value
      ),
      // Sem a lista do pedido, não haverá um total no fim: a tela só diz o que sabe.
      text: t(
        `${KEY}.RETRY_ALL.${fila.value.total_unknown ? 'GOING_REST' : 'GOING_HINT'}`
      ),
    },
    waiting && {
      key: 'waiting',
      icon: 'i-lucide-clock',
      title: `${contado(`${KEY}.QUEUE.LEFT`, waiting)} ${contado(`${KEY}.QUEUE.HOURS`, hours)}`,
      text: t(`${KEY}.QUEUE.HINT`, { rede: quemLimita.value }),
    },
  ].filter(Boolean);
});
// O resultado do último "Tentar de novo", quando ele acaba: todas, só algumas ou nenhuma. Em "só para quem segue", o que saiu foi o
// botão. Sem conseguir ler os comentários, não dá para dizer quem ficou de fora.
const resultado = computed(() => {
  if (props.semLeitura || props.data.status !== 'ready') return null;
  if (!noPrivado.value) return null;
  const { retried = 0, missed = 0 } = fila.value;
  if (mandandoDeNovo.value || !(retried || missed)) return null;
  // Ninguém recebeu e dá para tentar por todos: quem diz é o bloco do "Tentar de novo", com o botão.
  if (!retried && paraTodos.value) return null;
  if (!retried)
    return {
      ok: false,
      ninguem: true,
      texto: fila.value.first_send
        ? contado(`${KEY}.MATERIAL.NONE_SENT`, missed, {
            rede: quemLimita.value,
          })
        : contado(`${KEY}.RETRY_ALL.NONE`, missed, { rede: aRede.value }),
    };
  const frase = contado(
    `${KEY}.RETRY_ALL.${soSeguidor.value ? 'SENT_BUTTON' : 'SENT'}`,
    retried
  );
  // Quem faltou está logo abaixo, no bloco do "Tentar de novo": aqui fica só a boa notícia.
  if (missed && paraTodos.value && recusados.value.length >= missed)
    return { ok: true, texto: frase };
  return {
    ok: !missed,
    texto: missed
      ? `${frase} ${contado(`${KEY}.RETRY_ALL.MISSED`, missed)}`
      : t(`${KEY}.RETRY_ALL.DONE`, { frase }),
  };
});
// O último pedido por todos acabou sem ninguém receber.
const ninguemRecebeu = computed(
  () =>
    !mandandoDeNovo.value && !fila.value.retried && Boolean(fila.value.missed)
);
// #4039: a rede recusou o envio para todos, e o aviso do alto manda responder no comentário: o botão abre a caixa de resposta. O mesmo no
// recado de quem é próximo (#4009).
const abreAResposta = item =>
  respondeAli(item) ||
  respondeAqui(item) ||
  (ninguemRecebeu.value && peloDeTodos(item));
const rotuloDoComentario = item => {
  if (abreAResposta(item)) return `${KEY}.REPLY_COMMENT`;
  return `${KEY}.${props.noAnuncio ? 'SEE_ON_AD' : 'SEE_ON_POST'}`;
};
// Várias pessoas que passaram dos 7 dias: o motivo é um só, dito uma vez no alto do grupo.
const vencidos = computed(() =>
  toSee.value.filter(item => item.kind === 'expired')
);
const variosVencidos = computed(() => vencidos.value.length > 1);
// O cartão não repete o que o aviso no alto já disse.
const ditoNoAlto = item =>
  peloDeTodos(item) ||
  noBloco(item) ||
  (variosVencidos.value && item.kind === 'expired') ||
  (resultado.value?.ninguem && item.kind === 'failed' && item.owner_tried_at);
// Quem tocou em "Tentar de novo" perde o botão de vista: o foco vai ao aviso que o substitui, ou ao erro, junto do botão.
const avisoDaFila = ref(null);
const erroNoBotao = ref(null);
const erroNoEnvio = ref(null);
watch(
  () => props.deNovo.indo,
  async indo => {
    if (indo) return;
    await nextTick();
    const erro = erroDoEnvio.value ? erroNoEnvio : erroNoBotao;
    (props.deNovo.erro ? erro : avisoDaFila).value?.focus();
  }
);
const hidden = computed(() =>
  (props.data.hidden || []).map(item => ({ ...item, kind: 'hidden' }))
);
const before = computed(() =>
  props.data.para_quem || noComentario.value
    ? toSee.value.filter(item => BEFORE_KINDS.includes(item.kind))
    : []
);
const deixados = computed(() =>
  noComentario.value ? toSee.value.filter(item => item.kind === 'skipped') : []
);
const groups = computed(() => [
  {
    key: 'waiting',
    title: 'TO_SEE',
    items: toSee.value.filter(
      item => !before.value.includes(item) && !deixados.value.includes(item)
    ),
  },
  ...(before.value.length
    ? [{ key: 'before', title: 'BEFORE', items: before.value, read: true }]
    : []),
  ...(deixados.value.length
    ? [{ key: 'left', title: 'LEFT', items: deixados.value }]
    : []),
  ...(hidden.value.length
    ? [{ key: 'hidden', title: 'HIDDEN', items: hidden.value }]
    : []),
]);
// O que espera o dono vem antes dos números. O resultado do "Tentar de novo" e a pausa vêm antes dele. Com gente saindo da fila, "nada
// esperando" seria mentira: o grupo vazio não aparece.
const noAlto = computed(() =>
  groups.value.slice(0, groups.value[0]?.items.length ? 1 : 0)
);
const embaixo = computed(() =>
  groups.value
    .slice(noAlto.value.length)
    .filter(group => group.items.length || !saindoDaFila.value)
);
const resultLine = computed(() =>
  linhaDoResultado(t, props.data.network, props.data.results, format)
);
const startedText = computed(() => {
  const MODO = 'META_ADS_COMMENTS_AI.MODO';
  const CAMINHO = 'META_ADS_COMMENTS_AI.CAMINHO';
  if (props.started === 'queued') {
    if (noComentario.value) return t(`${MODO}.STARTED_OLD`);
    return t(
      soSeguidor.value ? `${CAMINHO}.STARTED_OLD` : `${KEY}.STARTED_OLD_QUEUED`
    );
  }
  if (!noPrivado.value) return t(`${MODO}.STARTED`);
  if (soSeguidor.value) return t(`${CAMINHO}.STARTED`);
  if (noComentario.value)
    return t(`${MODO}.STARTED_BOTH`, { who: props.data.para_quem });
  return props.data.para_quem
    ? t(`${KEY}.STARTED_DONO`, { who: props.data.para_quem })
    : t(`${KEY}.STARTED`);
});
</script>

<template>
  <DefineGrupo v-slot="{ group }">
    <section
      :data-ia-to-see="group.key"
      class="flex flex-col gap-3 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
    >
      <div
        class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between"
      >
        <h3 class="m-0 text-base font-semibold text-n-slate-12">
          {{
            group.items.length
              ? $t(`${KEY}.${group.title}`, { count: group.items.length })
              : $t(`${KEY}.${group.title}_TITLE`)
          }}
        </h3>
        <Button
          v-if="group.read && canManage && data.unanswered && !data.read_old"
          data-ia-read-old
          icon="i-lucide-send"
          :label="
            $t(
              noComentario
                ? 'META_ADS_COMMENTS_AI.MODO.OLD.CONFIRM'
                : `${KEY}.READ_OLD`
            )
          "
          class="!min-h-11 w-full shrink-0 !rounded-xl sm:w-auto"
          @click="emit('read-old')"
        />
      </div>
      <!-- #3489: o resultado de "Chamar no privado" que sai da lista fica aqui, no topo do grupo (região viva fixa, sem texto até haver). -->
      <div
        v-if="group.key === 'waiting'"
        :ref="elemento => guardarAvisoDoGrupo(group, elemento)"
        tabindex="-1"
        role="status"
        aria-live="polite"
        data-ia-private-notices
        class="flex flex-col gap-2 focus:outline-none [&:empty]:-mb-3"
      >
        <div
          v-if="conexao"
          data-ia-private-connection
          class="flex flex-col items-start gap-3 rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6"
        >
          <p
            class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12"
          >
            <span
              class="i-lucide-triangle-alert mt-1 size-4 shrink-0"
              aria-hidden="true"
            />
            {{
              $t(
                `${KEY}.SEND_PRIVATE.CONNECT.${peloAviso ? 'CURTO' : conexao.chave}`,
                {
                  rede: conexao.rede,
                  nome: conexao.nome,
                  count: conexao.count,
                },
                conexao.count
              )
            }}
            {{ textoDoConectar }}
          </p>
          <Button
            v-if="peloAviso"
            data-ia-private-ver-aviso
            color="slate"
            variant="faded"
            icon="i-lucide-arrow-up"
            :label="$t(`${KEY}.SEND_PRIVATE.CONNECT.VER_AVISO`)"
            class="!min-h-11 w-full !rounded-xl sm:w-auto"
            @click="emit('ver-aviso')"
          />
          <Button
            v-else-if="podeReconectar"
            data-ia-private-connect
            icon="i-lucide-plug"
            :label="rotuloDoConectar"
            class="!min-h-11 w-full !rounded-xl sm:w-auto"
            @click="
              emit('connect', conexao.anuncios ? 'meta_ads' : conexao.network)
            "
          />
        </div>
        <p
          v-for="aviso in avisos"
          :key="aviso.id"
          :data-ia-private-notice="aviso.fase"
          class="m-0 flex items-start gap-2 rounded-xl bg-n-teal-3 px-4 py-3 text-sm font-medium leading-6 text-n-teal-12"
        >
          <span
            class="mt-1 size-4 shrink-0"
            :class="aviso.fase === 'saiu' ? 'i-lucide-check' : 'i-lucide-info'"
            aria-hidden="true"
          />
          {{ textoDoAviso(aviso) }}
        </p>
      </div>
      <template v-if="group.key === 'waiting' && paraTodos">
        <div
          data-ia-retry-all
          class="flex items-start gap-3 rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6"
        >
          <span
            class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1 text-n-amber-11"
          >
            <span class="i-lucide-triangle-alert size-5" aria-hidden="true" />
          </span>
          <div class="flex min-w-0 flex-1 flex-col items-start gap-1">
            <p class="m-0 text-base font-semibold leading-6 text-n-slate-12">
              {{
                contado(
                  `${KEY}.RETRY_ALL.${ninguemRecebeu ? 'STILL_TITLE' : 'TITLE'}`,
                  recusados.length
                )
              }}
            </p>
            <p
              v-if="erroDoDeNovo"
              ref="erroNoBotao"
              tabindex="-1"
              role="alert"
              data-ia-retry-all-error
              class="m-0 flex items-start gap-2 text-sm font-medium leading-6 text-n-amber-12 focus:outline-none"
            >
              <span
                class="i-lucide-circle-alert mt-1 size-4 shrink-0"
                aria-hidden="true"
              />
              {{ erroDoDeNovo }}
            </p>
            <p v-else class="m-0 text-sm leading-6 text-n-slate-12">
              {{
                $t(
                  `${KEY}.RETRY_ALL.${ninguemRecebeu ? 'STILL_TEXT' : 'TEXT'}`,
                  { rede: quemLimita }
                )
              }}
            </p>
            <Button
              data-ia-retry-all-button
              icon="i-lucide-refresh-cw"
              :label="$t(`${KEY}.RETRY_ALL.BUTTON`)"
              :is-loading="deNovo.indo"
              :disabled="deNovo.indo"
              class="mt-2 !min-h-11 w-full !rounded-xl sm:w-auto"
              @click="emit('retry-all')"
            />
          </div>
        </div>
        <button
          type="button"
          data-ia-retry-all-see
          :aria-expanded="vendoTodos"
          class="inline-flex min-h-11 w-fit items-center gap-1.5 rounded-lg border-0 bg-transparent px-0 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
          @click="vendoTodos = !vendoTodos"
        >
          {{
            vendoTodos
              ? $t(`${KEY}.RETRY_ALL.CLOSE`)
              : contado(`${KEY}.RETRY_ALL.SEE`, recusados.length)
          }}
          <span
            class="size-4"
            :class="
              vendoTodos ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
            "
            aria-hidden="true"
          />
        </button>
      </template>
      <div
        v-if="group.key === 'waiting' && blocoDoMaterial"
        :data-ia-material-all="blocoDoMaterial.text"
        class="flex items-start gap-3 rounded-xl p-4 ring-1 ring-inset"
        :class="
          blocoComErro
            ? 'bg-n-amber-2 ring-n-amber-6'
            : 'bg-n-blue-2 ring-n-blue-4'
        "
      >
        <span
          class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1"
          :class="blocoComErro ? 'text-n-amber-11' : 'text-n-blue-11'"
        >
          <span
            class="size-5"
            :class="blocoComErro ? 'i-lucide-triangle-alert' : 'i-lucide-gift'"
            aria-hidden="true"
          />
        </span>
        <div class="flex min-w-0 flex-1 flex-col items-start gap-1">
          <p
            class="m-0 text-pretty text-base font-semibold leading-6 text-n-slate-12"
          >
            {{
              contado(
                `${KEY}.MATERIAL.${blocoDoMaterial.title}`,
                queremOMaterial.length
              )
            }}
          </p>
          <p
            v-if="blocoComErro"
            ref="erroNoEnvio"
            tabindex="-1"
            role="alert"
            data-ia-send-all-error
            class="m-0 text-sm font-medium leading-6 text-n-amber-12 focus:outline-none"
          >
            {{ erroDoEnvio }}
          </p>
          <p v-else class="m-0 text-sm leading-6 text-n-slate-12">
            {{ $t(`${KEY}.MATERIAL.${blocoDoMaterial.text}`) }}
          </p>
          <Button
            v-if="blocoDoMaterial.botao === 'mandar'"
            data-ia-send-all
            :icon="erroDoEnvio ? 'i-lucide-refresh-cw' : 'i-lucide-send'"
            :label="
              erroDoEnvio
                ? $t(`${KEY}.RETRY_ALL.BUTTON`)
                : contado(`${KEY}.MATERIAL.SEND_ALL`, queremOMaterial.length)
            "
            :is-loading="deNovo.indo"
            :disabled="deNovo.indo"
            class="mt-2 !min-h-11 w-full !rounded-xl sm:w-auto"
            @click="emit('send-all')"
          />
          <Button
            v-else-if="blocoDoMaterial.botao === 'voltar'"
            data-ia-material-resume
            icon="i-lucide-play"
            :label="$t(`${KEY}.RESUME`)"
            :is-loading="busy"
            class="mt-2 !min-h-11 w-full !rounded-xl sm:w-auto"
            @click="emit('resume')"
          />
          <Button
            v-else-if="blocoDoMaterial.botao"
            data-ia-turn-on-private
            icon="i-lucide-arrow-right"
            :label="$t(`${KEY}.MATERIAL.BUTTON`)"
            class="mt-2 !min-h-11 w-full !rounded-xl sm:w-auto"
            @click="emit('change', NO_PRIVADO)"
          />
        </div>
      </div>
      <button
        v-if="group.key === 'waiting' && blocoDoMaterial?.junta"
        type="button"
        data-ia-material-see
        :aria-expanded="vendoOMaterial"
        class="inline-flex min-h-11 w-fit items-center gap-1.5 rounded-lg border-0 bg-transparent px-0 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        @click="vendoOMaterial = !vendoOMaterial"
      >
        {{
          vendoOMaterial
            ? $t(`${KEY}.RETRY_ALL.CLOSE`)
            : contado(`${KEY}.RETRY_ALL.SEE`, queremOMaterial.length)
        }}
        <span
          class="size-4"
          :class="
            vendoOMaterial ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
          "
          aria-hidden="true"
        />
      </button>
      <div
        v-if="group.key === 'waiting' && variosVencidos"
        data-ia-expired-all
        class="flex items-start gap-3 rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6"
      >
        <span
          class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1 text-n-amber-11"
        >
          <span class="i-lucide-triangle-alert size-5" aria-hidden="true" />
        </span>
        <div class="flex min-w-0 flex-1 flex-col gap-1">
          <p
            class="m-0 text-pretty text-base font-semibold leading-6 text-n-slate-12"
          >
            {{ contado(`${KEY}.EXPIRED_ALL.TITLE`, vencidos.length) }}
          </p>
          <p class="m-0 text-sm leading-6 text-n-slate-12">
            {{ $t(`${KEY}.EXPIRED_ALL.TEXT`, { ver: verNoPost }) }}
          </p>
        </div>
      </div>
      <p v-if="!group.items.length" class="m-0 text-sm text-n-slate-11">
        {{
          semLeitura && group.key === 'waiting'
            ? $t(`${KEY}.TO_SEE_OFFLINE`, { rede: aRede })
            : $t(`${KEY}.TO_SEE_EMPTY`)
        }}
      </p>
      <ul
        v-else-if="daLista(group).length"
        class="m-0 flex list-none flex-col p-0 sm:gap-3"
      >
        <li
          v-for="item in daLista(group)"
          :key="item.id"
          :data-ia-to-see-row="item.kind"
          class="flex flex-col gap-3 rounded-xl p-4 ring-1 ring-inset ring-n-weak max-sm:rounded-none max-sm:border-0 max-sm:border-b max-sm:border-solid max-sm:border-n-weak max-sm:px-0 max-sm:ring-0 max-sm:last:border-b-0"
        >
          <p
            class="m-0 flex flex-wrap gap-x-1.5 text-sm font-medium text-n-slate-11"
          >
            <span>{{ handle(item) }}</span>
            <span v-if="quando(item)" aria-hidden="true">{{ PONTO }}</span>
            <span v-if="quando(item)" data-ia-quando class="font-normal">
              {{ quando(item) }}
            </span>
          </p>
          <p
            data-ia-comment
            class="m-0 inline-block w-fit max-w-full whitespace-pre-line break-words rounded-2xl bg-n-alpha-2 px-3 py-2 text-base text-n-slate-12"
          >
            {{ citado(item) }}
          </p>
          <p
            v-if="mostraMotivo(item) && !ditoNoAlto(item)"
            data-ia-reason
            class="m-0 text-sm"
            :class="
              ALERT_KINDS.includes(item.kind)
                ? 'text-n-amber-11'
                : 'text-n-slate-11'
            "
          >
            {{ $t(textoDoMotivo(item)) }}
          </p>
          <!-- A região viva existe antes do texto: o leitor de tela anuncia o que entra nela. -->
          <div
            v-if="comAviso(item)"
            :ref="elemento => guardarAviso(item.id, elemento)"
            tabindex="-1"
            role="status"
            aria-live="polite"
            data-ia-private-live
            class="flex flex-col gap-2 focus:outline-none [&:empty]:-mb-3"
          >
            <p
              v-if="textoDoPrivado(item)"
              :data-ia-private-status="
                privadoDe(item).erro ? 'error' : privadoDe(item).fase
              "
              class="m-0 flex items-start gap-2 text-sm font-medium leading-6"
              :class="
                privadoDe(item).erro ? 'text-n-amber-11' : 'text-n-slate-12'
              "
            >
              <span
                class="mt-1 size-4 shrink-0"
                :class="
                  privadoDe(item).erro
                    ? 'i-lucide-triangle-alert'
                    : 'i-lucide-clock'
                "
                aria-hidden="true"
              />
              {{ textoDoPrivado(item) }}
            </p>
          </div>
          <p
            v-if="semPrivado(item)"
            data-ia-private-none
            class="m-0 text-sm text-n-slate-11"
          >
            {{ $t(`${KEY}.SEND_PRIVATE.NONE`) }}
          </p>
          <p
            v-if="semPrivadoProMaterial(item)"
            data-ia-material-none
            class="m-0 text-sm text-n-slate-11"
          >
            {{
              $t(
                `${KEY}.${data.private_available === false ? 'MATERIAL' : 'SEND_PRIVATE'}.NONE`
              )
            }}
          </p>
          <p
            v-if="respondeNoApp(item)"
            data-ia-answer-in-app
            class="m-0 break-words text-sm text-n-slate-12"
          >
            {{ ondeResponder(item) }}
          </p>
          <div class="flex flex-row flex-wrap items-center gap-3 empty:hidden">
            <Button
              v-if="mostraBotao(item) && !peloDeTodos(item)"
              data-ia-send-private
              icon="i-lucide-send"
              :variant="proximaForaDoEnvio(item) ? 'outline' : 'solid'"
              :label="$t(rotuloDoPrivado(item))"
              :aria-label="ariaDoPrivado(item)"
              :is-loading="privadoDe(item)?.fase === 'enviando'"
              :disabled="privadoDe(item)?.fase === 'enviando'"
              class="!min-h-11 w-full whitespace-nowrap !rounded-xl sm:w-auto"
              :class="
                proximaForaDoEnvio(item) &&
                'hover:enabled:bg-n-alpha-2 focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-2 focus-visible:ring-offset-n-solid-1'
              "
              @click="emit('send-private', item.id)"
            />
            <Button
              v-if="botaoNoCartao(item) && item.kind === 'material_paused'"
              data-ia-material-resume
              icon="i-lucide-play"
              :label="$t(`${KEY}.RESUME`)"
              :is-loading="busy"
              class="!min-h-11 w-full whitespace-nowrap !rounded-xl sm:w-auto"
              @click="emit('resume')"
            />
            <Button
              v-else-if="botaoNoCartao(item)"
              data-ia-turn-on-private
              icon="i-lucide-arrow-right"
              :label="$t(`${KEY}.MATERIAL.BUTTON`)"
              class="!min-h-11 w-full whitespace-nowrap !rounded-xl sm:w-auto"
              @click="emit('change', NO_PRIVADO)"
            />
            <Button
              v-if="item.kind !== 'hidden' && item.conversation_path"
              data-ia-open-inbox
              :variant="principal(item) ? 'link' : 'faded'"
              color="slate"
              :icon="principal(item) ? '' : 'i-lucide-message-circle'"
              :label="$t(`${KEY}.OPEN_INBOX`)"
              class="!min-h-11 whitespace-nowrap !rounded-xl"
              :class="principal(item) && '!underline'"
              @click="emit('inbox', item.conversation_path)"
            />
            <a
              v-else-if="respondeNoApp(item) && linkNaRede(item)"
              :href="linkNaRede(item)"
              target="_blank"
              rel="noopener noreferrer"
              data-ia-open-in-app
              :aria-label="
                $t(`${KEY}.ANSWER_ARIA`, {
                  acao: $t(`${KEY}.REPLY_ON_NETWORK`, {
                    rede: NOMES[item.network],
                  }),
                  nome: handle(item),
                })
              "
              class="inline-flex min-h-11 w-full items-center justify-center gap-2 whitespace-nowrap rounded-xl bg-n-blue-11 px-4 text-sm font-medium text-white no-underline transition hover:bg-n-blue-12 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-2 focus-visible:ring-offset-n-solid-1 dark:bg-n-blue-9 dark:text-n-slate-1 dark:hover:bg-n-blue-11 sm:w-auto"
            >
              <span class="i-lucide-external-link size-4" aria-hidden="true" />
              {{ $t(`${KEY}.REPLY_ON_NETWORK`, { rede: NOMES[item.network] }) }}
            </a>
            <Button
              v-else-if="
                item.kind !== 'hidden' && canReply && !respondeNoApp(item)
              "
              data-ia-reply-comment
              :variant="abreAResposta(item) ? 'solid' : 'link'"
              :color="abreAResposta(item) ? 'blue' : 'slate'"
              :icon="
                abreAResposta(item)
                  ? 'i-lucide-reply'
                  : 'i-lucide-external-link'
              "
              :label="$t(rotuloDoComentario(item))"
              :aria-label="
                abreAResposta(item)
                  ? $t(`${KEY}.ANSWER_ARIA`, {
                      acao: $t(rotuloDoComentario(item)),
                      nome: handle(item),
                    })
                  : undefined
              "
              class="!min-h-11 whitespace-nowrap !rounded-xl"
              :class="{
                'w-full sm:w-auto': abreAResposta(item),
                '!underline': !abreAResposta(item),
              }"
              @click="
                emit('reply', {
                  id: item.id,
                  network: item.network,
                  responder: abreAResposta(item),
                })
              "
            />
          </div>
        </li>
      </ul>
      <Button
        v-if="group.key === 'waiting' && oResto(group)"
        data-ia-more
        variant="faded"
        color="slate"
        icon="i-lucide-chevron-down"
        :label="contado(`${KEY}.RETRY_ALL.MORE`, oResto(group))"
        class="!min-h-11 w-full !rounded-xl sm:w-auto sm:self-start"
        @click="vendoOResto = true"
      />
    </section>
  </DefineGrupo>

  <div
    v-if="avisosDaFila.length || resultado"
    ref="avisoDaFila"
    tabindex="-1"
    role="status"
    data-ia-queue
    class="flex flex-col gap-3 focus:outline-none"
  >
    <p
      v-if="resultado"
      data-ia-queue-notice="result"
      class="m-0 flex items-start gap-2 text-pretty rounded-2xl p-4 text-sm font-medium leading-6 sm:px-6"
      :class="
        resultado.ok
          ? 'bg-n-teal-3 text-n-teal-12'
          : 'bg-n-amber-2 text-n-amber-12 ring-1 ring-inset ring-n-amber-6'
      "
    >
      <span
        class="mt-1 size-4 shrink-0"
        :class="resultado.ok ? 'i-lucide-check' : 'i-lucide-triangle-alert'"
        aria-hidden="true"
      />
      {{ resultado.texto }}
    </p>
    <div
      v-for="aviso in avisosDaFila"
      :key="aviso.key"
      :data-ia-queue-notice="aviso.key"
      class="flex items-start gap-3 rounded-2xl bg-n-blue-2 p-4 ring-1 ring-inset ring-n-blue-4 sm:px-6"
    >
      <span
        class="flex size-9 shrink-0 items-center justify-center rounded-lg bg-n-solid-1 text-n-blue-11"
      >
        <span class="size-5" :class="aviso.icon" aria-hidden="true" />
      </span>
      <div class="flex min-w-0 flex-1 flex-col items-start gap-1">
        <p
          class="m-0 text-pretty text-base font-semibold leading-6 text-n-slate-12"
        >
          {{ aviso.title }}
        </p>
        <p class="m-0 text-pretty text-sm leading-6 text-n-slate-12">
          {{ aviso.text }}
        </p>
        <Button
          v-if="aviso.ligar"
          data-ia-queue-turn-on
          variant="outline"
          icon="i-lucide-arrow-right"
          :label="$t(`${KEY}.MATERIAL.BUTTON`)"
          class="mt-2 !min-h-11 w-full !rounded-xl !bg-n-solid-1 sm:w-auto"
          @click="emit('change', NO_PRIVADO)"
        />
      </div>
    </div>
  </div>

  <Grupo v-for="group in noAlto" :key="group.key" :group="group" />

  <section
    data-ia-on
    :data-ia-care="data.care"
    class="flex flex-col gap-4 rounded-2xl bg-n-solid-1 p-5 ring-1 ring-inset ring-n-weak sm:p-6"
  >
    <p
      v-if="started"
      role="status"
      data-ia-started
      class="m-0 flex items-start gap-2 rounded-xl bg-n-teal-3 px-4 py-3 text-sm font-medium text-n-teal-12"
    >
      <span class="i-lucide-check mt-0.5 size-4 shrink-0" aria-hidden="true" />
      {{ startedText }}
    </p>
    <div class="flex flex-wrap gap-2">
      <span
        data-ia-badge
        class="inline-flex w-fit items-center gap-1.5 rounded-full px-3 py-1 text-sm font-semibold"
        :class="corDoSelo"
      >
        <span class="size-4" :class="iconeDoSelo" aria-hidden="true" />
        {{ $t(`META_ADS_COMMENTS_AI.${selo}`, { rede: aRede }) }}
      </span>
      <span
        v-for="item in selos"
        :key="item.key"
        data-ia-badge-modo
        class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-blue-3 px-3 py-1 text-sm font-semibold text-n-blue-11"
      >
        <span class="size-4" :class="item.icon" aria-hidden="true" />
        {{ $t(item.key) }}
      </span>
    </div>
    <div
      v-if="on && quemResponde.length"
      data-ia-on-quem
      class="flex items-start gap-2 text-sm leading-6 text-n-slate-12"
      :class="
        semResposta &&
        'rounded-xl bg-n-amber-2 px-4 py-3 ring-1 ring-inset ring-n-amber-6'
      "
    >
      <span
        class="mt-1 size-4 shrink-0"
        :class="
          semResposta
            ? 'i-lucide-triangle-alert text-n-amber-11'
            : 'i-lucide-bot text-n-slate-11'
        "
        aria-hidden="true"
      />
      <div class="flex min-w-0 flex-col">
        <p v-for="frase in quemResponde" :key="frase" class="m-0">
          {{ frase }}
        </p>
        <router-link
          v-if="semResposta && parado && podeReligar"
          data-ia-on-abrir
          :to="
            accountScopedRoute('autonomia_agent_panel', { agentId: parado.id })
          "
          class="mt-2 inline-flex min-h-11 w-fit items-center rounded-lg bg-n-brand px-4 text-sm font-medium text-white no-underline hover:bg-n-brand/90 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-2"
        >
          {{ $t('META_ADS_COMMENTS_AI.QUEM.OPEN', { name: parado.name }) }}
        </router-link>
        <SabeDoAgente
          v-if="quemSabe"
          :agente="quemSabe"
          :onde="noAnuncio ? 'anuncio' : 'post'"
          :com-arquivo="Boolean(data.writes && data.care_id)"
          @so-deste="emit('change', 'material')"
        />
      </div>
    </div>

    <p v-if="!on" class="m-0 text-base font-medium leading-6 text-n-slate-12">
      {{ $t(`${KEY}.PAUSED_TEXT`) }}
    </p>
    <CaminhoResultado
      v-else-if="soSeguidor && Number(data.results?.path?.asked)"
      :path="data.results.path"
      :facebook="Number(data.results.facebook) || 0"
    />
    <div v-else-if="Number(data.results?.sent)" class="flex flex-col gap-1">
      <p
        data-ia-result
        class="m-0 text-2xl font-bold leading-tight tracking-tight text-n-slate-12 tabular-nums text-balance"
      >
        <!-- Singular e plural de cada número: "1 recebeu", "2 receberam", "1 respondeu". -->
        {{ resultLine }}
      </p>
      <p class="m-0 text-sm text-n-slate-11">
        {{ dicaDoResultado }}
      </p>
    </div>
    <p v-else-if="!respondidos" class="m-0 text-base leading-6 text-n-slate-11">
      {{ $t(`${KEY}.NO_RESULT`) }}
    </p>
    <p
      v-if="on && respondidos"
      data-ia-result-public
      class="m-0 text-n-slate-12"
      :class="
        noPrivado
          ? 'flex items-start gap-2 text-sm leading-6'
          : 'text-2xl font-bold leading-tight tracking-tight tabular-nums'
      "
    >
      <span
        v-if="noPrivado"
        class="i-lucide-message-circle-reply mt-1 size-4 shrink-0 text-n-slate-11"
        aria-hidden="true"
      />
      {{
        t(
          'META_ADS_COMMENTS_AI.MODO.RESULT',
          { count: format(respondidos) },
          respondidos
        )
      }}
    </p>

    <div
      data-ia-on-bar
      class="fixed inset-x-0 bottom-0 z-10 flex flex-nowrap items-center gap-2 border-0 border-t border-solid border-n-weak bg-n-solid-1 py-3 pe-4 ps-20 sm:static sm:border-0 sm:bg-transparent sm:p-0"
    >
      <Button
        v-if="!on && canManage"
        data-ia-resume
        :variant="queremOMaterial.length ? 'faded' : 'solid'"
        :color="queremOMaterial.length ? 'slate' : 'blue'"
        icon="i-lucide-play"
        :label="$t(`${KEY}.RESUME`)"
        :is-loading="busy"
        class="!min-h-11 !rounded-xl !px-3"
        @click="emit('resume')"
      />
      <Button
        data-ia-inbox
        :variant="destaqueDaCaixa ? 'solid' : 'faded'"
        :color="destaqueDaCaixa ? 'blue' : 'slate'"
        icon="i-lucide-inbox"
        :label="$t(`${KEY}.INBOX`)"
        class="!min-h-11 !rounded-xl !px-3"
        @click="emit('inbox')"
      />
      <Button
        v-if="on && canManage && !semLeitura"
        data-ia-pause
        variant="faded"
        color="slate"
        icon="i-lucide-pause"
        :label="$t(`${KEY}.PAUSE`)"
        :is-loading="busy"
        class="!min-h-11 !rounded-xl !px-3"
        @click="emit('pause')"
      />
    </div>

    <button
      v-if="canManage"
      type="button"
      data-ia-change
      class="inline-flex min-h-11 w-fit items-center gap-1.5 rounded-lg border-0 bg-transparent px-0 text-sm font-medium text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
      @click="emit('change')"
    >
      <span class="i-lucide-pencil size-4" aria-hidden="true" />
      {{ $t(`${KEY}.CHANGE`) }}
    </button>
  </section>

  <Grupo v-for="group in embaixo" :key="group.key" :group="group" />
</template>
