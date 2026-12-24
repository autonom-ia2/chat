<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { intlLocale, relativeTime } from '../metaAdsHelpers';
import ListaDaFila from './ListaDaFila.vue';
import TopoDoCuidado from './TopoDoCuidado.vue';
import { montarFila } from './filaDoCuidado';
import { NO_COMENTARIO, NO_PRIVADO, NOMES } from './quemResponde';
import { SITES } from './redes';
import { AVISOS } from './venda/useAvisosDaVenda';

// Os ajustes de um post ou anúncio cuidado (#4059): cada linha diz como está hoje e abre só aquilo. "Outros comentários" guarda o que
// não precisa da dona agora: o que passou de 7 dias, o que não pedia resposta e o que o agente escondeu.
const props = defineProps({
  data: { type: Object, required: true },
  post: { type: Object, default: null },
  nomeDoPost: { type: String, default: '' },
  agente: { type: Object, required: true },
  nomesDe: { type: Function, required: true },
  noAnuncio: { type: Boolean, default: false },
  respondeAqui: { type: Function, default: () => true },
  linkDoPost: { type: String, default: '' },
  // "Outros comentários" aberto.
  outros: { type: Boolean, default: false },
  // #4010: o useVendaNoPost e o useAvisosDaVenda, já abertos (reactive). Sem a venda na conta, as linhas são as de sempre.
  venda: { type: Object, default: () => ({}) },
  avisos: { type: Object, default: () => ({}) },
  busy: { type: Boolean, default: false },
});
const emit = defineEmits([
  'mudar',
  'pausar',
  'voltarACuidar',
  'outros',
  'fazer',
  'naRede',
  'mostrar',
  'vender',
  'avisos',
]);

const KEY = 'META_ADS_COMMENTS_AI.AJUSTES_DO_CUIDADO';
const { locale, t } = useI18n();
const texto = (chave, extra = {}) =>
  t(`${KEY}.${chave}`, { ...props.agente, ...extra });
const contado = (chave, count) =>
  t(
    `${KEY}.${chave}`,
    {
      count: new Intl.NumberFormat(intlLocale(locale.value)).format(count),
      ...props.agente,
    },
    count
  );
const noComentario = computed(() => props.data.modes?.includes(NO_COMENTARIO));
const noPrivado = computed(() => props.data.modes?.includes(NO_PRIVADO));
const pausado = computed(() => props.data.care === 'paused');
const PONTO = '·';
const quemResponde = computed(() => {
  const nomes = [
    ...new Set(
      (props.data.responders || [])
        .map(rede => rede.agente?.name)
        .filter(Boolean)
    ),
  ];
  if (!nomes.length) return texto('QUEM.NINGUEM');
  let onde = noPrivado.value ? 'PRIVADO' : 'COMENTARIO';
  if (noComentario.value && noPrivado.value) onde = 'DOIS';
  return texto(`QUEM.${onde}`, {
    nomes: new Intl.ListFormat(intlLocale(locale.value)).format(nomes),
  });
});
const comVenda = computed(() =>
  Boolean(props.venda.vende || props.venda.disponivel)
);
const linhaDaMensagem = computed(
  () =>
    noPrivado.value && {
      chave: 'mensagem',
      icone: 'i-lucide-message-circle',
      nome: texto('MATERIAL'),
      valor: props.data.message,
    }
);
const linhaDeQuem = computed(() => ({
  chave: 'quem',
  icone: 'i-lucide-bot',
  nome: texto('QUEM.TITULO'),
  valor: quemResponde.value,
}));
const linhas = computed(() =>
  [linhaDaMensagem.value, linhaDeQuem.value].filter(Boolean)
);
// Vender na conversa (#4010): o que quem comenta recebe, e o que a dona recebe.
const daVenda = (chave, extra = {}) =>
  t(`META_ADS_COMMENTS_AI.VENDA.AJUSTES.${chave}`, {
    nome: props.venda.nome,
    ...extra,
  });
