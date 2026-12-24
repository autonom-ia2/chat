<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { intlLocale, relativeTime } from '../metaAdsHelpers';
import BotaoDoTopo from './BotaoDoTopo.vue';
import ListaDaFila from './ListaDaFila.vue';
import TopoDoCuidado from './TopoDoCuidado.vue';
import { SO_SEGUIDOR, vaiSemMaterial } from './caminhoDoPrivado';
import { lendoAgora, montarFila, redeParada } from './filaDoCuidado';
import {
  NO_COMENTARIO,
  NO_PRIVADO,
  NOMES,
  RELIGA_NA_PAGINA,
} from './quemResponde';
import { SITES } from './redes';
import { useCopiarLink } from './useCopiarLink';
import ConviteDaVenda from './venda/ConviteDaVenda.vue';
import PedidoDeAviso from './venda/PedidoDeAviso.vue';

// Cuidar dos comentários ligado (#4059): uma fila só. No alto, a primeira pessoa que espera (ou o grupo que um toque resolve), com um
// botão; embaixo, as outras; por fim, os números. Ninguém esperando, o alto diz isso em uma frase. Pausado ou sem quem responda, o alto
// traz o botão que resolve, e a fila fica embaixo. Sem `canManage`, a tela mostra quem espera e o link para mandar a quem resolve.
// Com a venda (#4010), quem quer comprar é o primeiro da fila, e o alto também diz quem responde o Direct e onde a dona é avisada.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
  post: { type: Object, default: null },
  // O nome do post ou do anúncio sem texto ("Post do Instagram").
  nomeDoPost: { type: String, default: '' },
  // { nome, Quem, quem, deQuem }: o agente, como cada frase o chama.
  agente: { type: Object, required: true },
  // O que a tela chama de quem comentou: item => { Nome, nome }.
  nomesDe: { type: Function, required: true },
  canManage: { type: Boolean, default: false },
  // #2520: sem a tela dos comentários (a flag desligada), responder é na rede.
  respondeAqui: { type: Function, default: () => true },
  linkDoPost: { type: String, default: '' },
  noAnuncio: { type: Boolean, default: false },
  // Os comentários com a mensagem a caminho, que já saíram da fila, e os que não saíram ({ id: código }).
  indo: { type: Array, default: () => [] },
  naoSairam: { type: Object, default: () => ({}) },
  // "Mandar de novo" para todos está indo.
  mandandoDeNovo: { type: Boolean, default: false },
  busy: { type: Boolean, default: false },
  // O cuidado só manda no privado, e a rede não deixa: o agente não tem o que fazer com os comentários de antes.
  semSaida: { type: Boolean, default: false },
  // A conexão caiu, e o alto da tela é o do aviso: aqui, só os números e os ajustes.
  semTopo: { type: Boolean, default: false },
  // #4010: o useVendaNoPost e o useAvisosDaVenda, já abertos (reactive). Sem a venda na conta, `venda.sale` é null e nada aqui muda.
  venda: { type: Object, default: () => ({}) },
  avisos: { type: Object, default: () => ({}) },
  // Acabou de começar a vender, ou tocou em "Me avisar": o alto pergunta onde.
  pedindoAviso: { type: Boolean, default: false },
  // Acabou de dizer onde: a linha verde já conta que ela é avisada, e o alto não repete.
  avisoPronto: { type: Boolean, default: false },
});
const emit = defineEmits([
  'fazer',
  'naRede',
  'voltarACuidar',
  'escolher',
  'abrirAgente',
  'abrirAgentes',
  'outros',
  'ajustes',
  'vender',
  'quiseram',
  'pedirAviso',
  'avisoPronto',
  'tirarDoDirect',
  'porDeVolta',
]);

const KEY = 'META_ADS_COMMENTS_AI.FILA';
const { locale, t } = useI18n();
const { copiado, copiar } = useCopiarLink();
const format = valor =>
  new Intl.NumberFormat(intlLocale(locale.value)).format(valor);
const contado = (chave, count, extra = {}) =>
  t(
    `${KEY}.${chave}`,
    { count: format(count), ...props.agente, ...extra },
    count
  );
const texto = (chave, extra = {}) =>
  t(`${KEY}.${chave}`, { ...props.agente, ...extra });
