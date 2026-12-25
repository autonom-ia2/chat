<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  ref,
  shallowRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useElementSize, useEventListener, useWindowSize } from '@vueuse/core';
import wootConstants from 'dashboard/constants/globals';
import { useMapGetter } from 'dashboard/composables/store';
import { useDigitando } from 'dashboard/composables/useDigitando';
import { useReservarEspaco } from 'dashboard/composables/useEspacoDoGuia';
import { usePainelDoGuia } from 'dashboard/composables/usePainelDoGuia';
import { useAutonomiaGuideStore } from 'dashboard/store/modules/autonomiaGuide';
import { AINDA_TOCANDO } from 'dashboard/components-next/call/waha/estados';
import { useCallsStore } from 'dashboard/stores/calls';
import { useEscutaStore } from 'dashboard/stores/escuta';
import { useLigacoesWahaStore } from 'dashboard/stores/ligacoesWaha';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { telaConversa, useTelaTemGuia } from '../telaComGuia';
import { useAcaoDoGuia } from '../useAcaoDoGuia';
import BolinhaDaVoz from './BolinhaDaVoz.vue';
import CartaoDaVoz from './CartaoDaVoz.vue';
import { FASES } from './conversaPorVoz';
import {
  anterioresDaFila,
  botoesDoConserto,
  confirmaNoPainel,
  consertoRespondido,
  passouNaFrente,
  fraseDeQueMudou,
  temProxima,
  textoParaCliente,
} from './mensagemDoCartao';
import { fraseDeAgora, rostoDaBarra } from './rostoDaBarra';
import { SITUACOES, useVozDoGuia } from './useVozDoGuia';
import { usePrimeiroNome } from './usePrimeiroNome';
import {
  alturaDoTeclado,
  useVistaDoCelular,
  vistaBaixa,
} from './useVistaDoCelular';

// A barra da conversa por voz (#4086). Tem lugar próprio embaixo da tela, segue a pessoa entre as páginas e mostra, em
// texto, tudo o que a voz diz: quem não ouve usa do mesmo jeito.
const { t } = useI18n();
const route = useRoute();
const nome = usePrimeiroNome();
const accountId = useMapGetter('getCurrentAccountId');
const { width: larguraDaTela } = useWindowSize();
const digitando = useDigitando();
const { aberto: painelAberto, abrir: abrirPainel } = usePainelDoGuia();
const store = useAutonomiaGuideStore();
const {
  estado,
  encerrar,
  desligar,
  mudouALigacao,
  pararDeOuvir,
  escrever,
  voltarAFalar,
  abrirCampo,
  contar,
  escreverNaBarra,
  entrouNoSegredo,
  saiuDoSegredo,
  segredoErrado,
  pedidoACaminho,
} = useVozDoGuia();

const visivel = computed(() => estado.situacao !== SITUACOES.DESLIGADA);
// Ela entrou nos Primeiros passos (#4087): lá o Guia conversa na própria tela, e este sai, com o microfone desligado.
watch(telaConversa, conversa => conversa && desligar(), { immediate: true });
const acabou = computed(() => estado.situacao === SITUACOES.FIM);
const noCelular = computed(
  () => larguraDaTela.value < wootConstants.SMALL_SCREEN_BREAKPOINT
);
useVistaDoCelular(computed(() => visivel.value && noCelular.value));
// Com o teclado do celular aberto, a barra encolhe para a tela caber.
const comTeclado = computed(() => digitando.value && noCelular.value);

