<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import AgenteMenuMais from '../AgenteMenuMais.vue';
import AgenteBotao from '../AgenteBotao.vue';
import ArquivoOriginal from './ArquivoOriginal.vue';
import { ehSite, estadoDaFonte, nomeDaFonte } from '../../utils/pagina';
import { ehFotoDaBase } from '../../utils/estadoDoMaterial';
import {
  ACAO,
  COBRANCA_DA_OPENAI,
  ROTULO_DA_ACAO,
  TENTANDO_DE_NOVO,
  avisoDaFonte,
  horaDaNovaLeitura,
  problemaDaFonte,
  tentandoDeNovo,
} from '../../utils/motivoDaFonte';
import { useFusoDaConta } from '../../composables/useFusoDaConta';
import { usePodeColocarCredito } from '../../composables/usePodeColocarCredito';

// #1181 PR3 (protótipo srcRow, T09) — um arquivo ou site do agente: o nome e o estado em palavras
// (Lendo…, Pronto, Não consegui ler), sem nota, confiança nem percentual. Quem gerencia tem o "⋯"
// (Ler de novo, só para site; Tirar) e, no que não deu para ler, "Mandar outro".
// #1503 — a caixa da base na criação reaproveita a linha: o estado vem pronto (`estado`, do material
// da conversa), sem "Ler de novo" (`podeReler`), com o texto do problema dela (`problema`) e a
// confirmação de tirar no slot, dentro da própria linha. Lá o nome quebra em até duas linhas
// (`nomeEmDuasLinhas`): a coluna da criação é estreita; na gaveta da página ele continua numa linha.
const props = defineProps({
  fonte: { type: Object, required: true },
  nomeAgente: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  // #3579 — material que nós cuidamos (o oficial do contratado): o aviso diz quem cuida, sem pedir arquivo.
  mantido: { type: Boolean, default: false },
  // The agent drawer uses the agent endpoint; post material belongs to a different API.
  mostrarOriginal: { type: Boolean, default: false },
  // #1369 — "Ler de novo" pedido e o site ainda não voltou da leitura: mostra "Lendo…".
  relendo: { type: Boolean, default: false },
  // Estado já decidido por quem usa ('lendo' | 'pronto' | 'falha'); vazio = lido da fonte.
  // #1426 — na Fase 2 a gaveta manda o estado real (utils/estadoDoMaterial): também 'revisando' (lido, mas a revisão
  // não terminou: ainda não é Pronto) e 'atencao' ("Precisa de você": a revisão não aprovou e o agente não o usa).
  estado: { type: String, default: '' },
  podeReler: { type: Boolean, default: true },
  // Texto no lugar de "{nome} ainda não usa este…" (ex.: arquivo grande demais).
  problema: { type: String, default: '' },
  nomeEmDuasLinhas: { type: Boolean, default: false },
  // #1426 — arquivo ou foto parado em "Lendo…" ou "Revisando…" além do teto da releitura (o worker caiu): libera
  // "Ler de novo".
  relerParado: { type: Boolean, default: false },
  // #3532 — onde quem usa sabe levar à conversa ("Contar na conversa": o campo da conversa na criação, "Mudar {nome}" na
  // página) e ao campo do site preenchido ("Corrigir o endereço"). Sem eles, o caminho é o arquivo.
  podeContar: { type: Boolean, default: false },
  podeCorrigirEndereco: { type: Boolean, default: false },
});

const emit = defineEmits([
  'lerDeNovo',
  'tirar',
  'mandarOutro',
  'contar',
  'corrigirEndereco',
  // O aviso do "Pronto" (fala pouco de preço…): mandar um arquivo A MAIS, sem tirar o material bom.
  'mandarNovo',
]);

const { t, locale } = useI18n();
const fuso = useFusoDaConta();
const podeColocarCredito = usePodeColocarCredito();

const estado = computed(() => {
  if (props.relendo) return 'lendo';
  return props.estado || estadoDaFonte(props.fonte);
});
const site = computed(() => ehSite(props.fonte));
const foto = computed(() => ehFotoDaBase(props.fonte));
const icone = computed(() => {
  if (site.value) return 'i-lucide-globe';
  return foto.value ? 'i-lucide-image' : 'i-lucide-file-text';
});
// #1427 — PDF escaneado sendo lido por OCR: "Lendo a página X de N…" (N = as páginas que vão ser lidas). O servidor só
// manda o progresso enquanto lê, e só na Fase 2; o PDF com texto selecionável fica com "Lendo…". Parado além do teto da
// releitura (o worker caiu), vale "Lendo…" com "Ler de novo": a página anotada já não diz nada.
const progresso = computed(() => {
  const { pagina, total } = props.fonte.metadata?.progresso || {};
  const lendo =
    estado.value === 'lendo' && !props.relendo && !props.relerParado;
  return lendo && pagina && total ? { pagina, total } : null;
});
const girando = computed(() => ['lendo', 'revisando'].includes(estado.value));
const amarelo = computed(() => ['falha', 'atencao'].includes(estado.value));
const ICONE_DO_ESTADO = {
  pronto: 'i-lucide-check',
  atencao: 'i-lucide-hand',
  falha: 'i-lucide-triangle-alert',
};
const nome = computed(() => nomeDaFonte(props.fonte));