// As frases da venda chamam pelo nome quem responde o Direct.
const daVenda = (chave, extra = {}) =>
  t(`META_ADS_COMMENTS_AI.VENDA.${chave}`, {
    nome: props.venda.nome,
    ...extra,
  });

const noPrivado = computed(() => props.data.modes?.includes(NO_PRIVADO));
const noComentario = computed(() => props.data.modes?.includes(NO_COMENTARIO));
const pausado = computed(() => props.data.care === 'paused');
const parada = computed(() => redeParada(props.data));
const responde = computed(() => !pausado.value && !parada.value);
// Vende aqui, e ninguém responde quem escreve no Direct.
const direto = computed(
  () =>
    responde.value &&
    Boolean(props.venda.vende && props.venda.sale?.direct_stopped)
);
const fila = computed(() =>
  montarFila(props.data, {
    agenteLe: responde.value && !props.semSaida,
    indo: props.indo,
  })
);

// Uma linha da fila vira o que a tela mostra. Quem só vê não tem botão; a primeira ganha o link para mandar a quem resolve.
const semMaterial = computed(() => vaiSemMaterial(props.data));
const DO_MATERIAL = ['NAO_RECEBEU', 'NAO_DEIXOU', 'PRAZO', 'MANDAR_TODOS'];
const comMaterial = tipo =>
  DO_MATERIAL.includes(tipo) && semMaterial.value ? `${tipo}_MENSAGEM` : tipo;
const naRede = ({ item, acao }) =>
  acao === 'responder' && !item.direct_open && !props.respondeAqui(item);
const textoDoGrupo = ({ tipo, itens }) => {
  if (!props.canManage)
    return texto(tipo === 'ANTES' ? 'SO_VE' : 'SO_VE_GRUPO');
  if (tipo === 'MANDAR_TODOS') {
    const [um, dois, ...outras] = itens;
    return outras.length
      ? contado('GRUPO.NOMES', outras.length, {
          um: props.nomesDe(um).Nome,
          dois: props.nomesDe(dois).nome,
        })
      : texto('GRUPO.DOIS', {
          um: props.nomesDe(um).Nome,
          dois: props.nomesDe(dois).nome,
        });
  }
  return contado(`GRUPO.${tipo}`, itens.length);
};
const ICONE = {
  responder: 'i-lucide-reply',
  mandar: 'i-lucide-send',
  abrir: 'i-lucide-message-circle',
  'mandar-todos': 'i-lucide-send',
  'de-novo': 'i-lucide-refresh-cw',
  ligar: 'i-lucide-arrow-right',
  'deixar-com-o-agente': 'i-lucide-sparkles',
  'responder-no-direct': 'i-lucide-reply',
  chamar: 'i-lucide-message-circle',
};
const dicaDe = (linha, nomes, rede) => {
  if (props.naoSairam[linha.id] && linha.acao === 'mandar')
    return texto('DICA.NAO_SAIU');
  if (naRede(linha))
    return texto(props.linkDoPost ? 'DICA.NA_REDE' : 'DICA.NA_REDE_SEM_POST', {
      rede,
      ...nomes,
    });
  if (!linha.dica) return '';
  const chave =
    linha.dica === 'PECA' && linha.item.network === 'facebook'
      ? 'PECA_MESSENGER'
      : linha.dica;
  return texto(`DICA.${chave}`, nomes);
};
const rotuloDe = (linha, rede) => {
  if (naRede(linha)) return texto('BOTAO.NA_REDE', { rede });
  const chave = linha.acao.replaceAll('-', '_').toUpperCase();
  return linha.itens
    ? contado(`BOTAO.${chave}`, linha.itens.length)
    : texto(`BOTAO.${chave}`);
};
// Quem espera no Direct. Com o WhatsApp dela, a linha mostra o número e a melhor hora; sem ele, o que ela escreveu.
const falaDaPessoa = ({ phone, best_time: horario, said }) => {
  if (phone)
    return horario
      ? daVenda('FILA.PREFERE', { horario })
      : daVenda('FILA.DEIXOU');
  return said ? `“${said}”` : '';
};
const vistaDaPessoa = linha => {
  const { pessoa, tipo, acao } = linha;
  const nomes = {
    Nome: pessoa.name || texto('ALGUEM.INICIO'),
    nome: pessoa.name || texto('ALGUEM.MEIO'),
  };
  const titulo = daVenda(`FILA.TITULO.${tipo}`, nomes);
  return {
    ...linha,
    frase: titulo,
    quem: titulo,
    nome: nomes.Nome,
    quando: relativeTime(pessoa.at, locale.value, 'short'),
    fala: falaDaPessoa(pessoa),
    telefone: pessoa.phone ? telefoneNoTexto(pessoa.phone) : '',
    botao:
      acao === 'chamar' ? daVenda('FILA.CHAMAR') : texto('BOTAO.RESPONDER'),
    icone: ICONE[acao],
  };
};
const vista = linha => {
  if (linha.pessoa) return vistaDaPessoa(linha);
  const { itens, tipo, item } = linha;
  const rede = NOMES[(item || itens[0]).network];
  const pronta = {
    ...linha,
    botao: props.canManage ? rotuloDe(linha, rede) : '',
    icone: ICONE[linha.acao],
  };
  if (itens)
    return {
      ...pronta,
      titulo: contado(`TITULO.${comMaterial(tipo)}`, itens.length),
      frase: contado(`TITULO.${comMaterial(tipo)}`, itens.length),
      texto: textoDoGrupo(linha),
    };
  const nomes = props.nomesDe(item);
  return {
    ...pronta,
    href:
      props.canManage && naRede(linha)
        ? props.linkDoPost || SITES[item.network]
        : '',
    icone: naRede(linha) ? 'i-lucide-external-link' : pronta.icone,
    frase: texto(`TITULO.${comMaterial(tipo)}`, { rede }),
    nome: nomes.Nome,
    quem: texto(`MOTIVO.${tipo}`, nomes),
    quando: relativeTime(item.created_time, locale.value, 'short'),
    fala: `“${item.text}”`,
    dica: props.canManage ? dicaDe(linha, nomes, rede) : texto('SO_VE'),
  };
};
const linhas = computed(() => fila.value.linhas.map(vista));
const primeira = computed(() =>
  responde.value && !direto.value ? linhas.value[0] : null
);
const comPedido = computed(
  () => props.pedindoAviso && responde.value && !direto.value && !primeira.value
);

