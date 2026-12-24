<script setup>
// Cartão flutuante da ligação de voz da caixa WAHA (#3502). Um estado por vez, sempre com o
// próximo passo: botões com nome (nada de só ícone), e todo erro leva a uma ação.
// O cartão é escuro nos dois temas (como o CallCard), então liga a paleta escura por dentro
// (`dark`): os tons de aviso e os botões ficam com contraste no fundo escuro.
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { estaEscrevendo } from '../estaEscrevendo';
import EscolherColega from './EscolherColega.vue';
import {
  ESTADOS,
  AINDA_TOCANDO,
  PROBLEMA_NO_MICROFONE,
  ACABOU_SEM_CONVERSA,
  CELULAR_PRIMEIRO,
  CLIENTE_NA_MUSICA,
  CHAMANDO_O_CLIENTE,
} from './estados';
import {
  ACOES_DE_SAIDA,
  avisoDaSaida,
  seloDaSaida,
  textoDeChamando,
} from './saidaDaLigacao';
import AcoesDaSaida from './AcoesDaSaida.vue';
import { listaDeNomes } from 'dashboard/components-next/Calls/escuta/escuta';

const props = defineProps({
  estado: { type: String, required: true },
  contato: { type: Object, required: true },
  caixa: { type: String, default: '' },
  duracao: { type: String, default: '' },
  silenciado: { type: Boolean, default: false },
  colega: { type: String, default: '' },
  conversaId: { type: [Number, String], default: null },
  // 0 a 1: quanto do tempo de voltar para a ligação já passou.
  progressoReconexao: { type: Number, default: 0 },
  // Em ligação, o cartão pode virar uma barra fina para liberar a tela.
  pequeno: { type: Boolean, default: false },
  // Nome de quem está na outra ligação deste atendente (atender esta encerra aquela).
  emOutraLigacaoCom: { type: String, default: '' },
  // O fone saiu no meio da ligação e o áudio passou para o microfone do computador.
  foneTrocado: { type: Boolean, default: false },
  // A pessoa já está na conversa desta ligação: o atalho "Ir para a conversa" some (Recusar
  // e Diminuir ficam).
  naConversa: { type: Boolean, default: false },
  // Há uma gaveta ou janela aberta (#4168): sair da tela apagaria o que a pessoa escreve nela, então os botões que
  // levam a outro lugar voltam quando ela fechar.
  algoAberto: { type: Boolean, default: false },
  // #3530: a agente de IA que atende se ninguém atender ('' = nenhuma) e em quantos toques (0 = já vai atender).
  agente: { type: String, default: '' },
  toquesDaAgente: { type: Number, default: null },
  // E1 (#3606): "Vou atender no celular" segurou a agente; quantos segundos faltam para ela atender (null = não segurou).
  segundosDaAgente: { type: Number, default: null },
  // C6 (#3606): o cliente já está com uma pessoa (a dona da conversa): o cartão diz de quem é o cliente.
  dona: { type: String, default: '' },
  // Quem vê o cartão é a própria dona.
  souDona: { type: Boolean, default: false },
  // Quem atendeu foi a agente de IA: a equipe só acompanha, pela conversa.
  agenteIa: { type: Boolean, default: false },
  // A agente ia atender e não conseguiu: a ligação volta para a pessoa.
  agenteFalhou: { type: String, default: '' },
  // Espera e passar para colega (#3512).
  // O motor da caixa sabe pôr em espera (anuncia "hold"): sem isso, os botões Espera e Passar não aparecem.
  espera: { type: Boolean, default: false },
  // Quanto tempo o cliente já está na música (mm:ss).
  tempoDeEspera: { type: String, default: '' },
  // Quem pode receber a ligação: [{ id, nome, avatar, situacao, sugerido }].
  colegas: { type: Array, default: () => [] },
  // 'direto' (um toque no nome) ou 'falar_antes'.
  modoPassagem: { type: String, default: 'direto' },
  // 0 a 1: quanto do tempo de o colega atender já passou.
  progressoPassagem: { type: Number, default: 0 },
  // A passagem não deu certo e a ligação voltou: 'nao_atendeu' | 'agora_nao' | 'saiu'.
  avisoDeVolta: { type: String, default: '' },
  // No cartão do colega: quem passou a ligação, e a última mensagem do cliente na conversa.
  passadaPor: { type: String, default: '' },
  ultimaMensagem: { type: String, default: '' },
  // Por que a passagem não chegou ao colega: 'cliente_desligou' | 'voltou' | 'tempo'.
  motivoDesfeita: { type: String, default: '' },
  // A ligação foi passada por esta pessoa e o colega já atendeu (POR_COLEGA com o texto da passagem).
  passada: { type: Boolean, default: false },
  // Há outro colega livre na caixa; sem ninguém além de quem atende, "Passar para colega" some.
  podePassar: { type: Boolean, default: true },
  // Espera ou retomada pedida ao servidor e ainda sem resposta: 'espera' | 'retomar' | ''.
  aguardando: { type: String, default: '' },
  // A espera não entrou (o cliente ainda ouve quem atende).
  esperaFalhou: { type: Boolean, default: false },
  // O cliente está na música há mais de 2 min.
  esperaLonga: { type: Boolean, default: false },
  // O colega escolhido ficou ocupado antes de a passagem sair: a lista abre de novo com o nome dele.
  ficouOcupado: { type: String, default: '' },
  // Ligação feita pelo atendente (#3509, saidaDaLigacao.js): { podeReconectar, quemReconecta, outra }.
  saida: { type: Object, default: null },
  // #3890: quem está ouvindo esta ligação, sem falar (nomes). Quem atende sempre sabe.
  ouvintes: { type: Array, default: () => [] },
  // #3890: quem recebe este toque está ouvindo outra ligação; ao atender, a escuta para sozinha.
  escutando: { type: Boolean, default: false },
});

const emit = defineEmits([
  'atender',
  'recusar',
  'atenderNoCelular',
  // E1 (#3606): tocou "Vou atender no celular" enquanto toca; a agente espera a pessoa pegar o celular.
  'vouAtenderNoCelular',
  'encerrar',
  'alternarMicrofone',
  'tentarDeNovo',
  'fechar',
  'escrever',
  'irParaConversa',
  'deixarComAgente',
  'diminuir',
  'aumentar',
  'espera',
  'retomar',
  'passar',
  'cancelarPassagem',
  'concluirPassagem',
  'agoraNao',
  // A lista de colegas abriu (true) ou fechou (false): quem usa o cartão carrega e atualiza a lista.
  'lista',
  // Ligação feita: o nome da ação escolhida em AcoesDaSaida.
  'saida',
]);

const { t, locale } = useI18n();
const tx = (chave, valores) => t(`LIGACAO_NO_PAINEL.CARTAO.${chave}`, valores);