// #3532 — o motivo que o servidor manda (Material::Motivo) diz o que houve e o passo, com as ações que existem aqui.
// Sem motivo conhecido (material de antes, problema da própria criação), fica o texto de antes.
const motivo = computed(() =>
  amarelo.value
    ? problemaDaFonte(props.fonte, {
        podeContar: props.podeContar,
        podeCorrigirEndereco: props.podeCorrigirEndereco,
        podeReler: props.podeReler,
        podeColocarCredito: podeColocarCredito.value,
      })
    : null
);
const aviso = computed(() =>
  estado.value === 'pronto'
    ? avisoDaFonte(props.fonte, {
        podeContar: props.podeContar,
        mantido: props.mantido,
      })
    : null
);
const idioma = computed(() => String(locale.value).replace('_', '-'));
const textoDoMotivo = computed(() =>
  t(motivo.value.texto, {
    nome: props.nomeAgente,
    hora: horaDaNovaLeitura(props.fonte, {
      fuso: fuso.value,
      idioma: idioma.value,
    }),
  })
);
const textoDoAviso = computed(() =>
  t(aviso.value.texto, {
    nome: props.nomeAgente,
    itens: new Intl.ListFormat(idioma.value, { type: 'conjunction' }).format(
      aviso.value.itens.map(item => t(item))
    ),
  })
);
// O endereço que não existe aparece inteiro: é nele que a pessoa acha o erro.
const nomeInteiro = computed(
  () => props.nomeEmDuasLinhas || props.fonte.motivo === 'site_nao_existe'
);
const AO_AGIR = {
  [ACAO.CONTAR]: () => emit('contar', props.fonte),
  [ACAO.ARQUIVO]: () => emit('mandarOutro', props.fonte),
  [ACAO.FOTO]: () => emit('mandarOutro', props.fonte),
  [ACAO.ENDERECO]: () => emit('corrigirEndereco', props.fonte),
  [ACAO.LER]: () => emit('lerDeNovo', props.fonte),
  [ACAO.CREDITO]: () =>
    window.open(COBRANCA_DA_OPENAI, '_blank', 'noopener,noreferrer'),
};
const agir = acao => AO_AGIR[acao]();
const agirNoAviso = acao => {
  if (acao === ACAO.CONTAR) emit('contar', props.fonte);
  else emit('mandarNovo');
};
// #1426 — o que aparece embaixo da linha amarela: o motivo da revisão (curto e em linguagem simples, escrito pelo
// Revisor) ou, sem ele, o texto padrão; o cartão "um problema por vez" vem no PR 2.
const textoDoProblema = computed(() => {
  if (estado.value === 'atencao') {
    return (
      props.fonte.review?.reason ||
      t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO_TEXTO', { nome: props.nomeAgente })
    );
  }
  return (
    props.problema ||
    t('AGENTS.JORNADA.PAGINA.SABE.FALHA_TEXTO', { nome: props.nomeAgente })
  );
});

const itens = computed(() => [
  ...((site.value && props.podeReler) || props.relerParado
    ? [{ chave: 'ler', texto: t('AGENTS.JORNADA.PAGINA.SABE.LER_DE_NOVO') }]
    : []),
  {
    chave: 'tirar',
    texto: t('AGENTS.JORNADA.PAGINA.SABE.TIRAR'),
    perigo: true,
  },
]);

const escolher = chave => {
  if (chave === 'ler') emit('lerDeNovo', props.fonte);
  else emit('tirar', props.fonte);
};
</script>