// As mensagens a caminho: quantas faltam e em quanto tempo termina (a rede limita por hora).
const queue = computed(() => props.data.queue || {});
const aCaminho = computed(
  () => (queue.value.waiting || 0) + (queue.value.retrying?.length || 0)
);
const mandando = computed(() =>
  responde.value && noPrivado.value ? aCaminho.value : 0
);
// O envio foi desligado com gente esperando a vez: o servidor devolve um por um, e a tela não promete.
const devolvendo = computed(() =>
  responde.value && !noPrivado.value ? aCaminho.value : 0
);
const termina = computed(() =>
  queue.value.waiting && queue.value.hours
    ? contado('TERMINA', queue.value.hours)
    : ''
);
const lendo = computed(() => lendoAgora(props.data));
const andamento = computed(() => {
  if (mandando.value)
    return { frase: contado('MANDANDO', mandando.value), apoio: termina.value };
  if (lendo.value) return { frase: contado('LENDO', lendo.value), apoio: '' };
  return null;
});

const numeros = computed(() => {
  const { sent, replied, public: publicas, path } = props.data.results || {};
  const doCaminho = [
    ['PEDIRAM', path?.asked],
    ['RECEBERAM', path?.received],
    ['NOVOS', path?.new_followers],
  ];
  const doPrivado = [
    ['RECEBERAM', sent],
    ['RESPONDERAM', replied],
  ];
  const seguidor = props.data.delivery === SO_SEGUIDOR && path;
  const { vende } = props.venda;
  const privados = seguidor ? doCaminho.slice(vende ? 1 : 0) : doPrivado;
  const comRespondidos =
    noComentario.value &&
    !(noPrivado.value && (seguidor || vende || !publicas));
  const lista = [
    ...(noPrivado.value ? privados : []),
    ...(comRespondidos ? [['RESPONDIDOS', publicas]] : []),
    ...(vende ? [['QUISERAM', props.venda.sale.wanted]] : []),
  ].map(([chave, valor]) => {
    const quantos = Number(valor) || 0;
    const comprar = chave === 'QUISERAM';
    return {
      chave,
      valor: quantos,
      nome: comprar
        ? t('META_ADS_COMMENTS_AI.VENDA.FILA.QUISERAM', quantos)
        : contado(`NUMEROS.${chave}`, quantos),
      abre: comprar && quantos > 0,
    };
  });
  return lista.some(({ valor }) => valor) ? lista : [];
});