// O que espera o toque dela. Só o que foi proposto nesta conversa por voz: um cartão antigo fica no painel, também
// quando a conversa guardada termina de abrir depois.
const desde = ref(0);
const DE_OUTRO_ASSUNTO = {
  aguardando: 'FICOU_DE_LADO',
  executando: 'FICOU_NO_HISTORICO',
};
// A última proposta, também depois de decidida: o desfecho é contado por ela, e só na conversa em que foi feita.
const ultima = shallowRef(null);
const recusada = shallowRef(null);
watch(
  [() => visivel.value && !acabou.value, () => store.messages[0]?.id],
  ([ligada], [antes]) => {
    const { pedidoId, acaoEstado } = ultima.value || {};
    ultima.value = null;
    recusada.value = null;
    desde.value = store.messages[store.messages.length - 1]?.id || 0;
    // Só o que ainda esperava por ela, ou estava sendo feito, tem o que continuar ou contar.
    const recado = DE_OUTRO_ASSUNTO[acaoEstado];
    if (!ligada || !antes || !recado) return;
    // Reabriu a mesma conversa pelo histórico: as mensagens são outras, e o pedido é o mesmo.
    const mesma =
      pedidoId &&
      store.messages.find(item => item.acao && item.pedidoId === pedidoId);
    if (mesma) {
      ultima.value = mesma;
      desde.value = mesma.id - 1;
      return;
    }
    // Ela foi para outro assunto: o botão que a voz mandava tocar não está mais na tela.
    contar(t(`GUIA_VOZ.PARA_A_VOZ.${recado}`));
  },
  { immediate: true }
);
// A que não foi enviada ainda não respondeu ao que falta: o cartão continua no Guia escrito, e aqui também.
const enviadas = computed(() =>
  store.messages.filter(item => !item.naoEnviada)
);
const proposta = computed(
  () =>
    (visivel.value &&
      !acabou.value &&
      [...store.messages]
        .reverse()
        .find(
          item =>
            item.id > desde.value &&
            !consertoRespondido(enviadas.value, item) &&
            ['aguardando', 'executando'].includes(item.acaoEstado)
        )) ||
    null
);
// A campanha só se confirma no Guia escrito. As outras, onde ela estiver: com o painel aberto o cartão está lá, e um
// segundo aqui pareceria outra ação.
const soNoPainel = computed(
  () => proposta.value && confirmaNoPainel(proposta.value.acao)
);
// Na tela que já traz a conversa embutida, o painel lateral não aparece, mesmo aberto.
const telaTemGuia = useTelaTemGuia();
const painelNaTela = computed(() => painelAberto.value && !telaTemGuia.value);
const noPainel = computed(
  () => proposta.value && (painelNaTela.value || soNoPainel.value)
);
const chamadas = useCallsStore();
const ligacoes = useLigacoesWahaStore();
const escuta = useEscutaStore();
const duasLigacoes = computed(
  () =>
    (chamadas.hasActiveCall || chamadas.hasIncomingCall) &&
    ligacoes.ligacoes.length > 0
);
// Com duas ligações ele já para de ouvir no toque, antes de ela atender.
const emLigacao = computed(() =>
  Boolean(
    chamadas.hasActiveCall ||
      ligacoes.emCurso ||
      escuta.aoVivo ||
      duasLigacoes.value
  )
);
watch(emLigacao, mudouALigacao, { immediate: true });
// Atender vem antes: os dois cartões não cabem juntos numa tela baixa. Este volta quando ela sai da tela.
const ligacaoNaTela = computed(
  () =>
    emLigacao.value ||
    chamadas.hasIncomingCall ||
    ligacoes.ligacoes.some(({ estado: onde }) => AINDA_TOCANDO.includes(onde))
);
// Acabada a ligação, o aviso dela ("Ligação perdida") tem os próprios botões: um assunto por vez.
const lugarDaLigacao = computed(
  () => ligacaoNaTela.value || ligacoes.ligacoes.length > 0
);
const cartao = computed(() =>
  noPainel.value || lugarDaLigacao.value ? null : proposta.value
);
// Com ligação na tela, o único botão da barra é "Parar de ouvir", e só com o microfone aberto: "Voltar a falar" faria o
// Guia ouvir o cliente, e "Encerrar" já é o da ligação.
const microfoneAberto = computed(() =>
  [SITUACOES.LIGADA, SITUACOES.LIGANDO].includes(estado.situacao)
);
// Em pausa e sem botão, ela dá lugar aos cartões: com o celular deitado, já com uma ligação.
const daLugar = computed(() => {
  if (!emLigacao.value || microfoneAberto.value) return '';
  return duasLigacoes.value
    ? '[@media(max-height:45rem)]:hidden'
    : '[@media(max-height:31rem)]:hidden';
});
const { confirmarAcao, recusarAcao } = useAcaoDoGuia({
  aoConfirmar: () => {},
});
// O cartão volta com "Mandar" onde estava o "Fechar" ou o "Recusar" da ligação: o segundo toque de um toque duplo não vale.
const TOQUE_DUPLO_MS = 600;
let voltouEm = 0;
const decidir = fazer => {
  if (Date.now() - voltouEm >= TOQUE_DUPLO_MS) fazer(cartao.value);
};
const chamar = ref(false);
// #4085 — a próxima da fila aparece sem ninguém falar dela: antes de mandar tocar no botão, a voz diz do que se trata.
let apresentacao = '';
const contarDoCartao = recado => {
  contar([apresentacao, recado].filter(Boolean).join(' '));
  // Com a voz caída ninguém ouviu: ela apresenta o cartão quando volta.
  if (estado.situacao === SITUACOES.LIGADA) apresentacao = '';
};
// O cartão que perguntou o que falta, e o que ela já tinha dito: { cartao, ditas }. Na conversa reaberta os balões são
// outros, com os mesmos números.
let perguntou = null;
const qualCartao = ({ id, pedidoId }) => pedidoId || id;
const falasDela = () =>
  store.messages
    .filter(({ message_type: quem }) => quem === 'user')
    .map(({ idDoEnvio, pedidoDaPergunta }) => idDoEnvio || pedidoDaPergunta);