const e = computed(() => props.estado);
const tocando = computed(() => e.value === ESTADOS.TOCANDO);
// #3890: "Marina está ouvindo, sem falar." / "Marina e Pedro estão ouvindo, sem falar."
const quemOuve = computed(() =>
  props.ouvintes.length
    ? t(
        'LIGACAO_NO_PAINEL.ESCUTA.NO_CARTAO',
        { nomes: listaDeNomes(props.ouvintes, locale.value) },
        props.ouvintes.length
      )
    : ''
);
// O que o leitor de tela anuncia: quem começou a ouvir, ou que o último saiu (o texto vazio não seria lido).
const anuncioDeOuvintes = ref(quemOuve.value);
watch(quemOuve, (novo, antigo) => {
  anuncioDeOuvintes.value =
    novo || (antigo ? t('LIGACAO_NO_PAINEL.ESCUTA.NINGUEM_MAIS_OUVINDO') : '');
});
const abrindo = computed(() => e.value === ESTADOS.ABRINDO_MICROFONE);
const emLigacao = computed(() => e.value === ESTADOS.EM_LIGACAO);
const reconectando = computed(() => e.value === ESTADOS.RECONECTANDO);
const emEspera = computed(() => e.value === ESTADOS.EM_ESPERA);
const passando = computed(() => e.value === ESTADOS.PASSANDO);
const comColega = computed(() => e.value === ESTADOS.FALANDO_COM_COLEGA);
// O cartão é do colega que recebe a ligação (não de quem passou).
const souQuemRecebe = computed(() => Boolean(props.passadaPor));
const falarAntes = computed(() => props.modoPassagem === 'falar_antes');
// Lista de colegas aberta (em ligação ou em espera). Abrir não põe o cliente em espera.
const escolhendo = ref(false);
const podeEscolher = computed(() => emLigacao.value || emEspera.value);
const botaoPassar = ref(null);
watch(
  () => props.ficouOcupado,
  nome => {
    if (nome && podeEscolher.value) escolhendo.value = true;
  },
  { immediate: true }
);
watch(escolhendo, aberta => emit('lista', aberta));
const mudoComLista = computed(
  () => emLigacao.value && props.silenciado && escolhendo.value
);
// A lista fecha quando o cartão não está mais em ligação nem em espera, ou some: a atualização dos colegas para.
watch(podeEscolher, pode => {
  if (!pode) escolhendo.value = false;
});
onBeforeUnmount(() => {
  if (escolhendo.value) emit('lista', false);
});
// Fechar a lista devolve o foco ao botão que a abriu.
const fecharLista = () => {
  escolhendo.value = false;
  nextTick(() => botaoPassar.value?.$el?.focus?.());
};
const problemaNoMicrofone = computed(() =>
  PROBLEMA_NO_MICROFONE.includes(e.value)
);
const celularPrimeiro = computed(() => CELULAR_PRIMEIRO.includes(e.value));
const acabouSemConversa = computed(() => ACABOU_SEM_CONVERSA.includes(e.value));
const fechaSo = computed(() =>
  [
    ESTADOS.NO_CELULAR,
    ESTADOS.POR_COLEGA,
    ESTADOS.ENCERRADA,
    ESTADOS.PASSAGEM_DESFEITA,
  ].includes(e.value)
);
const comAgenteIa = computed(
  () => e.value === ESTADOS.POR_COLEGA && props.agenteIa
);
const mostraIrParaConversa = computed(
  () =>
    props.conversaId &&
    !props.naConversa &&
    !props.algoAberto &&
    (tocando.value ||
      emLigacao.value ||
      reconectando.value ||
      CLIENTE_NA_MUSICA.includes(e.value) ||
      (props.saida && CHAMANDO_O_CLIENTE.includes(e.value)))
);
const acoesDeSaida = computed(
  () => props.saida && ACOES_DE_SAIDA.includes(e.value)
);
const chamando = computed(() =>
  props.saida ? textoDeChamando(e.value, props.contato.nome, tx) : ''
);
// Quem atendeu foi a agente de IA: acompanhar na conversa é o passo principal, e Fechar fica ao lado.
const acompanharNaConversa = computed(
  () =>
    comAgenteIa.value &&
    Boolean(props.conversaId) &&
    !props.naConversa &&
    !props.algoAberto
);
// Na própria conversa, tocando: o cartão fica deitado na largura da coluna, baixo, para não esconder as mensagens.
// Uma linha com quem liga e "Tocando", o aviso da agente (se houver) e os botões lado a lado. Depois que a agente de
// IA atende, o cartão sai da conversa (JanelaDaLigacaoWaha): o balão da ligação, com as falas ao vivo, está ali.
const deitado = computed(() => props.naConversa && tocando.value);
// Recusar derruba a ligação também no celular: fica escondido atrás de uma confirmação.
const confirmandoRecusa = ref(false);
// "Vou atender no celular" não mexe na ligação: lembra de pegar o celular e, com a agente de IA, segura a agente por
// alguns segundos (E1, #3606). "Atender aqui" volta atrás para quem não achou o celular.
const indoProCelular = ref(false);
// A pessoa foi buscar o celular enquanto toca: o cartão espera o desfecho (no celular, a agente atendeu ou perdida) e
// guarda a saída de atender por aqui. Sem agente é onde ela mais importa: ninguém atende no lugar.
// Sem a contagem em segundos (o servidor não guardou, ou ela acabou): em toques, a agente pegando, ou só o lembrete.
const textoDoCelular = () => {
  if (props.agente && props.toquesDaAgente)
    return t(
      'LIGACAO_NO_PAINEL.CARTAO.AGENTE_ATENDE_EM',
      { nome: props.agente, n: props.toquesDaAgente },
      props.toquesDaAgente
    );
  if (props.agente && props.toquesDaAgente === 0)
    return tx('AGENTE_ATENDE_AGORA', { nome: props.agente });
  return tx('TOCANDO_LA');
};
const segurando = computed(() => indoProCelular.value && tocando.value);
const irProCelular = () => {
  indoProCelular.value = true;
  if (tocando.value && props.agente) emit('vouAtenderNoCelular');
};
// C6 (#3606): com dona, o cartão diz de quem é o cliente e que o resumo fica para ela; para a própria dona, "para você".
const comDona = computed(() => Boolean(props.dona));
// A barra da contagem parte cheia do tempo que havia quando a contagem começou (o servidor pode estender).
const segundosDoInicio = ref(null);
watch(
  () => props.segundosDaAgente,
  segundos => {
    if (!segundos) segundosDoInicio.value = null;
    else if (!segundosDoInicio.value || segundos > segundosDoInicio.value)
      segundosDoInicio.value = segundos;
  },
  { immediate: true }
);
const larguraDaContagem = computed(() =>
  Math.round(
    Math.min(1, (props.segundosDaAgente || 0) / (segundosDoInicio.value || 1)) *
      100
  )
);
const txDona = chave =>
  t(
    `LIGACAO_NO_PAINEL.CARTAO.${chave}${props.souDona ? '_SOU_DONA' : '_DONA'}`,
    {
      dona: props.dona,
    }
  );