const veAgentes = usePermissionGranted('autonomia_view');
const mudaAgentes = usePermissionGranted('autonomia_manage');
const PONTO = '·';
const COLUNAS = ['', 'grid-cols-1', 'grid-cols-2', 'grid-cols-3'];
const LINK = computed(() => ({
  texto: texto(copiado.value ? 'COPIADO' : 'COPIAR'),
  icone: copiado.value ? 'i-lucide-check' : 'i-lucide-link',
  tocar: copiar,
}));

const apoioPausado = () => {
  if (!props.canManage) return texto('PAUSADO.SEM_ACESSO');
  return aCaminho.value
    ? contado('PAUSADO.COM_FILA', aCaminho.value)
    : texto('PAUSADO.TEXTO');
};
// Pausar o post não tira a atendente do Direct: o alto diz as duas coisas, e dá para tirar.
const pausadoComVenda = () => {
  const frase = daVenda(
    props.noAnuncio ? 'ALTO.PAUSOU_ANUNCIO' : 'ALTO.PAUSOU'
  );
  const { atendente, soRecebe, podeTirar, podePorDeVolta, mexendo } =
    props.venda;
  if (!atendente)
    return {
      frase,
      apoio: podePorDeVolta ? daVenda('ALTO.NEM_NO_DIRECT') : apoioPausado(),
    };
  return {
    frase,
    apoio: [
      apoioPausado(),
      !aCaminho.value && daVenda(soRecebe ? 'ALTO.SO_RECEBE' : 'ALTO.CONTINUA'),
    ]
      .filter(Boolean)
      .join(' '),
    link: podeTirar && {
      texto: daVenda('PAROU.TIRAR'),
      tocar: () => !mexendo && emit('tirarDoDirect'),
    },
  };
};
const topoPausado = () => ({
  frase: texto(props.canManage ? 'PAUSADO.TITULO' : 'PAUSADO.TITULO_SO_VE'),
  apoio: apoioPausado(),
  ...(props.canManage && props.venda.vende ? pausadoComVenda() : {}),
  botao: props.canManage
    ? {
        texto: texto('PAUSADO.BOTAO'),
        icone: 'i-lucide-play',
        indo: props.busy || props.venda.mexendo,
        tocar: () => emit('voltarACuidar'),
      }
    : LINK.value,
});
const topoParado = () => {
  const { motivo, agente } = parada.value;
  if (RELIGA_NA_PAGINA.includes(motivo) && agente) {
    const podeReligar =
      props.canManage && (veAgentes.value || mudaAgentes.value);
    return {
      frase: texto('PAROU.TITULO'),
      apoio: texto(podeReligar ? 'PAROU.TEXTO' : 'PAROU.SEM_ACESSO'),
      botao: podeReligar
        ? {
            texto: texto('PAROU.BOTAO'),
            tocar: () => emit('abrirAgente', agente.id),
          }
        : LINK.value,
    };
  }
  const falta = ['sem_porta', 'lia'].includes(motivo) ? 'SEM_QUEM' : 'FALTA';
  return {
    frase: texto(`${falta}.TITULO`),
    apoio: props.canManage
      ? texto(falta === 'FALTA' ? `FALTA.${motivo}` : 'SEM_QUEM.TEXTO', {
          rede: NOMES[parada.value.network],
        })
      : texto('SEM_QUEM.SEM_ACESSO'),
    botao: props.canManage
      ? { texto: texto(`${falta}.BOTAO`), tocar: () => emit('escolher') }
      : LINK.value,
  };
};
const topoDoDirect = () => {
  const { podePorDeVolta, quemEntra, mexendo, mexeNosAgentes } = props.venda;
  // Ninguém pode entrar com um toque: quem cuida dos agentes escolhe na tela deles.
  if (!podePorDeVolta && mexeNosAgentes)
    return {
      frase: daVenda('PAROU.TITULO'),
      apoio: daVenda('PAROU.EM_AGENTES'),
      botao: {
        texto: daVenda('PAROU.ABRIR_AGENTES'),
        tocar: () => emit('abrirAgentes'),
      },
    };
  const saiu = quemEntra?.action === 'poe';
  const apoio = saiu ? 'PAROU.SAIU' : 'PAROU.TOQUE';
  return {
    frase: daVenda('PAROU.TITULO'),
    apoio: daVenda(podePorDeVolta ? apoio : 'PAROU.SEM_ACESSO'),
    botao: podePorDeVolta
      ? {
          texto: daVenda(saiu ? 'PAROU.BOTAO' : 'PAROU.BOTAO_NOVA'),
          icone: saiu ? 'i-lucide-rotate-ccw' : undefined,
          indo: mexendo,
          tocar: () => emit('porDeVolta'),
        }
      : LINK.value,
  };
};
// Todos os que respondem estão de pé; senão, a frase não promete que o agente está cuidando.
const agenteDePe = computed(() => {
  const redes = props.data.responders || [];
  return redes.length > 0 && redes.every(rede => !rede.motivo);
});
// Há comentário recente que não deu para ler (#4059): a tela não diz que não falta ninguém.
const faltaLer = computed(() => Boolean(props.data.unread_recent));
const apoioEmDia = () => {
  if (devolvendo.value) return contado('DEVOLVENDO', devolvendo.value);
  const antigos = props.canManage ? fila.value.antigos.length : 0;
  if (antigos) return contado('ANTIGOS', antigos);
  if (noPrivado.value && props.data.delivery === SO_SEGUIDOR)
    return texto('EM_DIA.SEGUIDOR');
  if (faltaLer.value) return '';
  if (props.venda.vende && props.avisos.avisaCompra)
    return `${daVenda('ALTO.NINGUEM')} ${daVenda('ALTO.TE_AVISA')}`;
  return !props.venda.vende && props.venda.soRecebe
    ? daVenda('ALTO.SO_RECEBE')
    : texto('EM_DIA.TEXTO');
};
// Ainda não chegou ninguém, e o post já vende.
const comecoDaVenda = () => ({
  frase: daVenda('ALTO.TUDO_PRONTO'),
  apoio: [
    daVenda('ALTO.QUANDO_COMENTAR', { nome: props.agente.quem }),
    props.avisos.avisaCompra && !props.avisoPronto && daVenda('ALTO.TE_AVISA'),
  ]
    .filter(Boolean)
    .join(' '),
});
const comecando = computed(
  () =>
    agenteDePe.value &&
    !faltaLer.value &&
    !devolvendo.value &&
    !numeros.value.length &&
    !props.data.to_see?.length &&
    !props.data.hidden?.length
);
const topo = computed(() => {
  if (pausado.value) return topoPausado();
  if (parada.value) return topoParado();
  if (direto.value) return topoDoDirect();
  if (primeira.value) return { frase: primeira.value.frase, apoio: '' };
  if (andamento.value)
    return {
      frase: andamento.value.frase,
      apoio: [andamento.value.apoio, texto('PODE_SAIR')]
        .filter(Boolean)
        .join(' '),
    };
  if (comecando.value && props.venda.vende) return comecoDaVenda();
  if (comecando.value)
    return { frase: texto('COMECO.TITULO'), apoio: texto('COMECO.TEXTO') };
  if (faltaLer.value && !agenteDePe.value)
    return {
      frase: t('META_ADS_COMMENTS_AI.BADGE_ON'),
      apoio: apoioEmDia(),
    };
  if (props.venda.vende && agenteDePe.value)
    return {
      frase: daVenda('ALTO.DE_TUDO', { nome: props.agente.Quem }),
      apoio: apoioEmDia(),
    };
  return {
    frase: texto(agenteDePe.value ? 'EM_DIA.TITULO' : 'EM_DIA.SEM_AGENTE'),
    apoio: apoioEmDia(),
  };
});
const emDia = computed(
  () => responde.value && !direto.value && !primeira.value && !andamento.value
);
// Com tudo em dia, uma pergunta e um botão: ser avisada ou começar a vender.
const convite = computed(() => {
  if (!emDia.value || comPedido.value) return null;
  if (props.venda.vende)
    return props.avisos.falta
      ? {
          texto: daVenda('AVISO.CONVITE'),
          botao: daVenda('AVISO.BOTAO'),
          tocar: () => emit('pedirAviso'),
        }
      : null;
  return props.canManage && props.venda.disponivel
    ? {
        texto: daVenda('CONVITE.TEXTO'),
        botao: daVenda('CONVITE.BOTAO'),
        tocar: () => emit('vender'),
      }
    : null;
});
const tocarNaPrimeira = linha => {
  if (linha.href) emit('naRede');
  else emit('fazer', linha);
};