const guardarAPergunta = item => {
  perguntou = { cartao: qualCartao(item), ditas: falasDela() };
};
// Falta algo na campanha: a voz pergunta o que falta, e não pede o "sim".
const conserto = computed(() => proposta.value?.acao.descricao.conserto);
const contarOQueFalta = () => {
  const { falta, rotulo, mesmo_assim: assim, agora } = conserto.value;
  const aberto = painelAberto.value;
  // #4085 — tocou depois da hora marcada: nada saiu, e quem escolhe é ela.
  if (agora) {
    const recado = t('GUIA_VOZ.PARA_A_VOZ.HORA_PASSOU', { falta });
    const onde = aberto
      ? t('GUIA_VOZ.PARA_A_VOZ.HORA_PASSOU_BOTOES', {
          agora: assim,
          outra: rotulo,
        })
      : t('GUIA_VOZ.PARA_A_VOZ.FECHOU_O_PAINEL', { botao: t('GUIA_VOZ.VER') });
    contarDoCartao(`${recado} ${onde}`);
    escreverNaBarra(falta);
    return;
  }
  const recados = [
    t('GUIA_VOZ.PARA_A_VOZ.CONSERTO', {
      falta,
      botao: aberto ? botoesDoConserto(conserto.value) : t('GUIA_VOZ.VER'),
    }),
  ];
  if (aberto && assim)
    recados.push(t('GUIA_VOZ.PARA_A_VOZ.MESMO_ASSIM', { botao: assim }));
  contarDoCartao(recados.join(' '));
};
const esperaOToque = computed(
  () => proposta.value?.acaoEstado === 'aguardando'
);
// Ela fechou o Guia antes de confirmar: um toque traz o cartão de volta.
const faltaVer = computed(
  () => esperaOToque.value && soNoPainel.value && !painelAberto.value
);
// Com a ligação na tela, o que não está à vista espera por ela.
const pedidoGuardado = computed(
  () =>
    esperaOToque.value &&
    lugarDaLigacao.value &&
    (!noPainel.value || faltaVer.value)
);
// A voz fala do botão que está na tela: o do painel ou, com ele fechado, o que o traz de volta.
const contarOndeToca = () => {
  if (pedidoGuardado.value) {
    contarDoCartao(t('GUIA_VOZ.PARA_A_VOZ.CHEGOU_LIGACAO'));
    return;
  }
  if (conserto.value) {
    contarOQueFalta();
    return;
  }
  if (!noPainel.value) {
    contarDoCartao(t('GUIA_VOZ.PARA_A_VOZ.CARTAO'));
    return;
  }
  contarDoCartao(
    painelAberto.value
      ? t('GUIA_VOZ.PARA_A_VOZ.NO_PAINEL', {
          botao: t('AUTONOMIA_GUIDE.ACTION.CONFIRM'),
        })
      : t('GUIA_VOZ.PARA_A_VOZ.FECHOU_O_PAINEL', { botao: t('GUIA_VOZ.VER') })
  );
};
// #4085 — ela respondeu à outra campanha, e o cartão de antes voltou a ser o da vez: a voz espera o Guia terminar.
let esperaOGuia = false;
// Ela já respondeu ao que falta: o pedido espera para sair, ou o Guia ainda trabalha nele.
const jaRespondeu = () =>
  esperaOGuia ||
  (Boolean(conserto.value) &&
    (pedidoACaminho() ||
      (perguntou?.cartao === qualCartao(proposta.value) &&
        falasDela().some(numero => !perguntou.ditas.includes(numero)))));