// "Passar para Bia" fica no lugar de Recusar: com a agente de IA, recusar derrubaria a ligação que ela pode atender.
// Quem recebe uma passagem de colega (#3512) já está com uma ligação atendida: a agente não entra.
const mostraDeixarComAgente = computed(
  () =>
    tocando.value &&
    Boolean(props.agente) &&
    props.toquesDaAgente !== 0 &&
    !confirmandoRecusa.value &&
    !souQuemRecebe.value
);
// A agente já está atendendo: "Atender" vira a opção de passar na frente dela, sem destaque.
const agenteAtendendo = computed(
  () => tocando.value && Boolean(props.agente) && props.toquesDaAgente === 0
);
// O rodapé: "Ir para a conversa" depende de onde a pessoa está; Recusar, Encerrar (na espera)
// e Diminuir, só do estado. Quem recebe uma passagem não recusa (tem "Agora não"), e a lista
// de colegas aberta esconde o rodapé.
const mostraRecusar = computed(
  () =>
    tocando.value &&
    !props.agente &&
    !confirmandoRecusa.value &&
    !souQuemRecebe.value
);
const mostraRodape = computed(
  () =>
    !indoProCelular.value &&
    !escolhendo.value &&
    (mostraIrParaConversa.value ||
      mostraRecusar.value ||
      mostraDeixarComAgente.value ||
      emEspera.value ||
      emLigacao.value)
);
watch(e, () => {
  confirmandoRecusa.value = false;
  indoProCelular.value = false;
  if (!podeEscolher.value) escolhendo.value = false;
});
const passar = (id, modo) => {
  escolhendo.value = false;
  emit('passar', { id, modo });
};
// O colega que recebe não tem celular tocando: o problema no microfone tem outra saída.
const problemaAoReceber = computed(
  () => souQuemRecebe.value && problemaNoMicrofone.value
);
const AINDA_PODE_IR_PRO_CELULAR = [ESTADOS.TOCANDO, ...PROBLEMA_NO_MICROFONE];

// O selo do canto: o que está acontecendo agora, em uma ou duas palavras.
const selo = computed(() => {
  const daSaida = props.saida && seloDaSaida(e.value, tx);
  if (daSaida) return daSaida;
  if (e.value === ESTADOS.PERDIDA)
    return { texto: tx('PERDIDA'), cor: 'text-n-ruby-11' };
  if (AINDA_TOCANDO.includes(e.value))
    return { texto: tx('TOCANDO'), cor: 'text-n-teal-11', pulsa: true };
  if (abrindo.value) return { texto: tx('ATENDENDO'), cor: 'text-n-teal-11' };
  if (emLigacao.value)
    return { texto: props.duracao, cor: 'text-n-teal-11', numeros: true };
  if (emEspera.value)
    return {
      texto: tx('SELO_EM_ESPERA', { tempo: props.tempoDeEspera }),
      cor: 'text-n-amber-11',
      pulsa: true,
      numeros: true,
    };
  if (passando.value)
    return { texto: tx('SELO_CHAMANDO'), cor: 'text-n-amber-11', pulsa: true };
  // Sem selo: o aviso já diz tudo (e o nome não se repete três vezes).
  if (
    e.value === ESTADOS.PASSAGEM_DESFEITA ||
    (e.value === ESTADOS.POR_COLEGA && props.passada)
  )
    return { texto: '' };
  // Conversa entre os dois: o que importa é quanto tempo o cliente já espera.
  if (comColega.value)
    return {
      texto: tx('SELO_CLIENTE_ESPERANDO', { tempo: props.tempoDeEspera }),
      cor: 'text-n-amber-11',
      pulsa: true,
      numeros: true,
    };
  if (reconectando.value)
    return { texto: tx('RECONECTANDO'), cor: 'text-n-amber-11', pulsa: true };
  if (e.value === ESTADOS.NO_CELULAR)
    return { texto: tx('SELO_NO_CELULAR'), cor: 'text-n-teal-11' };
  if (e.value === ESTADOS.POR_COLEGA)
    return {
      texto: tx('SELO_COM', { nome: props.colega }),
      cor: 'text-n-teal-11',
    };
  return { texto: tx('ENCERRADA'), cor: 'text-n-slate-11' };
});

