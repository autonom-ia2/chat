<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { pagamentoDoSeguro } from '../../carteira/pagamentoDoSeguro';
import { useTextosDoSeguro } from '../../carteira/useTextosDoSeguro';

// #4146 — "Pagamento" na gaveta do seguro: quando vence a próxima parcela e
// quanto ainda vai vencer, sem abrir o PDF. As parcelas abrem no lugar. O que
// cada caso diz mora em carteira/pagamentoDoSeguro.js. Só existe quando a
// apólice traz algo do pagamento: quem a usa confere `seguro.pagamento`.
const props = defineProps({
  seguro: { type: Object, required: true },
  abrindoPdf: { type: Boolean, default: false },
});
const emit = defineEmits(['verPdf']);

const { t } = useI18n();
const textos = useTextosDoSeguro();
const idDoTitulo = useId();
const idDaLista = useId();
const aberta = ref(false);

const FORMATOS = { data: textos.dataInteira, valor: textos.valor };
const escrever = ({ nome, valores, count }) => {
  const prontos = Object.fromEntries(
    Object.entries(valores).map(([chave, valor]) => [
      chave,
      FORMATOS[chave]?.(valor) ?? valor,
    ])
  );
  const chave = `PAGAMENTO_DO_SEGURO.${nome}`;
  return count === undefined
    ? t(chave, prontos)
    : t(chave, { ...prontos, count }, count);
};

const caso = computed(() => pagamentoDoSeguro(props.seguro));
const forte = computed(() =>
  caso.value.forte ? escrever(caso.value.forte) : caso.value.forma
);
const nota = computed(() => caso.value.notas.map(escrever).join(' '));
const parcelas = computed(() =>
  props.seguro.pagamento.parcelas.map(({ vence, valor }) => ({
    vence,
    data: textos.dataInteira(vence),
    valor: textos.valor(valor),
    proxima: vence === props.seguro.pagamento.proxima?.vence,
  }))
);
</script>

<template>
  <section
    data-carteira="pagamento-do-seguro"
    :aria-labelledby="idDoTitulo"
    class="flex flex-col gap-4"
  >
    <h3 :id="idDoTitulo" class="m-0 text-base font-semibold text-n-slate-12">
      {{ t('PAGAMENTO_DO_SEGURO.TITULO') }}
    </h3>
    <div class="flex flex-col gap-1">
      <p
        data-carteira="pagamento-forte"
        class="m-0 text-lg font-medium leading-7 break-words text-n-slate-12 tabular-nums"
      >
        {{ forte }}
      </p>
      <p
        v-if="caso.segunda"
        data-carteira="pagamento-segunda"
        class="m-0 text-base leading-6 break-words text-n-slate-12 tabular-nums"
      >
        {{ escrever(caso.segunda) }}
      </p>
      <p
        v-if="caso.forte && caso.forma"
        data-carteira="pagamento-forma"
        class="m-0 text-base leading-6 break-words text-n-slate-11"
      >
        {{ caso.forma }}
      </p>
      <p
        data-carteira="pagamento-nota"
        class="m-0 mt-1 text-sm leading-5 text-n-slate-11"
      >
        {{ nota }}
      </p>
      <div
        v-if="caso.conferir || caso.ver"
        class="flex flex-wrap items-center gap-3"
        :class="{ 'mt-2': caso.conferir, '-mb-2': !caso.conferir && !aberta }"
      >
        <Button
          v-if="caso.conferir"
          slate
          faded
          size="lg"
          icon="i-lucide-file-text"
          class="!h-11 !px-4 [&>svg]:!size-4"
          data-carteira="conferir-no-pdf"
          :is-loading="abrindoPdf"
          :label="t('PAGAMENTO_DO_SEGURO.CONFERIR')"
          @click="abrindoPdf || emit('verPdf')"
        />
        <button
          v-if="caso.ver"
          type="button"
          data-carteira="ver-parcelas"
          class="inline-flex items-center gap-2 p-0 text-base font-medium bg-transparent border-0 rounded-lg min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
          :aria-expanded="aberta ? 'true' : 'false'"
          :aria-controls="aberta ? idDaLista : undefined"
          @click="aberta = !aberta"
        >
          {{ escrever(aberta ? caso.esconder : caso.ver) }}
          <span
            aria-hidden="true"
            class="size-4 shrink-0"
            :class="aberta ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          />
        </button>
      </div>
      <ul
        v-if="aberta && caso.ver"
        :id="idDaLista"
        data-carteira="lista-de-parcelas"
        class="p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        :class="{ '!mt-2': caso.conferir }"
      >
        <li
          v-for="parcela in parcelas"
          :key="parcela.vence"
          class="flex items-center justify-between gap-4 px-4 py-3 text-base leading-6 text-n-slate-12 tabular-nums"
          :class="{ 'font-semibold': parcela.proxima }"
        >
          <span class="flex items-center gap-2">
            {{ parcela.data }}
            <span
              v-if="parcela.proxima"
              class="text-sm font-medium text-n-blue-11"
            >
              {{ t('PAGAMENTO_DO_SEGURO.E_A_PROXIMA') }}
            </span>
          </span>
          <span>{{ parcela.valor }}</span>
        </li>
      </ul>
    </div>
  </section>
</template>