// A campanha que chega durante a ligação não cobre a tela: o painel abre quando a ligação sai.
let abrirDepois = false;
let abertura;
// O botão mudou de lugar e de nome.
watch([painelAberto, painelNaTela, lugarDaLigacao], (_, [, , haviaLigacao]) => {
  if (haviaLigacao && !lugarDaLigacao.value) {
    voltouEm = Date.now();
    if (abrirDepois) {
      // Passado o toque duplo: o botão dele também pode cair embaixo do dedo. Conta da última ligação que saiu.
      clearTimeout(abertura);
      abertura = setTimeout(() => {
        if (lugarDaLigacao.value) return;
        abrirDepois = false;
        if (faltaVer.value) abrirPainel();
      }, TOQUE_DUPLO_MS);
      return;
    }
  }
  if (esperaOToque.value && !jaRespondeu()) contarOndeToca();
});
// A voz que volta da pausa ou de uma queda é outra sessão, e não sabe do cartão que ficou esperando.
watch(
  () => estado.situacao,
  (agora, antes) => {
    if (
      agora === SITUACOES.LIGADA &&
      [SITUACOES.LIGANDO, SITUACOES.CAIU].includes(antes) &&
      esperaOToque.value &&
      !jaRespondeu()
    )
      contarOndeToca();
  }
);
const mostrarOCartao = () => {
  abrirDepois = faltaVer.value && lugarDaLigacao.value;
  if (faltaVer.value && !abrirDepois) abrirPainel();
  else contarOndeToca();
};
// Até a voz falar do cartão novo, o que ela disser ainda é do que veio antes: o "sim" dele, que pode chegar atrasado, não
// chama a atenção para este.
let falaDeAntes = false;
watch(
  () => proposta.value?.id,
  id => {
    chamar.value = false;
    if (!id || id === ultima.value?.id) return;
    const voltou = id < ultima.value?.id;
    ultima.value = proposta.value;
    esperaOGuia = voltou && store.temPendente();
    // A que chegou parada só aparece aqui depois do toque: já não há o que mandar tocar.
    if (proposta.value.acaoEstado === 'executando') return;
    if (conserto.value) guardarAPergunta(proposta.value);
    const { fila, descricao } = proposta.value.acao;
    // Com quantas pessoas, a frase da campanha não traz o nome, que vem à parte.
    const acao = [descricao.campanha, descricao.frase]
      .filter(Boolean)
      .join(': ');
    const semAviso =
      voltou ||
      fila?.posicao > 1 ||
      passouNaFrente(store.messages, proposta.value);
    falaDeAntes = estado.quem === 'pessoa' || semAviso;
    apresentacao = semAviso ? t('GUIA_VOZ.PARA_A_VOZ.PROXIMA', { acao }) : '';
    if (!esperaOGuia) mostrarOCartao();
  },
  // Depois de a troca de conversa acertar o `desde`: um cartão antigo não passa por novo.
  { flush: 'post' }
);
watch(
  () => store.temPendente(),
  () => {
    if (!esperaOGuia || store.temPendente()) return;
    esperaOGuia = false;
    // Com a resposta veio outro cartão: é dele que a voz fala.
    if (esperaOToque.value && proposta.value.id === ultima.value?.id)
      mostrarOCartao();
  },
  { flush: 'post' }
);
watch(
  () => [estado.quem, estado.frase],
  ([quem, frase]) => {
    if (quem !== 'pessoa') falaDeAntes = false;
    else if (frase && cartao.value && !falaDeAntes) chamar.value = true;
  }
);
// Sem motivo conhecido, o painel manda fazer na tela; aqui o Guia já se oferece para tentar.
const semMotivo = ({ acaoResultado }) =>
  acaoResultado === t('AUTONOMIA_GUIDE.ACTION.FAILED_GENERIC');
const motivoDe = item =>
  semMotivo(item) ? t('GUIA_VOZ.NAO_CONSEGUI') : item.acaoResultado;
// Escrito, o motivo sozinho não diz que o pedido não foi feito.
const naoFoiFeito = item => {
  if (semMotivo(item)) return motivoDe(item);
  const chave = textoParaCliente(item.acao) ? 'MENSAGEM_NAO_FOI' : 'NAO_DEU';
  return `${t(`GUIA_VOZ.${chave}`)} ${item.acaoResultado}`;
};
// Tentar de novo com o motivo ainda de pé falharia igual: aí a oferta é resolver.
const oferta = falharam =>
  t(
    falharam.every(semMotivo)
      ? 'GUIA_VOZ.TENTAR_DE_NOVO'
      : 'GUIA_VOZ.AJUDO_A_RESOLVER'
  );
// #4212 — a que chegou parada, porque a antiga já foi, fica no fim da fila e não pergunta nada.
const segueOutra = item => {
  if (!temProxima(item)) return false;
  const depois = store.messages.filter(({ id, acao }) => id > item.id && acao);
  return !depois.length || depois.some(({ acao }) => !acao.ja_foi);
};
// O que não deu certo antes, na mesma fila. A voz volta a isso só no fim, com todas respondidas.
const faltouNaFila = item =>
  segueOutra(item)
    ? []
    : anterioresDaFila(store.messages, item)
        .filter(({ acaoEstado }) => acaoEstado === 'falhou')
        .reverse();