// A caixa de aviso: título, texto ou passos, e o tom.
const aviso = computed(() => {
  if (props.saida) {
    const daSaida = avisoDaSaida(e.value, props.saida, props.contato.nome, tx);
    if (daSaida !== undefined) return daSaida;
  }
  // E1: a agente está segurada; a contagem é em segundos, de quem tocou.
  if (
    indoProCelular.value &&
    tocando.value &&
    props.agente &&
    props.segundosDaAgente
  ) {
    const valores = { nome: props.agente, s: props.segundosDaAgente };
    return {
      tom: 'verde',
      icone: 'i-ph-device-mobile-bold',
      titulo: tx('CELULAR_SEGURA_TITULO'),
      texto: t(
        'LIGACAO_NO_PAINEL.CARTAO.CELULAR_SEGURA_TEXTO',
        valores,
        props.segundosDaAgente
      ),
      // O leitor de tela ouve uma vez, com o tempo do começo; a frase que muda a cada segundo fica só na tela.
      textoLeitor: t(
        'LIGACAO_NO_PAINEL.CARTAO.CELULAR_SEGURA_TEXTO',
        { ...valores, s: segundosDoInicio.value },
        segundosDoInicio.value
      ),
      contagem: true,
    };
  }
  // A agente não conseguiu: o aviso âmbar de sempre, para a pessoa saber que agora é com ela.
  if (indoProCelular.value && tocando.value && props.agenteFalhou)
    return {
      tom: 'ambar',
      icone: 'i-ph-warning-bold',
      titulo: tx('CELULAR_SEGURA_TITULO'),
      texto: tx('AGENTE_NAO_CONSEGUIU', { nome: props.agenteFalhou }),
    };
  if (indoProCelular.value && AINDA_PODE_IR_PRO_CELULAR.includes(e.value))
    return {
      tom: 'verde',
      icone: 'i-ph-device-mobile-bold',
      // Com a agente marcada, a pessoa sabe quanto tempo tem antes de ela atender.
      titulo: tx('CELULAR_SEGURA_TITULO'),
      texto: textoDoCelular(),
    };
  if (
    tocando.value &&
    props.agente &&
    props.toquesDaAgente !== null &&
    comDona.value
  )
    return {
      tom: 'verde',
      icone: 'i-ph-user-circle-bold',
      titulo: props.souDona
        ? tx('CLIENTE_SEU')
        : tx('CLIENTE_DE', { dona: props.dona }),
      // A colega só recebe quando a dona está fora do painel: é a ela que cabe atender.
      texto: props.toquesDaAgente
        ? t(
            `LIGACAO_NO_PAINEL.CARTAO.${props.souDona ? 'AGENTE_ATENDE_EM' : 'AGENTE_ATENDE_EM_COLEGA'}`,
            { nome: props.agente, n: props.toquesDaAgente },
            props.toquesDaAgente
          )
        : tx('AGENTE_ATENDE_AGORA', { nome: props.agente }),
    };
  if (tocando.value && props.agente && props.toquesDaAgente !== null)
    return {
      tom: 'verde',
      icone: 'i-ph-sparkle-bold',
      titulo: props.toquesDaAgente
        ? t(
            'LIGACAO_NO_PAINEL.CARTAO.AGENTE_ATENDE_EM',
            { nome: props.agente, n: props.toquesDaAgente },
            props.toquesDaAgente
          )
        : tx('AGENTE_ATENDE_AGORA', { nome: props.agente }),
    };
  if (tocando.value && props.agenteFalhou)
    return {
      tom: 'ambar',
      icone: 'i-ph-warning-bold',
      titulo: tx('AGENTE_NAO_CONSEGUIU', { nome: props.agenteFalhou }),
    };
  if (comAgenteIa.value)
    return {
      tom: 'verde',
      icone: 'i-ph-sparkle-bold',
      titulo: tx('AGENTE_ATENDEU_TITULO', { nome: props.colega }),
      texto: comDona.value
        ? txDona('AGENTE_ATENDEU_RESUMO')
        : tx('AGENTE_ATENDEU_TEXTO'),
    };
  if (problemaAoReceber.value)
    return {
      tom: 'ambar',
      icone: 'i-ph-microphone-slash-bold',
      titulo: tx('RECEBE_PROBLEMA_TITULO'),
      texto: tx('RECEBE_PROBLEMA_TEXTO', { nome: props.passadaPor }),
    };
  switch (e.value) {
    case ESTADOS.ABRINDO_MICROFONE:
      return {
        tom: 'azul',
        icone: 'i-ph-microphone-bold',
        titulo: tx('PERMITIR_TITULO'),
        texto: tx('PERMITIR_TEXTO'),
      };
    case ESTADOS.MICROFONE_BLOQUEADO:
      return {
        tom: 'ambar',
        icone: 'i-ph-microphone-slash-bold',
        titulo: tx('BLOQUEADO_TITULO'),
        texto: tx('BLOQUEADO_TEXTO'),
        passos: [
          tx('BLOQUEADO_PASSO_1'),
          tx('BLOQUEADO_PASSO_2'),
          tx('BLOQUEADO_PASSO_3'),
        ],
      };
    case ESTADOS.SEM_MICROFONE:
      return {
        tom: 'ambar',
        icone: 'i-ph-headset-bold',
        titulo: tx('SEM_MICROFONE_TITULO'),
        texto: tx('SEM_MICROFONE_TEXTO'),
        rodape: tx('CELULAR_CONTINUA'),
      };
    case ESTADOS.MICROFONE_OCUPADO:
      return {
        tom: 'ambar',
        icone: 'i-ph-microphone-slash-bold',
        titulo: tx('OCUPADO_TITULO'),
        texto: tx('OCUPADO_TEXTO'),
        rodape: tx('CELULAR_CONTINUA'),
      };
    case ESTADOS.NAO_DEU:
      return {
        tom: 'ambar',
        icone: 'i-ph-device-mobile-bold',
        titulo: tx('NAO_DEU_TITULO'),
        texto: tx('NAO_DEU_TEXTO'),
      };
    case ESTADOS.INCERTO:
      return {
        tom: 'ambar',
        icone: 'i-ph-question-bold',
        titulo: tx('INCERTO_TITULO'),
        texto: tx('INCERTO_TEXTO'),
      };
    case ESTADOS.RECONECTANDO:
      return {
        tom: 'ambar',
        icone: 'i-ph-wifi-medium-bold',
        titulo: tx('RECONECTANDO_TITULO'),
        texto: tx('RECONECTANDO_TEXTO'),
        progresso: true,
      };
    case ESTADOS.ENCERRADA:
      return {
        tom: 'neutro',
        icone: 'i-ph-check-circle-bold',
        titulo: tx('ENCERRADA_TITULO'),
        texto: tx('ENCERRADA_TEXTO', { duracao: props.duracao }),
      };
    case ESTADOS.CAIU:
      return {
        tom: 'neutro',
        icone: 'i-ph-phone-disconnect-bold',
        titulo: tx('CAIU_TITULO'),
        texto: tx('CAIU_TEXTO'),
      };
    case ESTADOS.SEM_SOM:
      return {
        tom: 'neutro',
        icone: 'i-ph-speaker-simple-slash-bold',
        titulo: tx('SEM_SOM_TITULO'),
        texto: tx('SEM_SOM_TEXTO'),
      };
    case ESTADOS.PERDIDA:
      return {
        tom: 'neutro',
        icone: 'i-ph-phone-x-bold',
        titulo: tx('PERDIDA_TITULO'),
        texto: tx('PERDIDA_TEXTO'),
      };
    case ESTADOS.JA_TERMINOU:
      return {
        tom: 'neutro',
        icone: 'i-ph-phone-x-bold',
        titulo: tx('JA_TERMINOU_TITULO'),
        texto: tx('JA_TERMINOU_TEXTO'),
      };
    case ESTADOS.EM_ESPERA:
      if (props.aguardando === 'retomar')
        return {
          tom: 'azul',
          carregando: true,
          titulo: tx('VOLTANDO_TITULO'),
          texto: tx('VOLTANDO_TEXTO'),
        };
      return props.esperaLonga
        ? {
            tom: 'ambar',
            icone: 'i-ph-clock-bold',
            titulo: tx('ESPERA_LONGA_TITULO', { tempo: props.tempoDeEspera }),
            texto: tx('ESPERA_TEXTO'),
          }
        : {
            tom: 'azul',
            icone: 'i-ph-music-notes-bold',
            titulo: tx('ESPERA_TITULO'),
            texto: tx('ESPERA_TEXTO'),
          };
    case ESTADOS.PASSANDO:
      return {
        tom: 'azul',
        icone: 'i-ph-user-switch-bold',
        titulo: tx(
          falarAntes.value ? 'CHAMANDO_PARA_FALAR' : 'CHAMANDO_COLEGA',
          {
            nome: props.colega,
          }
        ),
        texto: tx('CHAMANDO_TEXTO', { nome: props.colega }),
        progressoPassagem: true,
      };
    case ESTADOS.FALANDO_COM_COLEGA:
      return souQuemRecebe.value
        ? {
            tom: 'azul',
            icone: 'i-ph-users-bold',
            titulo: tx('COM_COLEGA_TITULO', { nome: props.passadaPor }),
            texto: tx('COM_COLEGA_TEXTO_RECEBE', {
              nome: props.passadaPor,
              cliente: props.contato.nome,
            }),
          }
        : {
            tom: 'azul',
            icone: 'i-ph-users-bold',
            titulo: tx('COM_COLEGA_TITULO', { nome: props.colega }),
            texto: tx('COM_COLEGA_TEXTO'),
          };
    case ESTADOS.DESLIGOU_EM_ESPERA:
      return {
        tom: 'neutro',
        icone: 'i-ph-phone-x-bold',
        titulo: tx('DESLIGOU_EM_ESPERA_TITULO'),
        texto: tx('DESLIGOU_EM_ESPERA_TEXTO'),
      };
    case ESTADOS.PASSAGEM_DESFEITA:
      return {
        tom: 'neutro',
        icone: 'i-ph-arrow-u-up-left-bold',
        titulo:
          props.motivoDesfeita === 'cliente_desligou'
            ? tx('DESFEITA_CLIENTE_DESLIGOU')
            : tx('DESFEITA_VOLTOU', { nome: props.passadaPor }),
      };
    case ESTADOS.NO_CELULAR:
      return {
        tom: 'verde',
        icone: 'i-ph-device-mobile-bold',
        titulo: tx('NO_CELULAR'),
      };
    case ESTADOS.POR_COLEGA:
      return {
        tom: 'verde',
        icone: 'i-ph-check-circle-bold',
        titulo: tx('POR_COLEGA', { nome: props.colega }),
        texto: props.passada
          ? tx('PASSADA_TEXTO', { nome: props.colega })
          : undefined,
      };
    default:
      return null;
  }
});

