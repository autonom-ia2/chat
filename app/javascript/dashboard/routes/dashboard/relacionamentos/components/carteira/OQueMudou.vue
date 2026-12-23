<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';
import CadastroEPdf from './CadastroEPdf.vue';

// #2899 (E6.2) — "O que mudou": só o que o PDF diz de diferente do seguro
// guardado, campo a campo (CadastroEPdf.vue). Cada campo tem "Usar o que está
// no PDF", que liga e desliga. A linha achada sem certeza avisa "Confira" e a
// corrigida à mão avisa que continua protegida; nenhuma das duas vem
// escolhida. Quando o PDF pode ser de outra apólice, o aviso vem antes e nada
// vem escolhido. Cada interruptor tem nome próprio para leitor de tela: o nome
// do campo e o "Usar o que está no PDF" (aria-labelledby).
//   mudancas: [{ campo, antes, noPdf, corrigidoAMao, confira }]
defineProps({
  mudancas: { type: Array, required: true },
  escolhidos: { type: Array, required: true },
  outraApolice: { type: Boolean, default: false },
});
const emit = defineEmits(['trocar']);

const { t } = useI18n();
const uid = useId();
const tp = chave => t(`RELACIONAMENTOS_CARTEIRA.PDF.MUDOU.${chave}`);
const nomeDoCampo = campo =>
  t(`RELACIONAMENTOS_CARTEIRA.CAMPOS.${campo.toUpperCase()}`);
</script>

<template>
  <div data-carteira="o-que-mudou" class="flex flex-col gap-4">
    <p
      v-if="outraApolice"
      role="alert"
      data-carteira="outra-apolice"
      class="p-4 m-0 text-base rounded-2xl bg-n-amber-2 text-n-amber-12"
    >
      {{ tp('OUTRA_APOLICE') }}
    </p>
    <p class="m-0 text-base text-n-slate-11">{{ tp('APOIO') }}</p>
    <dl
      class="m-0 border divide-y rounded-xl bg-n-solid-1 border-n-weak divide-n-weak"
    >
      <div
        v-for="linha in mudancas"
        :key="linha.campo"
        :data-mudanca="linha.campo"
        class="flex flex-col gap-2 px-3 pt-2 pb-3 sm:px-4 sm:pt-3"
      >
        <dt
          :id="`${uid}-${linha.campo}-nome`"
          class="text-sm font-medium text-n-slate-12"
        >
          {{ nomeDoCampo(linha.campo) }}
        </dt>
        <CadastroEPdf
          :campo="linha.campo"
          :antes="linha.antes"
          :no-pdf="linha.noPdf"
        />
        <dd class="flex flex-col items-start gap-2 m-0">
          <p
            v-if="linha.confira"
            data-carteira="confira"
            class="m-0 text-sm text-n-amber-11"
          >
            {{ tp('CONFIRA') }}
          </p>
          <p v-if="linha.corrigidoAMao" class="m-0 text-sm text-n-slate-11">
            {{ tp('CORRIGIDO_A_MAO') }}
          </p>
          <button
            type="button"
            role="switch"
            data-carteira="usar-o-do-pdf"
            :aria-checked="escolhidos.includes(linha.campo)"
            :aria-labelledby="`${uid}-${linha.campo}-nome ${uid}-${linha.campo}-usar`"
            class="inline-flex items-center gap-2 px-3 text-sm font-medium border border-solid rounded-xl min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :class="
              escolhidos.includes(linha.campo)
                ? 'border-n-blue-9 bg-n-blue-3 text-n-blue-12'
                : 'border-n-weak bg-n-solid-1 text-n-slate-12'
            "
            @click="emit('trocar', linha.campo)"
          >
            <span
              aria-hidden="true"
              class="size-4"
              :class="
                escolhidos.includes(linha.campo)
                  ? 'i-lucide-check-square'
                  : 'i-lucide-square'
              "
            />
            <span :id="`${uid}-${linha.campo}-usar`">{{ tp('USAR') }}</span>
          </button>
        </dd>
      </div>
    </dl>
  </div>
</template>
