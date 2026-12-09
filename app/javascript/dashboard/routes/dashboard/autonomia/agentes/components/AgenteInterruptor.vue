<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';

// #1181 — interruptor de estado do herói do agente (protótipo T07/T15): role=switch, alvo de 44 px
// e o estado escrito ao lado (Atendendo / Parado). O nome acessível diz o que ele controla; o
// estado vai em aria-checked. Quem usa decide o que acontece (parar pede confirmação; voltar a
// atender passa pela escolha de canal), por isso ele só emite o valor pedido.
const props = defineProps({
  ligado: { type: Boolean, required: true },
  rotulo: { type: String, required: true },
  desabilitado: { type: Boolean, default: false },
  // #1433: o estado ligado escrito ao lado, quando não é "Atendendo" (o agente da equipe: "Na equipe").
  textoLigado: { type: String, default: '' },
  // #3530: ligado, mas parado (a OpenAI recusou a chave da conta): a chave fica amarela.
  alerta: { type: Boolean, default: false },
});

const emit = defineEmits(['alternar']);

const { t } = useI18n();
// O estado escrito ao lado ("Sem atender até o crédito voltar") é lido pelo leitor de tela como descrição do botão.
const estadoId = `interruptor-estado-${useId()}`;

const alternar = () => {
  if (props.desabilitado) return;
  emit('alternar', !props.ligado);
};
</script>

<template>
  <button
    type="button"
    role="switch"
    :aria-checked="ligado ? 'true' : 'false'"
    :aria-label="rotulo"
    :aria-describedby="estadoId"
    :disabled="desabilitado"
    class="inline-flex items-center gap-3 px-2 text-sm font-semibold text-white rounded-xl min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white disabled:cursor-not-allowed disabled:opacity-60"
    @click="alternar"
  >
    <span
      aria-hidden="true"
      class="relative inline-flex items-center h-7 transition rounded-full w-12 shrink-0"
      :class="{
        'bg-n-amber-9': ligado && alerta,
        'bg-n-teal-9': ligado && !alerta,
        'bg-white/30': !ligado,
      }"
    >
      <span
        class="absolute bg-white rounded-full shadow size-5 transition-all"
        :class="ligado ? 'start-6' : 'start-1'"
      />
    </span>
    <span :id="estadoId" class="text-start">
      {{
        ligado
          ? textoLigado || t('AGENTS.JORNADA.STATUS.ATENDENDO')
          : t('AGENTS.JORNADA.STATUS.PARADO')
      }}
    </span>
  </button>
</template>
