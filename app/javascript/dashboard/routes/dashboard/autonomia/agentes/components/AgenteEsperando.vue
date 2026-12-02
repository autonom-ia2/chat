<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  leituraDosComentarios,
  useAgenteDoPost,
} from '../composables/useAgentesDoPost';

// Quantos comentários esperam o dono, somados os posts e anúncios do agente que só responde comentários. Lê cada um pela
// mesma fila dos cartões dos posts. Nunca um zero falso: sem ninguém esperando e com um post sem leitura, diz que não leu.
const props = defineProps({
  // Os ids dos cuidados. A lista não muda com o cartão montado: quem usa põe os ids na `key`.
  cuidados: { type: Array, required: true },
});
// abrir(id): o único post com gente esperando, ou o único que ele cuida; com mais de um, vem vazio.
const emit = defineEmits(['abrir']);

const { t } = useI18n();
const KEY = 'AGENTS.AGENTE_DO_POST.CARTAO';
const lidos = props.cuidados.map(id => ({
  id,
  ...useAgenteDoPost(id, { emFila: true }),
}));
const contas = computed(() =>
  lidos.map(({ id, detalhe, erro }) => ({
    id,
    pronto: !!(detalhe.value || erro.value),
    n: leituraDosComentarios(detalhe.value?.comentarios).esperando,
  }))
);
const lendo = computed(() => contas.value.some(conta => !conta.pronto));
const total = computed(() =>
  contas.value.reduce((soma, conta) => soma + (conta.n || 0), 0)
);
const semLeitura = computed(
  () => !total.value && contas.value.some(conta => conta.n === null)
);
const abrir = () => {
  const comGente = contas.value.filter(conta => conta.n);
  const [um, outro] = comGente.length ? comGente : contas.value;
  emit('abrir', outro ? null : um.id);
};
</script>

<template>
  <button
    type="button"
    data-esperando
    class="flex items-center gap-1.5 px-3 text-sm font-semibold bg-transparent border-0 rounded-xl min-h-11 text-start hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
    :class="total ? 'text-n-amber-11' : 'text-n-slate-11'"
    @click="abrir"
  >
    <span class="i-lucide-hand size-4 shrink-0" aria-hidden="true" />
    <span
      v-if="lendo"
      class="w-32 h-4 rounded bg-n-alpha-2 animate-pulse"
      aria-hidden="true"
    />
    <span v-else-if="semLeitura">{{ t(`${KEY}.SEM_LEITURA`) }}</span>
    <span v-else>{{ t(`${KEY}.ESPERANDO`, { n: total }, total) }}</span>
    <span
      class="i-lucide-chevron-right ms-auto size-4 shrink-0 text-n-slate-10 rtl:rotate-180"
      aria-hidden="true"
    />
  </button>
</template>
