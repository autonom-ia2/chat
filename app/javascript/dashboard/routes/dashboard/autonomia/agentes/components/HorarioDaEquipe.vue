<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import DiaDoHorario from 'dashboard/routes/dashboard/settings/inbox/components/DiaDoHorario.vue';
import CampoErro from './CampoErro.vue';
import {
  ORDEM_DA_SEMANA,
  resumoDoHorario,
  horarioParaOServidor,
} from '../utils/horarioDaEquipe';

// #3505 — o horário da equipe (as pessoas da corretora), com o mesmo layout do horário da caixa: um dia por linha,
// "o dia todo" ou abre e fecha em 24 h pelo ChoiceSelect (DiaDoHorario). É outro horário que o do agente: diz quando
// alguém da equipe pode assumir a conversa que o agente passa. Fica fora do formulário do contratado para a Lia
// reaproveitar (#3504). `modelValue`: os 7 dias da tela (utils/horarioDaEquipe). `erro`: o texto a mostrar logo abaixo
// da ajuda, antes dos dias (a falta de dia aberto, ou a recusa do servidor): no celular os 7 dias passam da altura da
// tela, e embaixo deles o aviso ficaria fora da vista. Quem usa decide quando mostrar.
// Os dias vão de segunda a domingo, como a corretora lê a semana. Com `recolherNoCelular` (o formulário longo do
// contratar), no celular eles começam recolhidos: o resumo ("Segunda a sexta, das 09:00 às 18:00") e "Mudar os dias";
// com erro, abertos, para o dia em vermelho aparecer. Na gaveta só do horário, abertos. `recolherSempre` (#3704, a gaveta
// enxuta de criar o Agente de Cotação) faz o mesmo também no computador: o resumo e "Mudar os dias".
const props = defineProps({
  modelValue: { type: Array, required: true },
  desabilitado: { type: Boolean, default: false },
  erro: { type: String, default: '' },
  // O nome do agente, para a ajuda falar dele; vazio enquanto não há nome (no contratar, antes de a pessoa escrever).
  nome: { type: String, default: '' },
  // Na gaveta só do horário, o título dela já diz "Horário da equipe": o rótulo fica só para o leitor de tela.
  rotuloOculto: { type: Boolean, default: false },
  recolherNoCelular: { type: Boolean, default: false },
  recolherSempre: { type: Boolean, default: false },
});

const emit = defineEmits(['update:modelValue']);

const { t } = useI18n();
const base = `horario-equipe-${useId()}`;
const grupo = ref(null);
const aberto = ref(false);
const recolhe = computed(() => props.recolherNoCelular || props.recolherSempre);
const mostraDias = computed(
  () => !recolhe.value || aberto.value || Boolean(props.erro)
);
// Chegou um erro: os dias ficam abertos depois que ele some (no primeiro toque do conserto), para o que a pessoa está
// arrumando não virar resumo no meio do caminho.
watch(
  () => props.erro,
  erro => {
    if (erro) aberto.value = true;
  },
  { immediate: true }
);

// Os dias na ordem da tela (segunda a domingo), cada um com a posição dele em `modelValue`.
const diasNaOrdem = computed(() =>
  ORDEM_DA_SEMANA.map(numero => {
    const indice = props.modelValue.findIndex(dia => dia.dia === numero);
    return { indice, dia: props.modelValue[indice] };
  }).filter(({ dia }) => dia)
);

const resumo = computed(() =>
  resumoDoHorario(
    t,
    'AGENTS.CONTRATADOS.HORARIO',
    horarioParaOServidor(props.modelValue)
  ).map(linha => linha.charAt(0).toUpperCase() + linha.slice(1))
);

const mudarDia = (indice, dia) => {
  const dias = [...props.modelValue];
  dias[indice] = dia;
  emit('update:modelValue', dias);
};

// Para quem usa levar a pessoa até aqui quando o horário é recusado: o começo do bloco, onde está o aviso.
const focar = () => {
  grupo.value?.scrollIntoView?.({ block: 'start', behavior: 'smooth' });
  grupo.value?.focus({ preventScroll: true });
};