// A passagem não deu certo e a ligação voltou sozinha: uma linha só, sem tirar a pessoa da conversa.
const TEXTO_DE_VOLTA = {
  nao_atendeu: 'VOLTOU_NAO_ATENDEU',
  agora_nao: 'VOLTOU_NAO_PODE',
  nao_deu: 'VOLTOU_NAO_DEU',
};
const textoDeVolta = computed(() =>
  props.avisoDeVolta && emLigacao.value
    ? tx(TEXTO_DE_VOLTA[props.avisoDeVolta] || 'VOLTOU_NAO_PODE', {
        nome: props.colega,
      })
    : ''
);
// A barra do tempo da passagem anda em doze passos de classe Tailwind (sem estilo solto).
const PASSOS_DA_BARRA = [
  'w-0',
  'w-1/12',
  'w-2/12',
  'w-3/12',
  'w-4/12',
  'w-5/12',
  'w-6/12',
  'w-7/12',
  'w-8/12',
  'w-9/12',
  'w-10/12',
  'w-11/12',
  'w-full',
];
const larguraDaPassagem = computed(
  () =>
    PASSOS_DA_BARRA[
      Math.min(12, Math.max(0, Math.round((1 - props.progressoPassagem) * 12)))
    ]
);

const TONS = {
  azul: 'bg-n-blue-3 outline-n-blue-6 text-n-blue-11',
  ambar: 'bg-n-amber-3 outline-n-amber-6 text-n-amber-11',
  verde: 'bg-n-teal-3 outline-n-teal-6 text-n-teal-11',
  neutro: 'bg-n-alpha-2 outline-n-alpha-3 text-n-slate-12',
};

// Quando começa a tocar, o foco vai para "Atender" (teclado e leitor de tela). Quem está escrevendo continua no campo
// (#4168): com o foco no botão, a barra de espaço atenderia sem querer.
const atender = ref(null);
watch(
  tocando,
  agora => {
    if (!agora || estaEscrevendo()) return;
    nextTick(() => atender.value?.$el?.focus?.());
  },
  { immediate: true }
);

const BOTAO = 'flex-1 !h-11';
// Em tela baixa, o aviso da espera sai da vista: repete o selo "Em espera" e o botão, e empurrava o nome ou "Encerrar"
// para fora (#4086). Chamando o colega ou falando com ele, fica o título. O leitor de tela continua lendo tudo.
const DEITADO_SEM = '[@media(max-height:31rem)]:sr-only';
const CHAMANDO_SEM_EXPLICACAO =
  '[@media(max-height:38rem)]:group-data-[duas]/ligacao:sr-only';
// Com a lista de colegas aberta, o aviso do microfone cabe na linha do telefone, sem aumentar o cartão.
const COM_LISTA = {
  sai: '[@media(max-height:52rem)]:group-data-[duas]/ligacao:sr-only',
  entra: 'hidden [@media(max-height:52rem)]:group-data-[duas]/ligacao:flex',
};
const ESPERA_SEM_AVISO = `${DEITADO_SEM} [@media(max-height:45rem)]:group-data-[duas]/ligacao:sr-only`;
</script>

