<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { SILENCIO, alturaDaBarra } from './escuta';

// O medidor de um lado da ligação (#3890): as barras mexem quando alguém fala, e assim quem ouve sabe que o som chega.
const props = defineProps({
  rotulo: { type: String, required: true },
  // Os últimos níveis (0 a 1), do mais antigo ao mais novo.
  niveis: { type: Array, required: true },
  calado: { type: Boolean, default: false },
});

const { t } = useI18n();

const falando = computed(
  () => !props.calado && props.niveis.slice(-5).some(n => n > SILENCIO)
);
</script>

<template>
  <div class="flex items-center gap-3 min-w-0">
    <span class="w-20 shrink-0 text-sm text-n-call-widget-sub-text truncate">
      {{ rotulo }}
    </span>
    <span class="sr-only">
      {{
        t(
          falando
            ? 'LIGACAO_NO_PAINEL.ESCUTA.NIVEL'
            : 'LIGACAO_NO_PAINEL.ESCUTA.NIVEL_PARADO',
          { lado: rotulo }
        )
      }}
    </span>
    <div class="flex items-center gap-[3px] h-6 flex-1" aria-hidden="true">
      <span
        v-for="(nivel, i) in niveis"
        :key="i"
        class="w-1 rounded-full transition-[height] duration-75 motion-reduce:transition-none"
        :class="
          calado || nivel <= SILENCIO
            ? 'h-1 bg-n-slate-7'
            : [alturaDaBarra(nivel), 'bg-n-teal-10']
        "
      />
    </div>
  </div>
</template>
