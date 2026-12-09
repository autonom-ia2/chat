<script setup>
import { ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import DiaDoHorario from 'dashboard/routes/dashboard/settings/inbox/components/DiaDoHorario.vue';
import CampoErro from './CampoErro.vue';

// #3505 — o horário da equipe (as pessoas da corretora), com o mesmo layout do horário da caixa: um dia por linha,
// "o dia todo" ou abre e fecha em 24 h pelo ChoiceSelect (DiaDoHorario). É outro horário que o do agente: diz quando
// alguém da equipe pode assumir a conversa que o agente passa. Fica fora do formulário do contratado para a Lia
// reaproveitar (#3504). `modelValue`: os 7 dias da tela (utils/horarioDaEquipe). `erro`: o texto a mostrar logo abaixo
// da ajuda, antes dos dias (a falta de dia aberto, ou a recusa do servidor): no celular os 7 dias passam da altura da
// tela, e embaixo deles o aviso ficaria fora da vista. Quem usa decide quando mostrar.
const props = defineProps({
  modelValue: { type: Array, required: true },
  desabilitado: { type: Boolean, default: false },
  erro: { type: String, default: '' },
  // O nome do agente (no `editar`), para a ajuda falar dele; vazio no contratar, que ainda não tem nome.
  nome: { type: String, default: '' },
  // Na gaveta só do horário, o título dela já diz "Horário da equipe": o rótulo fica só para o leitor de tela.
  rotuloOculto: { type: Boolean, default: false },
});

const emit = defineEmits(['update:modelValue']);

const { t } = useI18n();
const base = `horario-equipe-${useId()}`;
const grupo = ref(null);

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
    class="flex flex-col gap-2 p-0 m-0 border-0 outline-none min-w-0"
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
      class="flex flex-col divide-y divide-n-weak rounded-xl outline outline-1 -outline-offset-1"
      :class="erro ? 'outline-n-ruby-9' : 'outline-n-weak'"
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
        v-for="(dia, indice) in modelValue"
        :key="dia.dia"
        :model-value="dia"
        :desabilitado="desabilitado"
        @update:model-value="mudarDia(indice, $event)"
      />
    </div>
  </fieldset>
</template>
