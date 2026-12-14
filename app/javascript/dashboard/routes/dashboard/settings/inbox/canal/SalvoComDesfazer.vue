<script setup>
// #3669 — o retorno de quem salva uma escolha na hora: "Salvo · Desfazer", ou, quando não deu, o aviso no próprio cartão
// com "Tentar de novo" (o que a pessoa mudou continua na tela). Da segunda falha seguida em diante, aparece também o
// pedido de ajuda ao suporte (PedirAjudaAEquipe), para nunca ficar sem saída.
import { nextTick, ref, watch } from 'vue';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';

const props = defineProps({
  // '', 'salvando', 'salvo', 'desfeito' ou 'erro'.
  estado: { type: String, default: '' },
  // Sem o valor anterior (o primeiro salvar de um texto, por exemplo), não há o que desfazer.
  podeDesfazer: { type: Boolean, default: true },
  falhas: { type: Number, default: 0 },
  caixa: { type: Object, default: null },
  // O que a pessoa escolheu e não salvou, e o que continua valendo: o aviso diz os dois, sem chutar a causa.
  escolha: { type: String, default: '' },
  aviso: { type: String, default: '' },
});

defineEmits(['desfazer', 'tentar']);

// Quando "Tentar de novo" ou "Desfazer" some com a troca de estado, o foco fica no aviso em vez de cair no início da página.
const raiz = ref(null);
watch(
  () => props.estado,
  () => {
    if (!raiz.value?.contains(document.activeElement)) return;
    nextTick(() => {
      if (!raiz.value?.contains(document.activeElement)) raiz.value?.focus();
    });
  },
  { flush: 'pre' }
);
</script>

<template>
  <div
    ref="raiz"
    tabindex="-1"
    aria-live="polite"
    class="empty:sr-only focus:outline-none"
    data-salvo-com-desfazer
  >
    <p
      v-if="estado === 'salvando'"
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
      data-salvando
    >
      <span
        class="i-lucide-loader-circle size-4 animate-spin"
        aria-hidden="true"
      />
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.SALVANDO') }}
    </p>
    <p
      v-else-if="estado === 'salvo'"
      class="flex flex-wrap items-center gap-3 m-0 text-sm"
      data-salvo
    >
      <span class="inline-flex items-center gap-1 font-medium text-n-teal-11">
        <span class="i-lucide-check size-4" aria-hidden="true" />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.SALVO') }}
      </span>
      <button
        v-if="podeDesfazer"
        type="button"
        data-desfazer
        class="inline-flex items-center px-1 -mx-1 font-medium underline rounded min-h-11 text-n-blue-11 underline-offset-2 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="$emit('desfazer')"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.DESFAZER') }}
      </button>
    </p>
    <p
      v-else-if="estado === 'desfeito'"
      class="flex items-center gap-1 m-0 text-sm text-n-slate-11"
      data-desfeito
    >
      <span class="i-lucide-undo-2 size-4" aria-hidden="true" />
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.DESFEITO') }}
    </p>
    <div
      v-else-if="estado === 'erro'"
      role="alert"
      data-erro-ao-salvar
      class="flex items-start gap-3 p-4 border rounded-xl border-n-ruby-6 bg-n-ruby-2"
    >
      <span
        class="grid shrink-0 rounded-lg size-7 place-items-center bg-n-solid-1 text-n-ruby-11"
        aria-hidden="true"
      >
        <span class="i-lucide-circle-alert size-4" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-2">
        <div class="flex flex-col gap-0.5">
          <p class="m-0 text-sm font-semibold text-n-slate-12">
            {{
              escolha
                ? $t(
                    'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.NAO_SALVOU',
                    { escolha }
                  )
                : $t(
                    'CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.ERRO_TITULO'
                  )
            }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{
              aviso ||
              $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.ERRO_TEXTO')
            }}
          </p>
        </div>
        <div class="flex flex-wrap items-center gap-3">
          <button
            type="button"
            data-tentar-de-novo
            class="inline-flex items-center justify-center px-4 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
            @click="$emit('tentar')"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.MAIS_AJUSTES.SALVO.TENTAR') }}
          </button>
          <PedirAjudaAEquipe
            v-if="falhas > 1"
            discreto
            prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
            motivo="AJUSTE"
            :caixa="caixa"
          />
        </div>
      </div>
    </div>
  </div>
</template>