const contarComOQueFaltou = (recado, escrito, faltou, chave) => {
  if (!faltou.length) {
    contar(recado, escrito);
    return;
  }
  const acoes = faltou
    .map(item => `${item.acao.descricao.frase} (${motivoDe(item)})`)
    .join('; ');
  const motivo = [...new Set(faltou.map(motivoDe))].join(' ');
  contar(
    `${recado} ${t(`GUIA_VOZ.PARA_A_VOZ.${chave}`, { acoes })}`,
    `${escrito} ${t('GUIA_VOZ.FALTOU', { motivo })} ${oferta(faltou)}`
  );
};
const AINDA_ABERTA = ['aguardando', 'executando'];
const fraseNoToque = ref('');
// Do desfecho até ela falar de novo, o que o Guia disser é sobre isso.
const contando = ref(false);
watch(
  () => estado.quem,
  quem => {
    if (quem === 'pessoa') contando.value = false;
  }
);
const contarDesfecho = item => {
  const resultado = item.acaoResultado;
  // #4085 — nada foi feito por este cartão: quem leva ao que vale é o painel.
  if (item.acaoSubstituida && item.acaoEstado === 'cancelada') {
    const mudou = t(fraseDeQueMudou(item));
    contar(t('GUIA_VOZ.PARA_A_VOZ.MUDOU', { mudou }), mudou);
    if (!painelAberto.value && !lugarDaLigacao.value) abrirPainel();
    return;
  }
  if (!resultado) {
    // Os botões do cartão trocaram, e a pergunta agora é outra.
    if (esperaOToque.value && conserto.value?.agora) {
      guardarAPergunta(item);
      contarOndeToca();
    }
    return;
  }
  // Com outra ação já esperando resposta, a voz só conta: duas perguntas juntas confundem.
  const segue = segueOutra(item);
  const faltou = faltouNaFila(item);
  // Pode já ter sido feito: oferecer de novo mandaria a mesma mensagem duas vezes.
  if (item.acaoEstado === 'sem_certeza') {
    contar(
      t(`GUIA_VOZ.PARA_A_VOZ.SEM_CERTEZA${segue ? '_E_SEGUE' : ''}`),
      t(`GUIA_VOZ.SEM_CERTEZA${segue ? '_E_SEGUE' : ''}`)
    );
    return;
  }
  // Conferido: não foi feito, e os botões voltaram. O texto do painel cita o botão dele, que tem outro nome.
  if (item.acaoEstado === 'aguardando') {
    const noCartao = textoParaCliente(item.acao)
      ? 'GUIA_VOZ.CARTAO.MANDAR'
      : 'GUIA_VOZ.CARTAO.PODE_FAZER';
    const noCartaoDoPainel =
      item.acao.descricao.conserto?.mesmo_assim ||
      t(
        confirmaNoPainel(item.acao)
          ? 'AUTONOMIA_GUIDE.ACTION.CONFIRM'
          : noCartao
      );
    const botao = faltaVer.value ? t('GUIA_VOZ.VER') : noCartaoDoPainel;
    contar(
      t('GUIA_VOZ.PARA_A_VOZ.NAO_FOI', { botao }),
      t('GUIA_VOZ.NAO_FOI', { botao })
    );
    return;
  }
  if (item.acaoEstado === 'falhou') {
    const escrito = naoFoiFeito(item);
    const recado = t(`GUIA_VOZ.PARA_A_VOZ.NAO_DEU${segue ? '_E_SEGUE' : ''}`, {
      resultado: motivoDe(item),
    });
    if (faltou.length)
      contarComOQueFaltou(recado, escrito, faltou, 'FALTOU_TAMBEM');
    else contar(recado, segue ? escrito : `${escrito} ${oferta([item])}`);
  } else
    contarComOQueFaltou(
      t('GUIA_VOZ.PARA_A_VOZ.DEPOIS_DO_TOQUE', { resultado }),
      resultado,
      faltou,
      'FALTOU'
    );
};
// #4085 — depois do "não", o servidor pode responder que ela já tinha dito "sim" em outra aba. A próxima da fila já pode
// estar na tela, e mesmo assim a voz conta.
watch(
  () => recusada.value?.acaoEstado,
  (agora, antes) => {
    if (antes === 'cancelada' && ['feita', 'sem_certeza'].includes(agora))
      contarDesfecho(recusada.value);
  }
);
const contarRecusa = item => {
  recusada.value = item;
  // Ela não disse "não": a mesma ação voltou corrigida, e a voz já fala do cartão novo.
  if (item.acaoSubstituida) return;
  const faltou = faltouNaFila(item);
  let recado = 'RECUSOU';
  if (segueOutra(item)) recado = 'RECUSOU_E_SEGUE';
  else if (faltou.length) recado = 'RECUSOU_E_FALTOU';
  contarComOQueFaltou(
    t(`GUIA_VOZ.PARA_A_VOZ.${recado}`),
    t('GUIA_VOZ.DEIXEI_COMO_ESTA'),
    faltou,
    'FALTOU'
  );
};
// O toque pode ser no cartão daqui ou no do painel: nos dois a barra acompanha, e a voz conta no que deu.
watch(
  () => ultima.value?.acaoEstado,
  (agora, antes) => {
    contando.value = Boolean(agora) && !AINDA_ABERTA.includes(agora);
    if (agora === 'executando') fraseNoToque.value = estado.frase;
    else if (agora && antes === 'executando') contarDesfecho(ultima.value);
    else if (agora === 'cancelada') contarRecusa(ultima.value);
  }
);

