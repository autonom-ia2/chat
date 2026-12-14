<script setup>
// #3326 — o que trazer: o período e se os grupos vêm junto.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import CampoDeData from 'dashboard/routes/dashboard/campaigns/metaAds/components/CampoDeData.vue';

const props = defineProps({
  temQueda: { type: Boolean, default: false },
  temAnterior: { type: Boolean, default: false },
  temGrupos: { type: Boolean, default: false },
  periodoEscolhido: { type: String, default: '' },
  primeiroDia: { type: String, required: true },
  ultimoDia: { type: String, required: true },
});

const emit = defineEmits(['continuar', 'voltar']);
const periodo = defineModel('periodo', { type: String, default: '' });
const diaEscolhido = defineModel('dia', { type: String, default: '' });
const grupos = defineModel('grupos', { type: Boolean, default: false });

const { t } = useI18n();

const opcoes = computed(() => [
  ...(props.temQueda
    ? [
        {
          value: 'queda',
          label: t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.QUEDA'),
        },
      ]
    : []),
  ...(props.temAnterior
    ? [
        {
          value: 'anterior',
          label: t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.ANTERIOR'),
        },
      ]
    : []),
  { value: '7', label: t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.SETE') },
  { value: '30', label: t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.TRINTA') },
  { value: 'dia', label: t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.DIA') },
]);
</script>

<template>
  <div class="flex flex-col w-full max-w-md gap-5 mx-auto text-start">
    <h3 class="mb-0 text-base font-medium text-center text-n-slate-12">
      {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.TITULO') }}
    </h3>
    <div class="flex flex-col gap-2">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.PERIODO') }}
      </span>
      <ChoiceSelect
        v-model="periodo"
        variante="campo"
        :options="opcoes"
        :placeholder="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.ESCOLHA')"
        :aria-label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.PERIODO')"
      />
      <p
        v-if="periodoEscolhido && periodo !== 'dia'"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ periodoEscolhido }}
      </p>
    </div>
    <CampoDeData
      v-if="periodo === 'dia'"
      v-model="diaEscolhido"
      :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.QUE_DIA')"
      :placeholder="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.ESCOLHA_O_DIA')"
      :min="primeiroDia"
      :max="ultimoDia"
    />
    <CheckCard
      v-if="temGrupos"
      v-model="grupos"
      :title="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.GRUPOS')"
    />
    <div class="flex flex-col gap-2 sm:flex-row-reverse sm:justify-center">
      <Button
        class="min-h-11"
        :disabled="!periodoEscolhido"
        :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.CONTINUAR')"
        @click="emit('continuar')"
      />
      <Button
        class="min-h-11"
        variant="ghost"
        color="slate"
        :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.ESCOLHA.VOLTAR')"
        @click="emit('voltar')"
      />
    </div>
  </div>
</template>
