<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { nomeSemExtensao } from '../../utils/nomeDoArquivo';
import { MAX_FONTES, tetoEmMb } from '../../utils/pagina';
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

// #1181 PR2 (protótipo materialMsg) — um arquivo ou foto mandado na conversa da criação, com o
// estado em palavras: lendo, pronto, na fila (antes do rascunho existir), atenção (não deu para
// ler: mandar outro ou tirar) e grande demais (passa de 25 MB). #1503 — também o site mandado pela
// caixa da base (ícone de globo, endereço inteiro; "Mandar outro" é só para arquivo) e o arquivo que
// não sobe porque a base já tem o máximo de arquivos e sites (`limite`).
// #3532 — com o material do servidor (`fonte`), o balão diz o mesmo que a caixa da base: o motivo e o passo quando não
// deu para ler, "Tentando de novo" quando o servidor relê sozinho, e o que faltou num material fraco que entrou.
const props = defineProps({
  material: { type: Object, required: true },
  estado: { type: String, required: true },
  fonte: { type: Object, default: null },
  nomeAgente: { type: String, default: '' },
});

// `contar`: o campo da conversa, logo abaixo.
const emit = defineEmits(['mandarOutro', 'tirar', 'contar']);

const { t, locale } = useI18n();
const fuso = useFusoDaConta();
const podeColocarCredito = usePodeColocarCredito();
const NS = 'AGENTS.JORNADA.CRIAR.MATERIAL';

const site = computed(() => props.material.tipo === 'site');
const nomeVisivel = computed(() =>
  site.value ? props.material.nome : nomeSemExtensao(props.material.nome)
);

const problema = computed(() =>
  ['atencao', 'grande', 'limite'].includes(props.estado)
);
const TEXTO_DO_PROBLEMA = {
  grande: 'GRANDE',
  limite: 'LIMITE',
  atencao: 'ATENCAO_TEXTO',
};
const motivo = computed(() =>
  props.estado === 'atencao' && props.fonte
    ? problemaDaFonte(props.fonte, {
        podeContar: true,
        podeColocarCredito: podeColocarCredito.value,
      })
    : null
);
const aviso = computed(() =>
  props.estado === 'pronto' && props.fonte
    ? avisoDaFonte(props.fonte, { podeContar: true })
    : null
);
const idioma = computed(() => String(locale.value).replace('_', '-'));
const nome = computed(
  () => props.nomeAgente || t('AGENTS.JORNADA.PAGINA.SABE.MOTIVO.O_AGENTE')
);
const textoDoMotivo = computed(() =>
  t(motivo.value.texto, {
    nome: nome.value,
    hora: horaDaNovaLeitura(props.fonte, {
      fuso: fuso.value,
      idioma: idioma.value,
    }),
  })
);
const textoDoAviso = computed(() =>
  t(aviso.value.texto, {
    nome: nome.value,
    itens: new Intl.ListFormat(idioma.value, { type: 'conjunction' }).format(
      aviso.value.itens.map(item => t(item))
    ),
  })
);
const agir = acao => {
  if (acao === ACAO.CONTAR) emit('contar');
  else if (acao === ACAO.CREDITO) {
    window.open(COBRANCA_DA_OPENAI, '_blank', 'noopener,noreferrer');
  } else emit('mandarOutro');
};
const icone = computed(() => {
  if (motivo.value?.agendado) return 'i-lucide-clock text-n-amber-11';
  if (problema.value) return 'i-lucide-triangle-alert text-n-amber-11';
  if (site.value) return 'i-lucide-globe text-n-slate-11';
  return props.material.tipo === 'foto'
    ? 'i-lucide-image text-n-slate-11'
    : 'i-lucide-file-text text-n-slate-11';
});
</script>