const comoAvisa = computed(() => {
  const { ligados, temOnde, avisos } = props.avisos;
  if (!ligados.length) return daVenda('DESLIGADOS');
  if (!temOnde) return daVenda('ESCOLHER');
  const quantos =
    ligados.length === AVISOS.length
      ? daVenda('TODOS')
      : t(
          'META_ADS_COMMENTS_AI.VENDA.AJUSTES.DE_TRES',
          { count: ligados.length },
          ligados.length
        );
  return avisos.phone
    ? `${quantos} ${PONTO} ${telefoneNoTexto(avisos.phone)}`
    : quantos;
});
const fila = computed(() => montarFila(props.data));
const doComentario = (item, acao) => ({
  id: item.id,
  item,
  acao,
  quem: props.nomesDe(item).Nome,
  quando: relativeTime(item.created_time, locale.value, 'short'),
  fala: `“${item.text}”`,
});
const paraResponder = item => {
  const fora = !item.direct_open && !props.respondeAqui(item);
  return {
    ...doComentario(item, 'responder'),
    botao: fora
      ? t('META_ADS_COMMENTS_AI.FILA.BOTAO.NA_REDE', {
          rede: NOMES[item.network],
        })
      : t('META_ADS_COMMENTS_AI.FILA.BOTAO.RESPONDER'),
    href: fora ? props.linkDoPost || SITES[item.network] : '',
  };
};
const grupos = computed(() =>
  [
    {
      id: 'antigos',
      titulo: texto('OUTROS.ANTIGOS'),
      linhas: fila.value.antigos.map(paraResponder),
    },
    {
      id: 'nao-pediam',
      titulo: texto('OUTROS.NAO_PEDIAM'),
      linhas: fila.value.naoPediam.map(paraResponder),
    },
    {
      id: 'escondidos',
      titulo: texto('OUTROS.ESCONDIDOS'),
      separada: true,
      linhas: fila.value.escondidos.map(item => ({
        ...doComentario(item, 'mostrar'),
        botao: props.respondeAqui(item)
          ? texto(props.noAnuncio ? 'OUTROS.MOSTRAR_ANUNCIO' : 'OUTROS.MOSTRAR')
          : '',
      })),
    },
  ].filter(grupo => grupo.linhas.length)
);
const situacaoDosOutros = computed(() =>
  fila.value.antigos.length
    ? contado('OUTROS.QUANTOS', fila.value.antigos.length)
    : texto('OUTROS.NENHUM')
);
// Com a venda, os ajustes vêm em grupos, e "Outros comentários" só quando há algum: assim "Pausar" cabe na primeira tela.
const gruposDaVenda = computed(() => {
  if (!comVenda.value) return [];
  const mudar = chave => () => emit('mudar', chave);
  return [
    {
      id: 'quem-comenta',
      titulo: daVenda('QUEM_COMENTA'),
      nota: props.venda.vende ? daVenda('NOTA') : '',
      linhas: [
        linhaDaMensagem.value && {
          ...linhaDaMensagem.value,
          tocar: mudar('mensagem'),
        },
        {
          chave: 'vende',
          icone: 'i-lucide-shopping-bag',
          nome: daVenda('VENDE'),
          valor: props.venda.vende
            ? props.venda.sale.sells_text
            : daVenda('NADA'),
          tocar: () => emit('vender'),
        },
      ].filter(Boolean),
    },
    props.venda.vende &&
      props.avisos.avisos && {
        id: 'voce',
        titulo: daVenda('VOCE'),
        linhas: [
          {
            chave: 'avisos',
            icone: 'i-lucide-bell-ring',
            nome: daVenda('AVISA'),
            valor: comoAvisa.value,
            tocar: () => emit('avisos'),
          },
        ],
      },
    {
      id: 'quem-responde',
      linhas: [
        { ...linhaDeQuem.value, tocar: mudar('quem') },
        props.data.status === 'ready' &&
          grupos.value.length && {
            chave: 'outros',
            icone: 'i-lucide-messages-square',
            nome: texto('OUTROS.TITULO'),
            valor: situacaoDosOutros.value,
            tocar: () => emit('outros'),
          },
      ].filter(Boolean),
    },
  ].filter(Boolean);
});
const tocar = linha => {
  if (linha.acao === 'mostrar') emit('mostrar', linha.item);
  else if (linha.href) emit('naRede');
  else emit('fazer', linha);
};
const mudarOEstado = () => {
  if (props.busy) return;
  if (pausado.value) emit('voltarACuidar');
  else emit('pausar');
};
const tituloDePausar = computed(() => {
  if (pausado.value) return texto('VOLTAR.TITULO');
  if (!comVenda.value) return texto('PAUSAR.TITULO');
  return daVenda(props.noAnuncio ? 'PAUSAR_ANUNCIO' : 'PAUSAR');
});
const textoDePausar = computed(() => {
  if (pausado.value) return texto('VOLTAR.TEXTO');
  if (!comVenda.value)
    return texto(props.noAnuncio ? 'PAUSAR.ANUNCIO' : 'PAUSAR.POST');
  return daVenda(props.noAnuncio ? 'NO_AR_ANUNCIO' : 'NO_AR');
});
const LINHA =
  'flex min-h-16 w-full items-center gap-4 border-0 px-4 py-3 text-start focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 md:px-6';
const CARTAO = `${LINHA} rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak transition hover:bg-n-alpha-1`;
</script>