defineExpose({ focar });
</script>

<template>
  <fieldset
    ref="grupo"
    data-horario-equipe
    tabindex="-1"
    :aria-describedby="
      [`${base}-ajuda`, erro ? `${base}-erro` : ''].filter(Boolean).join(' ')
    "
    :aria-invalid="erro ? 'true' : undefined"
    class="relative flex flex-col gap-2 p-0 m-0 border-0 outline-none min-w-0"
  >
    <legend
      class="p-0 mb-1 text-sm font-medium text-n-slate-12"
      :class="{ 'sr-only': rotuloOculto }"
    >
      {{ t('AGENTS.CONTRATADOS.HORARIO.ROTULO') }}
    </legend>
    <p :id="`${base}-ajuda`" class="m-0 text-sm text-n-slate-11">
      {{
        nome
          ? t('AGENTS.CONTRATADOS.HORARIO.AJUDA_DO_AGENTE', { nome })
          : t('AGENTS.CONTRATADOS.HORARIO.AJUDA')
      }}
    </p>
    <p class="m-0 text-sm text-n-slate-11">
      {{ t('AGENTS.CONTRATADOS.HORARIO.FUSO') }}
    </p>
    <CampoErro v-if="erro" :id="`${base}-erro`" :texto="erro" />
    <div
      v-if="!mostraDias"
      data-horario-resumo
      class="flex flex-col gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      :class="{ 'md:hidden': !recolherSempre }"
    >
      <p
        v-for="linha in resumo"
        :key="linha"
        class="m-0 text-sm font-medium text-n-slate-12"
      >
        {{ linha }}
      </p>
      <p v-if="!resumo.length" class="m-0 text-sm text-n-slate-11">
        {{ t('AGENTS.CONTRATADOS.HORARIO.ERRO_SEM_DIA') }}
      </p>
    </div>
    <button
      v-if="recolhe && !erro"
      type="button"
      data-horario-mudar-dias
      :aria-expanded="mostraDias ? 'true' : 'false'"
      :aria-controls="`${base}-dias`"
      class="inline-flex items-center gap-1 px-0 text-sm font-semibold underline bg-transparent border-0 min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      :class="{ 'md:hidden': !recolherSempre }"
      @click="aberto = !mostraDias"
    >
      {{
        mostraDias
          ? t('AGENTS.CONTRATADOS.HORARIO.ESCONDER_DIAS')
          : t('AGENTS.CONTRATADOS.HORARIO.MUDAR_DIAS')
      }}
      <span
        class="size-4"
        :class="mostraDias ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        aria-hidden="true"
      />
    </button>
    <div
      :id="`${base}-dias`"
      data-horario-dias
      class="flex-col divide-y divide-n-weak rounded-xl outline outline-1 -outline-offset-1"
      :class="[
        erro ? 'outline-n-ruby-9' : 'outline-n-weak',
        mostraDias ? 'flex' : 'hidden',
        { 'md:flex': !recolherSempre },
      ]"
    >
      <div
        aria-hidden="true"
        class="hidden md:grid md:grid-cols-[11rem_minmax(0,1fr)_4rem] gap-x-4 px-4 py-3 text-sm font-medium text-n-slate-11"
      >
        <span>{{ t('HORARIO_DO_CANAL.CANAL.COLUNA_DIA') }}</span>
        <span>{{ t('HORARIO_DO_CANAL.CANAL.COLUNA_HORARIO') }}</span>
        <span class="text-end">{{
          t('HORARIO_DO_CANAL.CANAL.COLUNA_TOTAL')
        }}</span>
      </div>
      <DiaDoHorario
        v-for="{ dia, indice } in diasNaOrdem"
        :key="dia.dia"
        :model-value="dia"
        :desabilitado="desabilitado"
        @update:model-value="mudarDia(indice, $event)"
      />
    </div>
  </fieldset>
</template>