<template>
  <!-- Barra fina: em ligação, para liberar a tela de escrever -->
  <div
    v-if="pequeno && emLigacao"
    class="dark flex items-center gap-3 h-14 ps-3 pe-2 bg-n-call-widget rounded-2xl shadow-xl outline outline-1 outline-n-call-widget-border"
    role="region"
    :aria-label="tx('TIPO')"
  >
    <!-- #3890: com alguém ouvindo, o fone roxo toma o lugar do ponto verde -->
    <span
      v-if="quemOuve"
      class="shrink-0 text-n-iris-11"
      :title="quemOuve"
      aria-hidden="true"
    >
      <Icon icon="i-ph-headphones-bold" class="size-4" />
    </span>
    <span
      v-else
      class="size-2 rounded-full bg-n-teal-10 animate-pulse shrink-0"
      aria-hidden="true"
    />
    <span
      class="flex-1 min-w-0 truncate text-sm font-medium text-n-call-widget-text"
    >
      {{ contato.nome }}
    </span>
    <span class="text-sm tabular-nums text-n-teal-11 shrink-0">
      {{ duracao }}
    </span>
    <!-- Avisa o leitor de tela quando alguém começa ou para de ouvir -->
    <p class="sr-only" aria-live="polite">{{ anuncioDeOuvintes }}</p>
    <Icon
      v-if="silenciado"
      icon="i-ph-microphone-slash-bold"
      class="size-4 text-n-amber-11 shrink-0"
    />
    <NextButton
      :label="tx('ABRIR')"
      slate
      faded
      sm
      class="!h-11"
      @click="emit('aumentar')"
    />
    <NextButton
      :label="tx('ENCERRAR')"
      icon="i-ph-phone-x-bold"
      ruby
      faded
      sm
      class="!h-11 ms-1"
      @click="emit('encerrar')"
    />
  </div>

  <div
    v-else
    class="dark flex flex-col p-4 bg-n-call-widget rounded-2xl shadow-xl outline outline-1 outline-n-call-widget-border"
    :class="deitado ? 'gap-3' : 'gap-4'"
    role="dialog"
    :aria-label="tx('TIPO')"
    :data-deitado="deitado ? '' : undefined"
  >
    <!-- Cabeçalho: de onde vem a ligação e o que está acontecendo (deitado, o selo vai na linha de quem liga) -->
    <div v-if="!deitado" class="flex items-center gap-2 min-w-0">
      <Icon icon="i-ri-whatsapp-fill" class="size-4 shrink-0 text-n-teal-10" />
      <span class="text-sm text-n-call-widget-sub-text truncate flex-1 min-w-0">
        {{ caixa || tx('TIPO') }}
      </span>
      <span
        v-if="selo.texto"
        class="flex items-center gap-1.5 text-sm font-medium shrink-0"
        :class="[selo.cor, selo.numeros && 'tabular-nums']"
        :aria-live="tocando ? 'assertive' : 'polite'"
      >
        <span
          v-if="selo.pulsa"
          class="size-2 rounded-full bg-current animate-pulse"
          aria-hidden="true"
        />
        {{ selo.texto }}
      </span>
    </div>

    <!-- Quem está ligando -->
    <div class="flex items-center gap-3 min-w-0">
      <Avatar
        :src="contato.avatar"
        :name="contato.nome"
        :size="deitado ? 40 : 48"
        rounded-full
      />
      <div class="min-w-0 flex-1">
        <p
          class="mb-0 text-base font-medium text-n-call-widget-text truncate tracking-tight"
        >
          {{ contato.nome }}
        </p>
        <p
          v-if="contato.telefone"
          class="mb-0 text-sm text-n-call-widget-sub-text truncate"
          :class="mudoComLista && COM_LISTA.sai"
        >
          {{ contato.telefone }}
        </p>
        <p
          v-if="mudoComLista"
          class="mb-0 items-center gap-1.5 text-sm text-n-amber-11"
          :class="COM_LISTA.entra"
          aria-hidden="true"
        >
          <Icon icon="i-ph-microphone-slash-bold" class="size-4 shrink-0" />
          <span class="truncate">{{ tx('MICROFONE_DESLIGADO') }}</span>
        </p>
      </div>
      <span
        v-if="deitado"
        class="flex items-center gap-1.5 text-sm font-medium shrink-0"
        :class="selo.cor"
        aria-live="assertive"
      >
        <span
          class="size-2 rounded-full bg-current animate-pulse"
          aria-hidden="true"
        />
        {{ selo.texto }}
      </span>
    </div>

    <!-- #3890: quem está ouvindo, sem falar (só quem atende vê); o leitor de tela ouve pela região do fim do cartão -->
    <p
      v-if="quemOuve"
      class="mb-0 -mt-1 flex items-center gap-2 text-sm text-n-iris-11"
      aria-hidden="true"
    >
      <Icon icon="i-ph-headphones-bold" class="size-4 shrink-0" />
      <span class="min-w-0">{{ quemOuve }}</span>
    </p>
    <!-- #3890: quem está ouvindo outra ligação sabe que atender para a escuta -->
    <p
      v-if="tocando && escutando"
      class="mb-0 -mt-1 flex items-center gap-2 text-sm text-n-iris-11"
    >
      <Icon icon="i-ph-headphones-bold" class="size-4 shrink-0" />
      <span class="min-w-0">{{ t('LIGACAO_NO_PAINEL.ESCUTA.CHEGOU') }}</span>
    </p>

    <!-- Colega recebendo: quem passou e o contexto da conversa -->
    <div v-if="tocando && souQuemRecebe" class="flex flex-col gap-3">
      <p
        class="mb-0 flex items-start gap-2 text-sm font-medium text-n-call-widget-text"
      >
        <Icon
          icon="i-ph-user-switch-bold"
          class="size-4 shrink-0 mt-0.5 text-n-teal-11"
        />
        {{
          tx(falarAntes ? 'RECEBE_FALAR_ANTES' : 'RECEBE_PASSADA', {
            nome: passadaPor,
          })
        }}
      </p>
      <div
        v-if="ultimaMensagem"
        class="flex flex-col gap-1 p-3 rounded-xl bg-n-alpha-2 outline outline-1 outline-n-alpha-3"
      >
        <span class="text-xs font-medium text-n-call-widget-sub-text">
          {{ tx('ULTIMA_MENSAGEM') }}
        </span>
        <span class="text-sm text-n-slate-12 line-clamp-2">
          {{ ultimaMensagem }}
        </span>
      </div>
      <p class="mb-0 text-sm text-n-call-widget-sub-text">
        {{
          emOutraLigacaoCom
            ? tx('ENCERRA_A_OUTRA', { nome: emOutraLigacaoCom })
            : tx(falarAntes ? 'RECEBE_CLIENTE_ESPERA' : 'RECEBE_TEXTO')
        }}
      </p>
    </div>

    <p
      v-else-if="tocando && !indoProCelular && !deitado && !confirmandoRecusa"
      class="mb-0 text-sm text-n-call-widget-sub-text"
    >
      {{
        emOutraLigacaoCom
          ? tx('ENCERRA_A_OUTRA', { nome: emOutraLigacaoCom })
          : tx('TAMBEM_NO_CELULAR')
      }}
    </p>

    <p
      v-if="chamando"
      class="mb-0 text-sm text-n-call-widget-sub-text"
      aria-live="polite"
    >
      {{ chamando }}
    </p>

    <p
      v-if="emLigacao && esperaFalhou && !escolhendo"
      class="mb-0 flex items-start gap-2 p-3 rounded-xl text-sm bg-n-amber-3 text-n-amber-11 outline outline-1 outline-n-amber-6"
      role="alert"
    >
      <Icon icon="i-ph-warning-circle-bold" class="size-4 shrink-0 mt-0.5" />
      {{ tx('ESPERA_FALHOU') }}
    </p>

    <p
      v-if="textoDeVolta && !escolhendo"
      class="mb-0 flex items-start gap-2 p-3 rounded-xl text-sm bg-n-amber-3 text-n-amber-11 outline outline-1 outline-n-amber-6"
      role="status"
    >
      <Icon icon="i-ph-arrow-u-up-left-bold" class="size-4 shrink-0 mt-0.5" />
      {{ textoDeVolta }}
    </p>

    <p
      v-if="emLigacao && silenciado"
      class="mb-0 flex items-center gap-2 text-sm text-n-amber-11"
      :class="mudoComLista && COM_LISTA.sai"
      role="status"
    >
      <Icon icon="i-ph-microphone-slash-bold" class="size-4 shrink-0" />
      {{ tx('SILENCIADO') }}
    </p>

    <p
      v-if="emLigacao && foneTrocado"
      class="mb-0 flex items-center gap-2 text-sm text-n-call-widget-sub-text"
      role="status"
    >
      <Icon icon="i-ph-headset-bold" class="size-4 shrink-0" />
      {{ tx('FONE_TROCADO') }}
    </p>

    <!-- Aviso: o que aconteceu e o que fazer -->
    <EscolherColega
      v-if="escolhendo && podeEscolher"
      :colegas="colegas"
      :da-espera="emEspera"
      :mudo="silenciado"
      :ficou-ocupado="ficouOcupado"
      @passar="id => passar(id, 'direto')"
      @falar-antes="id => passar(id, 'falar_antes')"
      @voltar="fecharLista"
    />

    <div
      v-else-if="aviso"
      class="flex gap-3 rounded-xl outline outline-1"
      :class="[
        TONS[aviso.tom],
        deitado ? 'px-3 py-2.5' : 'p-3',
        emEspera && ESPERA_SEM_AVISO,
      ]"
      role="status"
    >
      <Spinner
        v-if="abrindo || aviso.carregando"
        class="size-5 shrink-0 mt-0.5"
      />
      <Icon v-else :icon="aviso.icone" class="size-5 shrink-0 mt-0.5" />
      <div class="min-w-0 flex-1 flex flex-col gap-1">
        <p class="mb-0 text-sm font-semibold">{{ aviso.titulo }}</p>
        <p
          v-if="aviso.texto"
          class="mb-0 text-sm text-n-slate-12"
          :class="[
            (passando || comColega) && DEITADO_SEM,
            passando && CHAMANDO_SEM_EXPLICACAO,
          ]"
          :aria-hidden="aviso.textoLeitor ? 'true' : undefined"
        >
          {{ aviso.texto }}
        </p>
        <p v-if="aviso.textoLeitor" class="sr-only">
          {{ aviso.textoLeitor }}
        </p>
        <ol
          v-if="aviso.passos"
          class="mb-0 ps-4 list-decimal text-sm text-n-slate-12 flex flex-col gap-1"
        >
          <li v-for="passo in aviso.passos" :key="passo">{{ passo }}</li>
        </ol>
        <p v-if="aviso.rodape" class="mb-0 mt-1 text-sm text-n-slate-11">
          {{ aviso.rodape }}
        </p>
        <div
          v-if="aviso.progresso"
          class="mt-2 h-1.5 rounded-full bg-n-amber-5 overflow-hidden"
          aria-hidden="true"
        >
          <div
            class="h-full bg-n-amber-9 transition-[width] duration-1000 ease-linear"
            :style="{ width: `${Math.round((1 - progressoReconexao) * 100)}%` }"
          />
        </div>
        <!-- E1: o tempo que falta para a agente atender, encolhendo a cada segundo -->
        <div
          v-if="aviso.contagem"
          class="mt-2 h-1.5 rounded-full bg-n-teal-5 overflow-hidden"
          aria-hidden="true"
        >
          <div
            class="h-full bg-n-teal-9 transition-[width] duration-1000 ease-linear motion-reduce:transition-none"
            :style="{ width: `${larguraDaContagem}%` }"
          />
        </div>
        <div
          v-if="aviso.progressoPassagem"
          class="mt-2 h-1.5 rounded-full bg-n-blue-5 overflow-hidden"
          aria-hidden="true"
        >
          <div
            class="h-full bg-n-blue-9 transition-[width] duration-1000 ease-linear"
            :class="larguraDaPassagem"
          />
        </div>
      </div>
    </div>

    <!-- Recusar: só depois de confirmar, porque derruba a ligação também no celular -->
    <div
      v-if="tocando && confirmandoRecusa"
      class="flex flex-col gap-3 p-3 rounded-xl bg-n-ruby-3 outline outline-1 outline-n-ruby-6"
      role="alertdialog"
    >
      <p class="mb-0 text-sm text-n-slate-12">{{ tx('RECUSAR_AVISO') }}</p>
      <div class="flex gap-2">
        <NextButton
          :label="tx('RECUSAR_SIM')"
          icon="i-ph-phone-x-bold"
          ruby
          class="!h-11 flex-auto"
          @click="emit('recusar')"
        />
        <NextButton
          :label="tx('VOLTAR')"
          slate
          faded
          class="!h-11 flex-auto"
          @click="confirmandoRecusa = false"
        />
      </div>
    </div>

    <!-- Ações: sempre com nome, alvo de 44 px -->
    <!-- E1: com a agente segurada, o cartão fica até o desfecho (no celular, ou ela atendeu) e guarda a saída de
         atender por aqui; sem agente, Fechar como antes -->
    <div
      v-else-if="indoProCelular && AINDA_PODE_IR_PRO_CELULAR.includes(e)"
      class="flex flex-col gap-2"
    >
      <NextButton
        v-if="segurando"
        :label="
          agenteAtendendo
            ? tx('ATENDER_NO_LUGAR', { nome: agente })
            : tx('ATENDER_AQUI')
        "
        icon="i-ph-phone-fill"
        slate
        faded
        lg
        class="!h-11"
        @click="emit('atender')"
      />
      <template v-else>
        <NextButton
          :label="tx('FECHAR')"
          slate
          faded
          lg
          class="!h-11"
          @click="emit('atenderNoCelular')"
        />
        <NextButton
          v-if="tocando && !souQuemRecebe"
          :label="tx('ATENDER_AQUI')"
          icon="i-ph-phone-fill"
          slate
          link
          class="!h-11 self-center"
          @click="emit('atender')"
        />
      </template>
    </div>

    <AcoesDaSaida
      v-else-if="acoesDeSaida"
      :estado="e"
      :saida="saida"
      @acao="acao => emit('saida', acao)"
    />

    <div
      v-else-if="!escolhendo"
      class="flex gap-2"
      :class="[
        ((tocando && !deitado) ||
          problemaNoMicrofone ||
          acabouSemConversa ||
          CLIENTE_NA_MUSICA.includes(e)) &&
          'flex-col',
        (deitado || acompanharNaConversa) && 'flex-wrap',
      ]"
    >
      <template v-if="tocando && souQuemRecebe">
        <NextButton
          ref="atender"
          :label="
            falarAntes
              ? tx('ATENDER_E_FALAR_COM', { nome: passadaPor })
              : tx('ATENDER')
          "
          icon="i-ph-phone-fill"
          teal
          lg
          class="!h-11"
          @click="emit('atender')"
        />
        <NextButton
          :label="tx('AGORA_NAO')"
          slate
          faded
          lg
          class="!h-11"
          @click="emit('agoraNao')"
        />
      </template>

      <template v-else-if="tocando">
        <NextButton
          v-if="agenteAtendendo"
          ref="atender"
          :label="tx('ATENDER_NO_LUGAR', { nome: agente })"
          icon="i-ph-phone-fill"
          slate
          faded
          lg
          class="!h-11"
          :class="deitado && 'flex-auto whitespace-nowrap'"
          @click="emit('atender')"
        />
        <NextButton
          v-else
          ref="atender"
          :label="tx('ATENDER')"
          icon="i-ph-phone-fill"
          teal
          lg
          class="!h-11"
          :class="deitado && 'flex-auto whitespace-nowrap'"
          @click="emit('atender')"
        />
        <!-- Bia já está pegando: o celular para de tocar; sobra "Atender no lugar de Bia" -->
        <NextButton
          v-if="!agenteAtendendo"
          :label="tx('ATENDER_NO_CELULAR')"
          icon="i-ph-device-mobile-bold"
          slate
          faded
          lg
          class="!h-11"
          :class="deitado && 'flex-auto whitespace-nowrap'"
          @click="irProCelular"
        />
        <!-- Deitado, o "Passar para Bia" (ou Recusar) fica na mesma linha dos outros botões -->
        <template v-if="deitado">
          <NextButton
            v-if="mostraDeixarComAgente"
            :label="tx('PASSAR_PARA', { nome: agente })"
            icon="i-lucide-sparkles"
            teal
            faded
            lg
            class="!h-11 flex-auto whitespace-nowrap"
            data-deixar-com-agente
            @click="emit('deixarComAgente')"
          />
          <NextButton
            v-else-if="mostraRecusar"
            :label="tx('RECUSAR')"
            ruby
            faded
            lg
            class="!h-11 flex-auto whitespace-nowrap"
            @click="confirmandoRecusa = true"
          />
        </template>
      </template>

      <NextButton
        v-else-if="abrindo"
        :label="tx('CONECTANDO')"
        teal
        lg
        is-loading
        disabled
        :class="BOTAO"
      />

      <template v-else-if="problemaAoReceber">
        <NextButton
          :label="tx('TENTAR_DE_NOVO')"
          icon="i-ph-arrow-clockwise-bold"
          teal
          lg
          class="!h-11"
          @click="emit('tentarDeNovo')"
        />
        <NextButton
          :label="tx('AGORA_NAO')"
          slate
          faded
          lg
          class="!h-11"
          @click="emit('agoraNao')"
        />
      </template>

      <template v-else-if="problemaNoMicrofone">
        <NextButton
          :label="tx('ATENDER_NO_CELULAR')"
          icon="i-ph-device-mobile-bold"
          :color="celularPrimeiro ? 'teal' : 'slate'"
          :variant="celularPrimeiro ? 'solid' : 'faded'"
          lg
          class="!h-11"
          :class="celularPrimeiro ? 'order-first' : 'order-last'"
          @click="indoProCelular = true"
        />
        <NextButton
          :label="tx('TENTAR_DE_NOVO')"
          icon="i-ph-arrow-clockwise-bold"
          :color="celularPrimeiro ? 'slate' : 'teal'"
          :variant="celularPrimeiro ? 'faded' : 'solid'"
          lg
          class="!h-11"
          @click="emit('tentarDeNovo')"
        />
      </template>

      <div v-else-if="emLigacao" class="flex flex-col gap-2 w-full">
        <!-- Colunas alinhadas: os rótulos longos (Passar, Ligar microfone) à esquerda -->
        <div v-if="espera" class="flex gap-2">
          <NextButton
            v-if="podePassar"
            ref="botaoPassar"
            :label="tx('PASSAR_PARA_COLEGA')"
            icon="i-ph-user-switch-bold"
            slate
            faded
            lg
            class="flex-[3] min-w-0 !h-11 !px-2.5 !gap-1.5"
            @click="escolhendo = true"
          />
          <NextButton
            :label="tx('ESPERA')"
            icon="i-ph-pause-bold"
            slate
            faded
            lg
            :is-loading="aguardando === 'espera'"
            :disabled="aguardando === 'espera'"
            class="flex-[2] min-w-0 !h-11 !px-2.5 !gap-1.5"
            @click="emit('espera')"
          />
        </div>
        <div class="flex gap-2">
          <NextButton
            :label="silenciado ? tx('LIGAR_MICROFONE') : tx('SILENCIAR')"
            :icon="
              silenciado ? 'i-ph-microphone-bold' : 'i-ph-microphone-slash-bold'
            "
            :color="silenciado ? 'amber' : 'slate'"
            :variant="silenciado ? 'solid' : 'faded'"
            lg
            class="flex-[3] min-w-0 !h-11 !px-2.5 !gap-1.5"
            :aria-pressed="silenciado"
            @click="emit('alternarMicrofone')"
          />
          <NextButton
            :label="tx('ENCERRAR')"
            icon="i-ph-phone-x-bold"
            ruby
            lg
            class="flex-[2] min-w-0 !h-11 !px-2.5 !gap-1.5"
            @click="emit('encerrar')"
          />
        </div>
      </div>

      <template v-else-if="emEspera">
        <NextButton
          :label="tx('VOLTAR_PARA_O_CLIENTE')"
          icon="i-ph-play-bold"
          teal
          lg
          :is-loading="aguardando === 'retomar'"
          :disabled="aguardando === 'retomar'"
          class="!h-11"
          @click="emit('retomar')"
        />
        <NextButton
          v-if="podePassar"
          ref="botaoPassar"
          :label="tx('PASSAR_PARA_COLEGA')"
          icon="i-ph-user-switch-bold"
          slate
          faded
          lg
          class="!h-11"
          @click="escolhendo = true"
        />
      </template>

      <NextButton
        v-else-if="passando"
        :label="tx('VOLTAR_PARA_O_CLIENTE')"
        icon="i-ph-play-bold"
        slate
        faded
        lg
        class="!h-11"
        @click="emit('cancelarPassagem')"
      />

      <NextButton
        v-else-if="comColega && souQuemRecebe"
        :label="tx('AGORA_NAO')"
        slate
        faded
        lg
        class="!h-11"
        @click="emit('agoraNao')"
      />

      <template v-else-if="comColega">
        <NextButton
          :label="tx('PASSAR_A_LIGACAO', { nome: colega })"
          icon="i-ph-user-switch-bold"
          teal
          lg
          class="!h-11"
          @click="emit('concluirPassagem')"
        />
        <NextButton
          :label="tx('VOLTAR_PARA_O_CLIENTE')"
          icon="i-ph-play-bold"
          slate
          faded
          lg
          class="!h-11"
          @click="emit('cancelarPassagem')"
        />
      </template>

      <NextButton
        v-else-if="reconectando"
        :label="tx('ENCERRAR')"
        icon="i-ph-phone-x-bold"
        ruby
        faded
        lg
        :class="BOTAO"
        @click="emit('encerrar')"
      />

      <template v-else-if="acabouSemConversa">
        <NextButton
          v-if="!algoAberto"
          :label="tx('ESCREVER_PARA_O_CLIENTE')"
          icon="i-ph-chat-circle-text-bold"
          blue
          lg
          class="!h-11"
          @click="emit('escrever')"
        />
        <NextButton
          :label="tx('FECHAR')"
          slate
          faded
          lg
          class="!h-11"
          @click="emit('fechar')"
        />
      </template>

      <template v-else-if="acompanharNaConversa">
        <NextButton
          :label="tx('ACOMPANHAR_NA_CONVERSA')"
          icon="i-ph-chat-circle-text-bold"
          blue
          lg
          class="!h-11 flex-auto whitespace-nowrap"
          data-acompanhar-na-conversa
          @click="emit('irParaConversa')"
        />
        <NextButton
          :label="tx('FECHAR')"
          slate
          faded
          lg
          class="!h-11 flex-auto whitespace-nowrap"
          @click="emit('fechar')"
        />
      </template>

      <NextButton
        v-else-if="fechaSo"
        :label="tx('FECHAR')"
        slate
        faded
        lg
        :class="BOTAO"
        @click="emit('fechar')"
      />
    </div>

    <!-- Rodapé: ir para a conversa; recusar (tocando) ou diminuir (em ligação) -->
    <div
      v-if="mostraRodape && !deitado"
      class="flex flex-wrap items-center justify-between gap-x-2 -mx-1 -mb-1"
    >
      <NextButton
        v-if="mostraIrParaConversa"
        :label="tx('IR_PARA_A_CONVERSA')"
        icon="i-ph-chat-circle-text-bold"
        slate
        ghost
        class="!h-11 whitespace-nowrap max-[359px]:!px-3"
        @click="emit('irParaConversa')"
      />
      <NextButton
        v-if="mostraDeixarComAgente"
        :label="tx('PASSAR_PARA', { nome: agente })"
        icon="i-lucide-sparkles"
        teal
        ghost
        class="!h-11 ms-auto whitespace-nowrap"
        data-deixar-com-agente
        @click="emit('deixarComAgente')"
      />
      <NextButton
        v-else-if="mostraRecusar"
        :label="tx('RECUSAR')"
        ruby
        ghost
        class="!h-11 ms-auto whitespace-nowrap max-[359px]:!px-3"
        @click="confirmandoRecusa = true"
      />
      <NextButton
        v-else-if="emEspera"
        :label="tx('ENCERRAR')"
        icon="i-ph-phone-x-bold"
        ruby
        ghost
        class="!h-11 ms-auto whitespace-nowrap"
        @click="emit('encerrar')"
      />
      <NextButton
        v-else-if="emLigacao"
        :label="tx('DIMINUIR')"
        icon="i-ph-caret-down-bold"
        slate
        ghost
        class="!h-11 ms-auto whitespace-nowrap"
        @click="emit('diminuir')"
      />
    </div>
    <!-- #3890: o aviso de quem começou a ouvir, numa região sempre montada (a que nasce junto com o texto pode não ser
         lida) -->
    <p class="sr-only" aria-live="polite">{{ anuncioDeOuvintes }}</p>
  </div>
</template>