<template>
  <li
    data-fonte
    :data-estado="estado"
    class="flex flex-col gap-2 p-3 rounded-xl ring-1 ring-inset"
    :class="
      amarelo ? 'bg-n-amber-2 ring-n-amber-6' : 'bg-n-solid-1 ring-n-weak'
    "
  >
    <div class="flex items-center gap-3">
      <span
        aria-hidden="true"
        class="grid rounded-lg place-items-center size-10 shrink-0 bg-n-slate-3 text-n-slate-11"
      >
        <span :class="icone" class="size-5" />
      </span>
      <span class="flex flex-col min-w-0 grow">
        <span
          class="text-sm font-medium text-n-slate-12"
          :class="
            nomeInteiro ? 'line-clamp-2 [overflow-wrap:anywhere]' : 'truncate'
          "
          :title="nome"
        >
          {{ nome }}
        </span>
        <!-- #1369 — o estado é anunciado quando muda (Lendo…, Pronto); o aria-busy fica no "⋯", fora
             da região viva, para não segurar o anúncio. -->
        <span
          v-if="!motivo"
          data-estado-texto
          role="status"
          aria-live="polite"
          class="inline-flex items-center gap-1 text-xs"
          :class="{
            'text-n-slate-11': girando,
            'text-n-teal-11': estado === 'pronto',
            'text-n-amber-11': amarelo,
          }"
        >
          <span
            v-if="girando"
            aria-hidden="true"
            class="border-2 rounded-full size-3.5 border-n-slate-7 border-t-n-blue-11 motion-safe:animate-spin"
          />
          <span
            v-else
            aria-hidden="true"
            class="size-3.5"
            :class="ICONE_DO_ESTADO[estado]"
          />
          <template v-if="progresso">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.LENDO_PAGINA', progresso) }}
          </template>
          <template v-else-if="estado === 'lendo' && tentandoDeNovo(fonte)">
            {{ t(TENTANDO_DE_NOVO) }}
          </template>
          <template v-else-if="estado === 'lendo'">
            {{
              foto
                ? t('AGENTS.JORNADA.PAGINA.SABE.LENDO_FOTO')
                : t('AGENTS.JORNADA.PAGINA.SABE.LENDO')
            }}
          </template>
          <template v-else-if="estado === 'revisando'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.REVISANDO') }}
          </template>
          <template v-else-if="estado === 'atencao'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.ATENCAO') }}
          </template>
          <template v-else-if="estado === 'pronto'">
            {{ t('AGENTS.JORNADA.PAGINA.SABE.PRONTO') }}
          </template>
          <template v-else>
            {{
              site
                ? t('AGENTS.JORNADA.PAGINA.SABE.FALHA_SITE')
                : t('AGENTS.JORNADA.PAGINA.SABE.FALHA_ARQUIVO')
            }}
          </template>
        </span>
      </span>
      <ArquivoOriginal
        v-if="mostrarOriginal && fonte.file_attached"
        :fonte="fonte"
      />
      <AgenteMenuMais
        v-if="podeGerenciar"
        :rotulo="t('AGENTS.JORNADA.PAGINA.SABE.MAIS_DE', { nome })"
        :itens="itens"
        :aria-busy="relendo ? 'true' : undefined"
        @escolher="escolher"
      />
    </div>
    <div v-if="motivo" class="flex flex-col items-start gap-1">
      <p
        data-estado-texto
        role="status"
        aria-live="polite"
        class="flex items-start gap-2 m-0 text-sm font-semibold text-n-slate-12"
      >
        <span
          aria-hidden="true"
          class="size-4 shrink-0 mt-0.5 text-n-amber-11"
          :class="
            motivo.agendado ? 'i-lucide-clock' : 'i-lucide-triangle-alert'
          "
        />
        {{ t(motivo.titulo) }}
      </p>
      <p data-problema class="m-0 text-sm text-n-slate-12 ps-6">
        {{ textoDoMotivo }}
      </p>
      <div
        v-if="podeGerenciar && motivo.acoes.length"
        class="flex flex-wrap items-center mt-1 gap-x-4 gap-y-1 ps-6"
      >
        <AgenteBotao
          v-for="(acao, posicao) in motivo.acoes"
          :key="acao"
          :data-acao="acao"
          :variante="
            posicao === 0 && !motivo.agendado ? 'contorno' : 'fantasma'
          "
          :icone="acao === 'ler' ? 'i-lucide-rotate-cw' : ''"
          @click="agir(acao)"
        >
          {{ t(ROTULO_DA_ACAO[acao]) }}
        </AgenteBotao>
      </div>
    </div>
    <div v-else-if="amarelo" class="flex flex-col items-start gap-2">
      <p data-problema class="m-0 text-sm text-n-slate-12">
        {{ textoDoProblema }}
      </p>
      <AgenteBotao
        v-if="podeGerenciar"
        data-mandar-outro
        variante="contorno"
        @click="emit('mandarOutro', fonte)"
      >
        {{ t('AGENTS.JORNADA.PAGINA.SABE.MANDAR_OUTRO') }}
      </AgenteBotao>
    </div>
    <div
      v-else-if="aviso"
      data-aviso
      class="flex flex-col items-start gap-1 px-3 py-2 rounded-lg bg-n-amber-2"
    >
      <p class="flex gap-2 m-0 text-sm text-n-slate-12">
        <span
          aria-hidden="true"
          class="i-lucide-lightbulb size-4 shrink-0 mt-0.5 text-n-amber-11"
        />
        {{ textoDoAviso }}
      </p>
      <AgenteBotao
        v-if="podeGerenciar && aviso.acao"
        class="ms-4"
        variante="fantasma"
        :data-acao="aviso.acao"
        @click="agirNoAviso(aviso.acao)"
      >
        {{ t(ROTULO_DA_ACAO[aviso.acao]) }}
      </AgenteBotao>
    </div>
    <slot />
  </li>
</template>
