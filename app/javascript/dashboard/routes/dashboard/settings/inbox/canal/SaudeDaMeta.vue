<script setup>
// #3669 — a saúde do WhatsApp oficial na Visão geral: uma frase da Meta (decisão 5A) e, recolhido, os detalhes de antes
// (número, nome aprovado, limites, conta da Meta e a troca de conta). Quando a Meta não responde, tenta sozinho a cada
// minuto e dá o "Tentar agora". O acesso recusado não mora aqui: é problema do canal e vai para o cartão do topo.
// Os detalhes vêm no slot padrão: na tela antiga o mesmo bloco é um div, e eles aparecem como sempre.
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { VEREDITOS, limitePorDia } from './saudeDaMeta';
import { formatNumber } from 'dashboard/components-next/CampaignJourney/localeTag';

const props = defineProps({
  veredito: { type: String, default: null },
  dados: { type: Object, default: null },
  tentando: { type: Boolean, default: false },
  // #3669 (A3): registrar de novo o endereço das mensagens. Só quem cuida das caixas; os outros leem a quem pedir.
  registrando: { type: Boolean, default: false },
  podeMudar: { type: Boolean, default: true },
  quemMuda: { type: String, default: '' },
});

const emit = defineEmits(['tentar', 'registrar']);

const { t, locale } = useI18n();

const UM_MINUTO = 60 * 1000;

const frase = computed(() =>
  props.dados?.quality_rating === 'GREEN'
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.META.BOM_QUALIDADE')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.FUNCIONANDO_APOIO')
);

const limite = computed(() => {
  const porDia = limitePorDia(props.dados?.messaging_limit_tier);
  if (!porDia) return '';
  if (porDia === Infinity)
    return t('CANAIS_DE_ATENDIMENTO.CANAL.META.SEM_LIMITE');
  return t('CANAIS_DE_ATENDIMENTO.CANAL.META.LIMITE', {
    limite: formatNumber(porDia, locale.value),
  });
});

const dicas = computed(() => [
  t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.DICA_1'),
  t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.DICA_2'),
  t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.DICA_3'),
]);

// A Meta sem resposta: pergunta de novo sozinho a cada minuto, enquanto a tela estiver aberta.
let relogio = null;
const parar = () => {
  clearInterval(relogio);
  relogio = null;
};
watch(
  () => props.veredito,
  veredito => {
    parar();
    if (veredito === VEREDITOS.SEM_RESPOSTA) {
      relogio = setInterval(() => emit('tentar'), UM_MINUTO);
    }
  },
  { immediate: true }
);
onBeforeUnmount(parar);

const abertos = ref(false);

const aQuemPedir = computed(() =>
  props.quemMuda
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_RESOLVE', { nomes: props.quemMuda })
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.QUEM_SEM_NOME')
);
const BOTAO =
  'inline-flex items-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:opacity-70 disabled:cursor-wait';
const idDosDetalhes = useId();
</script>