const rosto = computed(() => rostoDaBarra(estado));
// Ela já tocou no botão: não dá mais para mudar, e a barra diz o que está acontecendo.
const emAndamento = computed(() => {
  if (proposta.value?.acaoEstado !== 'executando') return '';
  if (rosto.value.volta || rosto.value.soEncerrar) return '';
  // Sem internet, ninguém sabe se já foi: nem "não consegui", nem "vou mandar".
  if (estado.semRede)
    return t(
      estado.guardou
        ? 'GUIA_VOZ.GUARDEI'
        : 'GUIA_VOZ.CARTAO.CONFIRO_QUANDO_VOLTAR'
    );
  // Conferir pode passar de um minuto: o que se falou depois do toque continua aparecendo.
  if (proposta.value.acaoConferindo)
    return estado.frase && estado.frase !== fraseNoToque.value
      ? ''
      : t('GUIA_VOZ.CARTAO.CONFERINDO');
  return t(
    textoParaCliente(proposta.value.acao)
      ? 'GUIA_VOZ.CARTAO.MANDANDO'
      : 'GUIA_VOZ.CARTAO.FAZENDO'
  );
});
const saudacao = computed(() => {
  if (estado.fala === 'voltei') return t('GUIA_VOZ.VOLTEI');
  return nome.value
    ? t('GUIA_VOZ.OI', { nome: nome.value })
    : t('GUIA_VOZ.OI_SEM_NOME');
});
// O segundo cartão entra no lugar do primeiro: a barra diz no que deu o anterior, para quem não ouviu. Enquanto ela fala,
// a fala curta aparece inteira; depois, fica o recado.
const FALA_CURTA = 90;
// No fim da fila e na ação que não deu, o que houve vem antes da pergunta: só a última frase não diria o motivo.
const contaNoQueDeu = computed(() => {
  if (proposta.value || !ultima.value || !contando.value) return false;
  const { acao, acaoEstado, acaoSubstituida } = ultima.value;
  return (
    acaoSubstituida ||
    ['falhou', 'sem_certeza'].includes(acaoEstado) ||
    (acao.fila?.posicao > 1 && acaoEstado !== 'aguardando')
  );
});
const desfechoDoAnterior = computed(() => {
  if (!proposta.value) return '';
  const [anterior] = anterioresDaFila(store.messages, proposta.value);
  const recado = {
    feita: 'FEITA',
    falhou: 'FALHOU',
    sem_certeza: 'SEM_CERTEZA',
  }[anterior?.acaoEstado];
  return recado ? t(`GUIA_VOZ.CARTAO.ANTERIOR.${recado}`) : '';
});
const falaInteira = computed(
  () =>
    estado.quem !== 'pessoa' &&
    (contaNoQueDeu.value ||
      (Boolean(desfechoDoAnterior.value) && estado.frase.length <= FALA_CURTA))
);
const longa = computed(
  () =>
    rosto.value.longa ||
    (contaNoQueDeu.value &&
      falaInteira.value &&
      estado.frase.length > FALA_CURTA) ||
    (rosto.value.campo && estado.fala === 'voltei' && !estado.frase)
);
const linhaDeEstado = computed(() => {
  // Com o teclado aberto só há esta linha; sem ele, a frase de baixo basta.
  if (emAndamento.value && estado.semRede) return t('GUIA_VOZ.SEM_INTERNET');
  if (emAndamento.value)
    return comTeclado.value && !longa.value ? emAndamento.value : '';
  return rosto.value.estado
    ? t(`GUIA_VOZ.${rosto.value.estado}`)
    : estado.passo;
});
const temBotoes = computed(() =>
  ligacaoNaTela.value
    ? microfoneAberto.value
    : !(comTeclado.value && longa.value)
);
const linhaDaFrase = computed(() => {
  if (emAndamento.value) return emAndamento.value;
  // O cartão deu lugar à ligação: a última fala podia mandar tocar num botão que não está mais na tela.
  if (pedidoGuardado.value)
    return t(
      ligacaoNaTela.value
        ? 'GUIA_VOZ.DEPOIS_DA_LIGACAO'
        : 'GUIA_VOZ.FECHE_O_AVISO'
    );
  const falada = falaInteira.value ? estado.frase : fraseDeAgora(estado.frase);
  const esperaEla =
    !rosto.value.longa &&
    !rosto.value.volta &&
    !rosto.value.soEncerrar &&
    estado.fase === FASES.OUVINDO &&
    estado.quem !== 'pessoa';
  if (esperaEla && faltaVer.value) {
    // A pergunta inteira não cabe aqui em celular estreito: ela está no cartão, a um toque.
    if (conserto.value?.agora) return t('GUIA_VOZ.HORA_PASSOU');
    return conserto.value?.falta || t('GUIA_VOZ.FALTA_VER');
  }
  if (
    noPainel.value &&
    esperaOToque.value &&
    esperaEla &&
    desfechoDoAnterior.value
  )
    return desfechoDoAnterior.value;
  if (cartao.value?.acaoEstado === 'aguardando' && esperaEla)
    return (
      desfechoDoAnterior.value ||
      t(
        textoParaCliente(cartao.value.acao)
          ? 'GUIA_VOZ.CARTAO.CONFIRA_MENSAGEM'
          : 'GUIA_VOZ.CARTAO.CONFIRA'
      )
    );
  // A resposta que chegou com a voz em pausa.
  if (rosto.value.volta && rosto.value.longa) return estado.frase;
  if (ligacaoNaTela.value && estado.situacao === SITUACOES.PAUSA)
    return t('GUIA_VOZ.PAREI_DE_OUVIR');
  if (rosto.value.volta || rosto.value.soEncerrar)
    return t(`GUIA_VOZ.${rosto.value.frase}`);
  if (falada && estado.quem === 'pessoa')
    return t('GUIA_VOZ.ENTRE_ASPAS', { fala: falada });
  // Na resposta escrita ela lê tudo; na falada, a frase de agora.
  if (falada) return rosto.value.longa ? estado.frase : falada;
  if (rosto.value.frase === 'PODE_FALAR') return saudacao.value;
  return estado.fala === 'voltei' && !rosto.value.longa
    ? saudacao.value
    : t(`GUIA_VOZ.${rosto.value.frase}`);
});