<template>
  <div
    data-material
    :data-estado="estado"
    role="group"
    :aria-label="nomeVisivel"
    class="flex flex-col self-end gap-1 px-3 py-2 text-sm rounded-2xl max-w-[85%] ring-1 ring-inset"
    :class="
      problema
        ? 'bg-n-amber-2 ring-n-amber-6'
        : 'bg-n-solid-1 ring-n-weak dark:ring-n-slate-6'
    "
  >
    <p class="relative flex flex-wrap items-center gap-1.5 m-0 text-n-slate-12">
      <span class="sr-only">{{ t(`${NS}.VOCE_MANDOU`) }}</span>
      <span :class="icone" class="size-4 shrink-0" aria-hidden="true" />
      <span class="font-medium break-all">{{ nomeVisivel }}</span>
      <span aria-hidden="true" class="rounded-full size-1 bg-n-slate-9" />
      <span
        v-if="estado === 'lendo' || estado === 'enviando'"
        class="inline-flex items-center gap-1 text-n-slate-11"
      >
        <Spinner :size="14" aria-hidden="true" />
        {{ tentandoDeNovo(fonte) ? t(TENTANDO_DE_NOVO) : t(`${NS}.LENDO`) }}
      </span>
      <span
        v-else-if="estado === 'pronto'"
        class="inline-flex items-center gap-1 text-n-teal-11"
      >
        <span class="i-lucide-check size-4" aria-hidden="true" />
        {{ t(`${NS}.PRONTO`) }}
      </span>
      <span v-else-if="estado === 'fila'" class="text-n-slate-11">
        {{ t(`${NS}.FILA`) }}
      </span>
      <span v-else-if="estado === 'atencao' && !motivo" class="text-n-slate-12">
        {{ site ? t(`${NS}.ATENCAO_SITE`) : t(`${NS}.ATENCAO`) }}
      </span>
    </p>
    <template v-if="motivo">
      <p data-motivo-titulo class="m-0 font-semibold text-n-slate-12">
        {{ t(motivo.titulo) }}
      </p>
      <p data-problema class="m-0 text-n-slate-12">{{ textoDoMotivo }}</p>
      <p class="flex flex-wrap m-0 gap-x-4">
        <button
          v-for="acao in motivo.acoes"
          :key="acao"
          :data-acao="acao"
          type="button"
          class="font-semibold underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="agir(acao)"
        >
          {{ t(ROTULO_DA_ACAO[acao]) }}
        </button>
        <button
          data-tirar
          type="button"
          :aria-label="t(`${NS}.TIRAR_ARIA`, { nome: nomeVisivel })"
          class="font-semibold underline min-h-11 text-n-ruby-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="emit('tirar', material)"
        >
          {{ t(`${NS}.TIRAR`) }}
        </button>
      </p>
    </template>
    <p v-else-if="aviso" data-aviso class="flex gap-1.5 m-0 text-n-slate-12">
      <span
        aria-hidden="true"
        class="i-lucide-lightbulb size-4 shrink-0 mt-0.5 text-n-amber-11"
      />
      {{ textoDoAviso }}
    </p>
    <template v-else-if="problema">
      <p class="m-0 text-n-slate-12">
        {{
          t(`${NS}.${TEXTO_DO_PROBLEMA[estado]}`, {
            n: MAX_FONTES,
            mb: tetoEmMb(material.nome),
          })
        }}
      </p>
      <p class="flex flex-wrap gap-3 m-0">
        <button
          v-if="estado === 'atencao' && !site"
          data-mandar-outro
          type="button"
          class="font-semibold underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="emit('mandarOutro')"
        >
          {{ t(`${NS}.MANDAR_OUTRO`) }}
        </button>
        <button
          data-tirar
          type="button"
          :aria-label="t(`${NS}.TIRAR_ARIA`, { nome: nomeVisivel })"
          class="font-semibold underline min-h-11 text-n-ruby-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="emit('tirar', material)"
        >
          {{ t(`${NS}.TIRAR`) }}
        </button>
      </p>
    </template>
  </div>
</template>
