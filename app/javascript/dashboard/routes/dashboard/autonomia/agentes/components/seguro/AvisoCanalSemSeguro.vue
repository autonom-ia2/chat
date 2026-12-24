<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { canalSemSeguro } from '../../utils/seguroDoCliente';

// #4066 — logo abaixo de "Onde atende": com a opção ligada e um canal em que ela não funciona (Telegram, SMS), o
// agente atende ali, mas não responde sobre o seguro do cliente. Só diz; a escolha continua da pessoa.
const props = defineProps({
  nome: { type: String, required: true },
  seguro: { type: Object, default: null },
  canais: { type: Array, required: true },
  onde: { type: Number, default: null },
});

const { t } = useI18n();
const canal = computed(() =>
  canalSemSeguro(props.seguro, props.canais, props.onde)
);
</script>

<template>
  <div role="status" class="-mt-3 empty:hidden">
    <p
      v-if="canal"
      data-sem-seguro
      class="flex items-start gap-2 p-4 m-0 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
    >
      <span
        class="i-lucide-shield-check size-4 mt-0.5 shrink-0 text-n-amber-11"
        aria-hidden="true"
      />
      {{
        t('AGENTS.JORNADA.SEGURO_DO_CLIENTE.SEM_SEGURO_NO_CANAL', {
          canal,
          nome,
        })
      }}
    </p>
  </div>
</template>