const texto = ref('');
const campo = ref(null);
// O que ela deixou pela metade é desta conversa.
watch(
  () => visivel.value && !acabou.value,
  () => {
    texto.value = '';
  }
);
const mostrarCampo = async () => {
  abrirCampo();
  await nextTick();
  campo.value?.focus();
};
const enviar = () => {
  const pedido = texto.value.trim();
  if (!pedido) return;
  escrever(pedido);
  texto.value = '';
  // No celular, o teclado sai da frente do que mudou.
  if (comTeclado.value) campo.value?.blur();
};

const raiz = ref(null);
const { height: altura } = useElementSize(raiz, undefined, {
  box: 'border-box',
});
useReservarEspaco(
  'embaixo',
  computed(() =>
    visivel.value ? Math.ceil(altura.value) + alturaDoTeclado.value : 0
  )
);

const ver = () => {
  desligar();
  abrirPainel();
};

// Senha e chave nunca são ouvidas: o microfone se cala antes da primeira tecla.
useEventListener(document, 'focusin', ({ target }) => {
  if (target.matches?.('input[type="password"]'))
    entrouNoSegredo(target.closest('[data-chave-da-ia]') ? 'chave' : 'senha');
});
const noSegredo = () => estado.situacao === SITUACOES.SEGREDO;
const segredoConferido = ({ certo }) => {
  if (!noSegredo()) return;
  if (certo) saiuDoSegredo();
  else segredoErrado();
  contar(t(`GUIA_VOZ.PARA_A_VOZ.${certo ? 'CHAVE_CERTA' : 'CHAVE_ERRADA'}`));
};
emitter.on(BUS_EVENTS.GUIDE_SEGREDO_CONFERIDO, segredoConferido);
// Ela vai falar com o cliente no aparelho ao lado: o Guia não ouve.
emitter.on(BUS_EVENTS.VAI_ATENDER_NO_CELULAR, pararDeOuvir);
onBeforeUnmount(() => {
  emitter.off(BUS_EVENTS.GUIDE_SEGREDO_CONFERIDO, segredoConferido);
  emitter.off(BUS_EVENTS.VAI_ATENDER_NO_CELULAR, pararDeOuvir);
});
// Saiu da tela da senha: ele volta a ouvir.
watch(() => route.path, saiuDoSegredo);
watch(accountId, desligar);
// Sem a barra não há conversa por voz: o recurso saiu da conta, ou o painel deu lugar a outra tela.
onBeforeUnmount(desligar);
</script>