<template>
  <div class="flex flex-col gap-4 mx-6" data-saude-da-meta>
    <div
      v-if="veredito === VEREDITOS.CARREGANDO"
      role="status"
      class="flex items-center gap-3 p-5 text-sm shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-11 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-meta="carregando"
    >
      <span
        class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
        aria-hidden="true"
      />
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.CARREGANDO') }}
    </div>

    <div
      v-else-if="veredito === VEREDITOS.BOM"
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-teal-3 ring-1 ring-inset ring-n-teal-6"
      data-meta="bom"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-teal-11"
        aria-hidden="true"
      >
        <span class="i-lucide-check size-4" />
      </span>
      <div class="flex flex-col gap-0.5">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.VISAO.FUNCIONANDO') }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ frase }}
          <template v-if="limite">{{ ` ${limite}` }}</template>
        </p>
      </div>
    </div>

    <section
      v-else-if="veredito === VEREDITOS.QUALIDADE"
      class="flex flex-col gap-4 p-6 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-meta="qualidade"
    >
      <div class="flex flex-col gap-1">
        <h3 class="m-0 text-lg font-semibold text-n-slate-12">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.TITULO') }}
        </h3>
        <p class="m-0 text-sm text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.FRASE') }}
        </p>
      </div>
      <ul
        class="flex flex-col gap-1.5 pl-5 m-0 text-base list-disc text-n-slate-12"
      >
        <li v-for="dica in dicas" :key="dica">{{ dica }}</li>
      </ul>
      <div class="flex items-start gap-4 p-4 rounded-xl bg-n-blue-3">
        <span
          class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-blue-11"
          aria-hidden="true"
        >
          <span class="i-lucide-info size-4" />
        </span>
        <div class="flex flex-col gap-0.5">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.SOME_TITULO') }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.QUALIDADE.SOME_TEXTO') }}
          </p>
        </div>
      </div>
    </section>

    <section
      v-else-if="veredito === VEREDITOS.WEBHOOK"
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-amber-3 ring-1 ring-inset ring-n-amber-6"
      data-meta="webhook"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-amber-11"
        aria-hidden="true"
      >
        <span class="i-lucide-inbox size-4" />
      </span>
      <div class="flex flex-col items-start gap-3">
        <div class="flex flex-col gap-0.5">
          <h3 class="m-0 text-base font-semibold text-n-slate-12">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.WEBHOOK.TITULO') }}
          </h3>
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.WEBHOOK.TEXTO') }}
          </p>
          <p v-if="!podeMudar" class="m-0 text-sm text-n-slate-11">
            {{ aQuemPedir }}
          </p>
        </div>
        <button
          v-if="podeMudar"
          type="button"
          data-registrar
          :class="BOTAO"
          class="text-white bg-n-brand hover:bg-n-brand/90"
          :disabled="registrando"
          :aria-busy="registrando"
          @click="emit('registrar')"
        >
          <span
            v-if="registrando"
            class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
            aria-hidden="true"
          />
          {{
            registrando
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.META.WEBHOOK.REGISTRANDO')
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.META.WEBHOOK.BOTAO')
          }}
        </button>
      </div>
    </section>

    <section
      v-else-if="veredito === VEREDITOS.NUMERO"
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-amber-3 ring-1 ring-inset ring-n-amber-6"
      data-meta="numero"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-amber-11"
        aria-hidden="true"
      >
        <span class="i-lucide-shield-alert size-4" />
      </span>
      <div class="flex flex-col items-start gap-3">
        <div class="flex flex-col gap-0.5">
          <h3 class="m-0 text-base font-semibold text-n-slate-12">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.NUMERO.TITULO') }}
          </h3>
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.NUMERO.TEXTO') }}
          </p>
        </div>
        <button
          type="button"
          data-ver-detalhes
          :class="BOTAO"
          class="bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2"
          :aria-controls="idDosDetalhes"
          @click="abertos = true"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.NUMERO.BOTAO') }}
        </button>
      </div>
    </section>

    <div
      v-else-if="veredito === VEREDITOS.SEM_RESPOSTA"
      role="status"
      class="flex items-start gap-4 p-5 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-meta="sem-resposta"
    >
      <span
        class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-slate-11"
        aria-hidden="true"
      >
        <span class="i-lucide-refresh-cw size-4" />
      </span>
      <div class="flex flex-col items-start gap-3">
        <div class="flex flex-col gap-0.5">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.SEM_RESPOSTA.TITULO') }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.SEM_RESPOSTA.TEXTO') }}
          </p>
        </div>
        <button
          type="button"
          data-tentar-agora
          class="inline-flex items-center gap-2 px-4 text-sm font-semibold transition min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 disabled:opacity-70 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          :disabled="tentando"
          :aria-busy="tentando"
          @click="emit('tentar')"
        >
          <span
            v-if="tentando"
            class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
            aria-hidden="true"
          />
          {{
            tentando
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.META.SEM_RESPOSTA.TENTANDO')
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.META.SEM_RESPOSTA.BOTAO')
          }}
        </button>
      </div>
    </div>

    <!-- Os campos de antes, para quem precisa deles (o suporte da Meta, quem cuida da tecnologia). -->
    <section
      class="shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-detalhes-da-meta
    >
      <h3 class="m-0">
        <button
          type="button"
          class="flex items-center w-full gap-3 px-5 py-3 text-left rounded-2xl min-h-11 hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-expanded="abertos"
          :aria-controls="idDosDetalhes"
          data-abrir-detalhes
          @click="abertos = !abertos"
        >
          <span class="flex flex-col flex-1 min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.DETALHES') }}
            </span>
            <span class="text-sm font-normal text-n-slate-11">
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.META.DETALHES_APOIO') }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-down size-5 shrink-0 text-n-slate-11 transition-transform motion-reduce:transition-none"
            :class="{ 'rotate-180': abertos }"
            aria-hidden="true"
          />
        </button>
      </h3>
      <div v-show="abertos" :id="idDosDetalhes" class="pb-5 -mx-1">
        <slot />
      </div>
    </section>
  </div>
</template>