// O que vem embaixo: a fila sem a primeira ou, com tudo em dia, o que ficou para trás há mais de 7 dias.
const outras = computed(() => {
  if (comPedido.value) return [];
  if (!emDia.value) return linhas.value.slice(primeira.value ? 1 : 0);
  const { antigos } = fila.value;
  if (!props.canManage || !antigos.length) return [];
  if (antigos.length > 1)
    return [
      {
        id: 'antigos',
        titulo: texto('COMENTARIOS_ANTIGOS'),
        botao: texto('VER'),
        outros: true,
      },
    ];
  return antigos.map(item => {
    const linha = vista({
      id: item.id,
      item,
      tipo: 'ANTIGO',
      acao: 'responder',
    });
    return { ...linha, quem: linha.nome };
  });
});
const vendoTodas = ref(false);
// Uma a mais não vira "Ver mais 1 pessoa": aparece logo.
const curtas = computed(() =>
  vendoTodas.value || outras.value.length <= 2
    ? outras.value
    : outras.value.slice(0, 1)
);
const escondidas = computed(() => outras.value.slice(curtas.value.length));
const verMais = computed(() =>
  contado(
    escondidas.value.some(linha => linha.itens)
      ? 'VER_MAIS'
      : 'VER_MAIS_PESSOAS',
    escondidas.value.length
  )
);
const tocar = linha => {
  if (linha.outros) emit('outros');
  else tocarNaPrimeira(linha);
};
const rodape = computed(() => {
  if (!primeira.value) return '';
  if (devolvendo.value) return contado('DEVOLVENDO', devolvendo.value);
  if (!andamento.value) return '';
  return `${andamento.value.frase}. ${andamento.value.apoio}`.trim();
});
const girando = computed(
  () =>
    (primeira.value?.acao === 'de-novo' && props.mandandoDeNovo) ||
    (primeira.value?.acao === 'deixar-com-o-agente' && props.busy)
);
</script>

