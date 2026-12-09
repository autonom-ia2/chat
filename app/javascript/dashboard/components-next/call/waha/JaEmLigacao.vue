<script setup>
// "Ligar" com outra ligação em andamento (#3509): uma pessoa fala com um cliente por vez. Nada de modal nem de
// botão apagado sem explicação: uma linha embaixo do botão diz com quem ela está falando e leva até a ligação.
// Some sozinha quando a outra ligação acaba, e o botão volta a ligar.
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';

defineProps({
  // Quem está na ligação de agora.
  nomeAtual: { type: String, required: true },
  // A outra ligação ainda está tocando (recebida), não em andamento.
  tocando: { type: Boolean, default: false },
});

const emit = defineEmits(['irParaLigacao']);

const { t } = useI18n();
const tx = (chave, valores) =>
  t(`LIGACAO_NO_PAINEL.JA_EM_LIGACAO.${chave}`, valores);
</script>

<template>
  <p
    class="mb-0 flex flex-wrap items-center gap-x-2 gap-y-1 rounded-xl bg-n-amber-2 px-3 py-2 text-sm text-n-amber-12 outline outline-1 outline-n-amber-6"
    role="status"
  >
    <Icon icon="i-ph-phone-call-bold" class="size-4 shrink-0" />
    <span>
      {{
        tocando
          ? tx('LINHA_TOCANDO', { atual: nomeAtual })
          : tx('LINHA', { atual: nomeAtual })
      }}
    </span>
    <button
      type="button"
      class="min-h-11 -my-2 font-medium text-n-blue-11 underline underline-offset-2 hover:text-n-blue-12"
      @click="emit('irParaLigacao')"
    >
      {{ tocando ? tx('VER_QUEM_LIGA') : tx('IR_PARA_LIGACAO') }}
    </button>
  </p>
</template>