<template>
  <div class="contents">
    <TopoDoCuidado
      :frase="
        outros
          ? texto('OUTROS.TITULO')
          : $t(
              `META_ADS_COMMENTS_AI.FILA.${noAnuncio ? 'AJUSTES_ANUNCIO' : 'AJUSTES_POST'}`
            )
      "
      :apoio="outros && !grupos.length ? texto('OUTROS.NENHUM') : ''"
      :post="post"
      :nome="nomeDoPost"
      data-ia-topo
    />
    <template v-if="outros">
      <section
        v-for="grupo in grupos"
        :key="grupo.id"
        :aria-labelledby="`outros-${grupo.id}`"
        :data-ia-outros="grupo.id"
        class="mt-2 flex flex-col gap-2"
      >
        <h2
          :id="`outros-${grupo.id}`"
          class="m-0 px-4 text-base font-semibold leading-6 text-n-slate-12 md:px-6"
        >
          {{ grupo.titulo }}
        </h2>
        <ListaDaFila
          :linhas="grupo.linhas"
          :acao-separada="Boolean(grupo.separada)"
          @tocar="tocar"
        />
      </section>
    </template>
    <template v-else>
      <section
        v-for="grupo in gruposDaVenda"
        :key="grupo.id"
        :aria-labelledby="grupo.titulo ? `ajustes-${grupo.id}` : undefined"
        class="mt-2 flex flex-col gap-2"
      >
        <h2
          v-if="grupo.titulo"
          :id="`ajustes-${grupo.id}`"
          class="m-0 px-4 text-base font-semibold leading-6 text-n-slate-12 md:px-6"
        >
          {{ grupo.titulo }}
        </h2>
        <div
          class="flex flex-col divide-x-0 divide-y divide-solid divide-n-weak rounded-2xl bg-n-solid-1 px-4 ring-1 ring-inset ring-n-weak md:px-6"
        >
          <button
            v-for="linha in grupo.linhas"
            :key="linha.chave"
            type="button"
            :data-ia-ajuste="linha.chave"
            class="flex min-h-16 w-full items-center gap-4 rounded-none border-0 bg-transparent px-0 py-3 text-start focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="linha.tocar"
          >
            <span
              class="size-5 shrink-0 text-n-slate-11"
              :class="linha.icone"
              aria-hidden="true"
            />
            <span
              class="flex min-w-0 flex-1 flex-col gap-1 md:flex-row md:items-center md:justify-between md:gap-4"
            >
              <span
                class="shrink-0 text-base font-medium leading-6 text-n-slate-12"
              >
                {{ linha.nome }}
              </span>
              <span class="truncate text-base leading-6 text-n-slate-11">
                {{ linha.valor }}
              </span>
            </span>
            <span
              class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-11"
              aria-hidden="true"
            />
          </button>
        </div>
        <p
          v-if="grupo.nota"
          class="m-0 px-4 text-base leading-6 text-n-slate-11 md:px-6"
        >
          {{ grupo.nota }}
        </p>
      </section>
      <div
        v-if="!comVenda"
        class="flex flex-col divide-x-0 divide-y divide-solid divide-n-weak overflow-hidden rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
      >
        <button
          v-for="linha in linhas"
          :key="linha.chave"
          type="button"
          :data-ia-ajuste="linha.chave"
          class="rounded-none bg-transparent hover:bg-n-alpha-1"
          :class="LINHA"
          @click="emit('mudar', linha.chave)"
        >
          <span
            class="size-5 shrink-0 text-n-slate-11"
            :class="linha.icone"
            aria-hidden="true"
          />
          <span class="flex min-w-0 flex-1 flex-col gap-1">
            <span class="text-base font-medium leading-6 text-n-slate-12">
              {{ linha.nome }}
            </span>
            <span class="truncate text-base leading-6 text-n-slate-11">
              {{ linha.valor }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
        </button>
      </div>
      <button
        v-if="data.status === 'ready' && !comVenda"
        type="button"
        data-ia-ajuste="outros"
        :class="CARTAO"
        @click="emit('outros')"
      >
        <span
          class="i-lucide-messages-square size-5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
        <span class="flex min-w-0 flex-1 flex-col gap-1">
          <span class="text-base font-medium leading-6 text-n-slate-12">
            {{ texto('OUTROS.TITULO') }}
          </span>
          <span class="text-base leading-6 text-n-slate-11">
            {{ situacaoDosOutros }}
          </span>
        </span>
        <span
          class="i-lucide-chevron-right size-5 shrink-0 text-n-slate-11"
          aria-hidden="true"
        />
      </button>
      <button
        type="button"
        data-ia-ajuste="pausar"
        :aria-busy="busy ? 'true' : undefined"
        :class="CARTAO"
        @click="mudarOEstado"
      >
        <span
          class="size-5 shrink-0 text-n-slate-11"
          :class="pausado ? 'i-lucide-play' : 'i-lucide-pause'"
          aria-hidden="true"
        />
        <span class="flex min-w-0 flex-1 flex-col gap-1">
          <span class="text-base font-medium leading-6 text-n-slate-12">
            {{ tituloDePausar }}
          </span>
          <span class="text-base leading-6 text-n-slate-11">
            {{ textoDePausar }}
          </span>
        </span>
      </button>
    </template>
  </div>
</template>