<template>
  <div class="contents">
    <PedidoDeAviso
      v-if="!semTopo && comPedido"
      :nome="venda.nome"
      :avisos="avisos"
      :post="post"
      :nome-do-post="nomeDoPost"
      @pronto="chave => emit('avisoPronto', chave)"
    />
    <TopoDoCuidado
      v-else-if="!semTopo"
      :frase="topo.frase"
      :apoio="topo.apoio"
      :post="post"
      :nome="nomeDoPost"
      data-ia-topo
    >
      <template v-if="primeira || topo.botao" #default>
        <div
          v-if="primeira"
          data-ia-primeira
          :data-tipo="primeira.tipo"
          class="flex flex-col gap-4 rounded-2xl bg-white/[0.06] p-4 ring-1 ring-inset ring-white/15 sm:flex-row sm:items-center sm:p-6"
        >
          <p
            v-if="primeira.itens"
            class="m-0 min-w-0 flex-1 break-words text-lg leading-7 text-white/85"
          >
            {{ primeira.texto }}
          </p>
          <div v-else class="flex min-w-0 flex-1 flex-col gap-1">
            <p class="m-0 break-words text-base text-white/75">
              {{ primeira.nome }}
              <template v-if="primeira.quando">
                {{ PONTO }}
                <span class="whitespace-nowrap">{{ primeira.quando }}</span>
              </template>
            </p>
            <p
              class="m-0 line-clamp-4 break-words text-xl font-medium leading-7 text-white"
            >
              {{ primeira.fala }}
              <template v-if="primeira.telefone">
                <span class="hidden sm:inline">{{ ` ${PONTO} ` }}</span>
                <span
                  data-venda-telefone
                  class="block whitespace-nowrap sm:inline"
                >
                  {{ primeira.telefone }}
                </span>
              </template>
            </p>
            <p
              v-if="primeira.dica"
              data-ia-dica
              class="m-0 mt-1 break-words text-base leading-6 text-white/75"
            >
              {{ primeira.dica }}
            </p>
          </div>
          <BotaoDoTopo
            v-if="primeira.botao"
            data-ia-botao
            :texto="primeira.botao"
            :icone="primeira.icone"
            :href="primeira.href"
            :indo="girando"
            @click="!girando && tocarNaPrimeira(primeira)"
          />
          <BotaoDoTopo
            v-else
            data-ia-copiar-link
            :texto="LINK.texto"
            :icone="LINK.icone"
            @click="LINK.tocar"
          />
        </div>
        <div v-else class="flex flex-col items-center gap-3 sm:flex-row">
          <BotaoDoTopo
            data-ia-botao
            :texto="topo.botao.texto"
            :icone="topo.botao.icone"
            :indo="topo.botao.indo"
            @click="!topo.botao.indo && topo.botao.tocar()"
          />
          <button
            v-if="topo.link"
            type="button"
            data-venda-tirar
            class="min-h-11 border-0 bg-transparent px-2 text-base font-medium text-white/85 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-white"
            @click="topo.link.tocar()"
          >
            {{ topo.link.texto }}
          </button>
        </div>
      </template>
    </TopoDoCuidado>

    <section
      v-if="!semTopo && outras.length"
      data-ia-outras
      :aria-label="texto(canManage ? 'OUTRAS' : 'OUTRAS_SO_VE')"
    >
      <ListaDaFila :linhas="curtas" @tocar="tocar">
        <button
          v-if="escondidas.length"
          type="button"
          data-ia-ver-mais
          class="flex min-h-14 w-full items-center justify-between gap-4 rounded-none border-0 bg-transparent px-0 text-start text-base font-medium text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="vendoTodas = true"
        >
          {{ verMais }}
          <span class="i-lucide-chevron-down size-5" aria-hidden="true" />
        </button>
      </ListaDaFila>
    </section>

    <p
      v-if="!semTopo && rodape"
      role="status"
      data-ia-andamento
      class="m-0 flex items-start gap-2 px-4 text-base leading-6 text-n-slate-11 md:px-6"
    >
      <span class="i-lucide-clock mt-1 size-4 shrink-0" aria-hidden="true" />
      {{ rodape }}
    </p>

    <ConviteDaVenda
      v-if="!semTopo && convite"
      data-venda-convite
      :texto="convite.texto"
      :botao="convite.botao"
      @tocar="convite.tocar()"
    />

    <section
      v-if="numeros.length && !comPedido"
      data-ia-numeros
      :aria-label="texto('RESULTADO')"
      class="grid gap-3 rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak md:p-6"
      :class="COLUNAS[numeros.length]"
    >
      <component
        :is="abre ? 'button' : 'div'"
        v-for="{ chave, valor, nome, abre } in numeros"
        :key="chave"
        :type="abre ? 'button' : undefined"
        :data-ia-numero="chave"
        class="flex min-w-0 flex-col items-start justify-start rounded-lg border-0 bg-transparent p-0 text-start focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="abre && emit('quiseram')"
      >
        <span
          class="flex items-center gap-2 text-2xl font-bold leading-8 tracking-tight tabular-nums"
          :class="abre ? 'text-n-blue-11' : 'text-n-slate-12'"
        >
          {{ format(valor) }}
          <span
            v-if="abre"
            class="i-lucide-chevron-right size-5"
            aria-hidden="true"
          />
        </span>
        <span
          class="text-sm leading-5"
          :class="abre ? 'text-n-blue-11' : 'text-n-slate-11'"
        >
          {{ nome }}
        </span>
      </component>
    </section>

    <button
      v-if="canManage && !comPedido"
      type="button"
      data-ia-ajustes
      class="flex min-h-14 w-full items-center gap-4 rounded-2xl border-0 bg-n-solid-1 px-4 text-start text-base font-medium text-n-slate-12 ring-1 ring-inset ring-n-weak transition hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 md:px-6"
      @click="emit('ajustes')"
    >
      <span
        class="i-lucide-settings-2 size-5 text-n-slate-11"
        aria-hidden="true"
      />
      <span class="flex-1">
        {{ texto(noAnuncio ? 'AJUSTES_ANUNCIO' : 'AJUSTES_POST') }}
      </span>
      <span
        class="i-lucide-chevron-right size-5 text-n-slate-11"
        aria-hidden="true"
      />
    </button>
  </div>
</template>
