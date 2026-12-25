<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { FALTA, ehWhatsapp } from '../../utils/seguroDoCliente';
import AgenteBotao from '../AgenteBotao.vue';

// #4066 — no Pronto da criação, com a opção ligada: o passo que falta para o agente responder sobre o seguro.
const props = defineProps({
  nome: { type: String, required: true },
  falta: {
    type: String,
    required: true,
    validator: v =>
      [FALTA.SEGUROS, FALTA.CONECTAR, FALTA.RECONECTAR].includes(v),
  },
  // O canal desconectado em que o agente começou a atender (RECONECTAR): { nome, canal }.
  canal: { type: Object, default: null },
});

const emit = defineEmits(['resolver']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.SEGURO_DO_CLIENTE';

const texto = computed(() => {
  if (props.falta === FALTA.SEGUROS) return t(`${NS}.PRONTO.SEGUROS`);
  return props.falta === FALTA.RECONECTAR
    ? t(`${NS}.PASSO.RECONECTAR`, { canal: props.canal.nome })
    : t(`${NS}.PRONTO.CONECTAR`);
});
const acao = computed(() => {
  if (props.falta === FALTA.SEGUROS) return t(`${NS}.PASSO.SEGUROS_ACAO`);
  return props.falta === FALTA.RECONECTAR && !ehWhatsapp(props.canal)
    ? t(`${NS}.PASSO.RECONECTAR_ACAO`)
    : t(`${NS}.PASSO.CONECTAR_ACAO`);
});
</script>

<template>
  <section
    data-falta-um-passo
    aria-labelledby="falta-um-passo-titulo"
    class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:flex-row sm:items-center"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-amber-3"
        aria-hidden="true"
      >
        <span class="i-lucide-shield-check size-5 text-n-amber-11" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h2
          id="falta-um-passo-titulo"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.PRONTO.TITULO`, { nome }) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">{{ texto }}</p>
      </div>
    </div>
    <AgenteBotao
      data-resolver
      tamanho="lg"
      class="shrink-0 max-sm:w-full"
      @click="emit('resolver')"
    >
      {{ acao }}
    </AgenteBotao>
  </section>
</template>
