<script setup>
import { computed, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Button from 'dashboard/components-next/button/Button.vue';
import ComOGuia from './com-guia/ComOGuia.vue';
import { contaQueFazSozinha } from './com-guia/jeitoDeFazer';
import FirstSteps from './FirstSteps.vue';

// #4087 — a porta dos Primeiros passos: com primeiros_passos_conversados
// ligada, o Guia monta a empresa conversando; desligada, a lista de sempre.
// Montar a conta é do administrador: os colegas ficam com a lista deles, curta.
const props = defineProps({
  // Em Conversas, enquanto não há canal: leva para a tela inteira.
  naConversa: { type: Boolean, default: false },
});

const { t } = useI18n();
const router = useRouter();
const { accountId, accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const { isAdmin } = useAdmin();

const ligada = computed(
  () =>
    isAdmin.value &&
    isCloudFeatureEnabled(FEATURE_FLAGS.PRIMEIROS_PASSOS_CONVERSADOS)
);
const sozinha = computed(() => contaQueFazSozinha.value === accountId.value);
const levar = computed(
  () => ligada.value && !sozinha.value && props.naConversa
);

const fazerSozinha = () => {
  contaQueFazSozinha.value = accountId.value;
};
const fazerComOGuia = () => {
  contaQueFazSozinha.value = null;
  if (props.naConversa) router.push(accountScopedRoute('first_steps'));
};

onMounted(() => {
  if (levar.value) router.replace(accountScopedRoute('first_steps'));
});
</script>

<template>
  <FirstSteps v-if="!ligada" />
  <div v-else-if="sozinha" class="flex h-full w-full flex-col">
    <div class="mx-auto flex w-full max-w-4xl shrink-0 justify-end px-4 pt-4">
      <Button
        lg
        faded
        icon="i-lucide-sparkles"
        :label="t('ONBOARDING_TRAIL.COM_GUIA.FAZER_COM_O_GUIA')"
        @click="fazerComOGuia"
      />
    </div>
    <FirstSteps class="min-h-0 flex-1" />
  </div>
  <ComOGuia v-else-if="!naConversa" @sozinha="fazerSozinha" />
</template>
