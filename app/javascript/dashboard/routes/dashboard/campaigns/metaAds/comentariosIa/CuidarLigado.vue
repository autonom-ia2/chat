<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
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

// Cuidar dos comentários ligado (#4059): uma fila só. No alto, a primeira pessoa que espera (ou o grupo que um toque resolve), com um
// botão; embaixo, as outras; por fim, os números. Ninguém esperando, o alto diz isso em uma frase. Pausado ou sem quem responda, o alto
// traz o botão que resolve, e a fila fica embaixo. Sem `canManage`, a tela mostra quem espera e o link para mandar a quem resolve.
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
});
const emit = defineEmits([
  'fazer',
  'naRede',
  'voltarACuidar',
  'escolher',
  'abrirAgente',
  'outros',
  'ajustes',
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

const noPrivado = computed(() => props.data.modes?.includes(NO_PRIVADO));
const noComentario = computed(() => props.data.modes?.includes(NO_COMENTARIO));
const pausado = computed(() => props.data.care === 'paused');
const parada = computed(() => redeParada(props.data));
const responde = computed(() => !pausado.value && !parada.value);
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
const vista = linha => {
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
const primeira = computed(() => (responde.value ? linhas.value[0] : null));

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
  const privados = seguidor ? doCaminho : doPrivado;
  const lista = [
    ...(noPrivado.value ? privados : []),
    ...(noComentario.value && !(noPrivado.value && (seguidor || !publicas))
      ? [['RESPONDIDOS', publicas]]
      : []),
  ].map(([chave, valor]) => ({ chave, valor: Number(valor) || 0 }));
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
const topoPausado = () => ({
  frase: texto(props.canManage ? 'PAUSADO.TITULO' : 'PAUSADO.TITULO_SO_VE'),
  apoio: apoioPausado(),
  botao: props.canManage
    ? {
        texto: texto('PAUSADO.BOTAO'),
        icone: 'i-lucide-play',
        indo: props.busy,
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
  if (faltaLer.value) return '';
  return texto(
    noPrivado.value && props.data.delivery === SO_SEGUIDOR
      ? 'EM_DIA.SEGUIDOR'
      : 'EM_DIA.TEXTO'
  );
};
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
  if (primeira.value) return { frase: primeira.value.frase, apoio: '' };
  if (andamento.value)
    return {
      frase: andamento.value.frase,
      apoio: [andamento.value.apoio, texto('PODE_SAIR')]
        .filter(Boolean)
        .join(' '),
    };
  if (comecando.value)
    return { frase: texto('COMECO.TITULO'), apoio: texto('COMECO.TEXTO') };
  if (faltaLer.value && !agenteDePe.value)
    return {
      frase: t('META_ADS_COMMENTS_AI.SCREEN.TITLE'),
      apoio: apoioEmDia(),
    };
  return {
    frase: texto(agenteDePe.value ? 'EM_DIA.TITULO' : 'EM_DIA.SEM_AGENTE'),
    apoio: apoioEmDia(),
  };
});
const emDia = computed(
  () => responde.value && !primeira.value && !andamento.value
);
const tocarNaPrimeira = linha => {
  if (linha.href) emit('naRede');
  else emit('fazer', linha);
};

// O que vem embaixo: a fila sem a primeira ou, com tudo em dia, o que ficou para trás há mais de 7 dias.
const outras = computed(() => {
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
    <TopoDoCuidado
      v-if="!semTopo"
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
        <BotaoDoTopo
          v-else
          data-ia-botao
          :texto="topo.botao.texto"
          :icone="topo.botao.icone"
          :indo="topo.botao.indo"
          @click="!topo.botao.indo && topo.botao.tocar()"
        />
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

    <section
      v-if="numeros.length"
      data-ia-numeros
      :aria-label="texto('RESULTADO')"
      class="grid gap-3 rounded-2xl bg-n-solid-1 p-4 ring-1 ring-inset ring-n-weak md:p-6"
      :class="COLUNAS[numeros.length]"
    >
      <div
        v-for="{ chave, valor } in numeros"
        :key="chave"
        class="flex min-w-0 flex-col"
      >
        <span
          class="text-2xl font-bold leading-8 tracking-tight text-n-slate-12 tabular-nums"
        >
          {{ format(valor) }}
        </span>
        <span class="text-sm leading-5 text-n-slate-11">
          {{ contado(`NUMEROS.${chave}`, valor) }}
        </span>
      </div>
    </section>

    <button
      v-if="canManage"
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