<template>
  <section
    v-if="visivel"
    ref="raiz"
    data-barra-da-voz
    :data-situacao="estado.situacao"
    :aria-label="$t('GUIA_VOZ.BARRA')"
    class="w-full border-t shrink-0 border-n-weak bg-n-solid-1 text-n-slate-12"
    :class="[
      comTeclado
        ? 'px-4 py-2'
        : 'px-4 pt-4 pb-[max(1rem,env(safe-area-inset-bottom))] md:px-8',
      daLugar,
    ]"
  >
    <div
      v-if="acabou"
      class="flex items-center gap-2 w-full max-w-[55rem] mx-auto text-[0.9375rem] font-medium"
      role="status"
    >
      <span
        class="i-lucide-check size-5 shrink-0 text-n-teal-11"
        aria-hidden="true"
      />
      <p class="flex-1 mb-0 text-[0.9375rem]">
        {{ $t('GUIA_VOZ.TUDO_ESCRITO') }}
      </p>
      <button
        type="button"
        data-ver-conversa
        class="px-4 font-medium ring-1 ring-inset h-11 rounded-xl ring-n-strong bg-n-solid-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-9"
        @click="ver"
      >
        {{ $t('GUIA_VOZ.VER') }}
      </button>
    </div>
    <template v-else>
      <CartaoDaVoz
        v-if="cartao"
        :key="cartao.id"
        :item="cartao"
        :chamar="chamar"
        :compacto="comTeclado"
        :baixo="vistaBaixa"
        @confirmar="decidir(confirmarAcao)"
        @cancelar="decidir(recusarAcao)"
      />
      <!-- Escura nos dois temas, para nunca se confundir com a página. -->
      <div
        class="flex flex-wrap items-center w-full max-w-[55rem] mx-auto text-white bg-[#30333e] shadow-lg"
        :class="
          comTeclado
            ? 'gap-3 rounded-xl py-2 ps-3 pe-2'
            : 'gap-4 rounded-2xl p-4'
        "
      >
        <BolinhaDaVoz
          :ar="emAndamento && !estado.semRede ? 'faz' : rosto.ar"
          :icone="emAndamento && !estado.semRede ? 'sparkles' : rosto.icone"
          :pequena="comTeclado"
        />
        <div
          class="flex flex-col justify-center flex-1 min-w-0"
          :class="
            comTeclado
              ? 'min-h-11'
              : 'max-md:basis-[calc(100%-5rem)] max-md:min-h-[4.25rem]'
          "
        >
          <p
            role="status"
            class="mb-0 text-sm leading-5"
            :class="
              comTeclado && !longa
                ? 'font-medium whitespace-nowrap'
                : 'text-white/75'
            "
          >
            {{ linhaDeEstado }}
          </p>
          <!-- Com o telefone tocando ela não cresce, e o "Atender" não sai de baixo do dedo. -->
          <p
            v-if="!comTeclado || longa"
            data-frase
            :aria-live="rosto.longa || emAndamento ? 'polite' : 'off'"
            :tabindex="longa ? 0 : undefined"
            class="mb-0 font-medium"
            :class="
              comTeclado
                ? 'text-[0.9375rem] leading-5 max-h-[4.375rem] overflow-y-auto'
                : [
                    'text-base leading-6',
                    longa
                      ? [
                          'overflow-y-auto',
                          rosto.longa ? 'max-h-[6.75rem]' : 'max-h-[8.25rem]',
                        ]
                      : [
                          'line-clamp-2',
                          !ligacaoNaTela &&
                            (falaInteira
                              ? 'max-md:line-clamp-4'
                              : 'max-md:line-clamp-3'),
                        ],
                  ]
            "
          >
            {{ linhaDaFrase }}
          </p>
        </div>
        <div
          v-if="temBotoes"
          class="flex gap-3"
          :class="comTeclado ? '' : 'max-md:order-3 max-md:basis-full'"
        >
          <button
            v-if="ligacaoNaTela"
            type="button"
            data-parar-de-ouvir
            class="inline-flex items-center justify-center px-4 max-md:px-3 font-medium h-11 rounded-xl bg-white/15 max-md:flex-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
            @click="pararDeOuvir"
          >
            {{ $t('GUIA_VOZ.PARAR_DE_OUVIR') }}
          </button>
          <button
            v-else-if="rosto.volta"
            type="button"
            data-voltar-a-falar
            class="inline-flex items-center justify-center gap-2 px-4 max-md:px-3 font-medium whitespace-nowrap h-11 rounded-xl max-md:flex-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
            :class="
              rosto.destacaVolta && !esperaOToque
                ? 'bg-[#086de0]'
                : 'bg-white/15'
            "
            @click="voltarAFalar"
          >
            <span
              v-if="!comTeclado"
              class="i-lucide-mic size-5"
              aria-hidden="true"
            />
            {{ $t('GUIA_VOZ.VOLTAR_A_FALAR') }}
          </button>
          <button
            v-else-if="faltaVer && !comTeclado"
            type="button"
            data-ver-confirmacao
            class="inline-flex items-center justify-center px-4 max-md:px-3 font-medium h-11 rounded-xl bg-[#086de0] max-md:flex-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
            @click="abrirPainel()"
          >
            {{ $t('GUIA_VOZ.VER') }}
          </button>
          <button
            v-else-if="!rosto.campo && !rosto.soEncerrar && !comTeclado"
            type="button"
            data-escrever
            class="inline-flex items-center justify-center gap-2 px-4 max-md:px-3 font-medium h-11 rounded-xl bg-white/15 max-md:flex-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
            @click="mostrarCampo"
          >
            <span class="i-lucide-keyboard size-5" aria-hidden="true" />
            {{ $t('GUIA_VOZ.ESCREVER') }}
          </button>
          <!-- Vermelho só quando é a saída principal: com um cartão ou um campo aberto, o olho vai para eles. -->
          <button
            v-if="!ligacaoNaTela && !(comTeclado && rosto.volta)"
            type="button"
            data-encerrar
            class="inline-flex items-center justify-center px-4 max-md:px-3 font-medium h-11 rounded-xl max-md:flex-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
            :class="
              proposta || rosto.campo || rosto.volta || rosto.soEncerrar
                ? 'bg-white/15'
                : 'bg-[#ca244d]'
            "
            @click="encerrar"
          >
            {{ $t('GUIA_VOZ.ENCERRAR') }}
          </button>
        </div>
        <form
          v-if="rosto.campo && !(ligacaoNaTela && microfoneAberto)"
          class="flex w-full gap-3 basis-full max-md:order-2"
          @submit.prevent="enviar"
        >
          <input
            ref="campo"
            v-model="texto"
            type="text"
            :placeholder="$t('GUIA_VOZ.CAMPO')"
            :aria-label="$t('GUIA_VOZ.CAMPO')"
            class="flex-1 min-w-0 px-4 mb-0 text-base bg-white border-0 reset-base h-11 rounded-xl text-[#1c2024] placeholder:text-[#60646c] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
          />
          <button
            type="submit"
            class="px-4 font-medium h-11 rounded-xl bg-[#086de0] focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-8"
          >
            {{ $t('GUIA_VOZ.ENVIAR') }}
          </button>
        </form>
      </div>
    </template>
  </section>
  <template v-else />
</template>
