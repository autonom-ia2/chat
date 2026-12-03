<script setup>
// #3323: quem entra pelo login único troca a senha lá, com o código que chega no próprio e-mail. A senha interna, que o
// e-mail do botão trocava, não serve para entrar. O administrador copia o passo a passo e manda para a pessoa.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Button from 'dashboard/components-next/button/Button.vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

const props = defineProps({
  name: { type: String, required: true },
  loginEmail: { type: String, required: true },
});

const { t } = useI18n();

const loginUrl = computed(() => {
  const url = new URL(
    window.chatwootConfig?.autonomiaSsoUrl || '/auth/autonomia',
    window.location.origin
  );
  url.searchParams.set('prompt', 'login');
  return url.toString();
});

const steps = computed(() => [
  t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.OPEN', { url: loginUrl.value }),
  t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.FORGOT'),
  t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.EMAIL', {
    email: props.loginEmail,
  }),
  t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.CODE'),
  t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.SIGN_IN'),
]);

const copySteps = async () => {
  const message = [
    t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.TITLE'),
    ...steps.value.map((step, index) => `${index + 1}. ${step}`),
  ].join('\n');

  try {
    await copyTextToClipboard(message);
    useAlert(t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.COPY_SUCCESS'));
  } catch {
    useAlert(t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.COPY_ERROR'));
  }
};
</script>

<template>
  <div
    data-testid="password_steps"
    class="w-full p-3 my-2 border rounded-lg border-n-weak bg-n-slate-2 text-n-slate-12"
  >
    <p class="mb-1 text-sm font-medium">
      {{ $t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.TITLE') }}
    </p>
    <p class="mb-3 text-sm text-n-slate-11">
      {{ $t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.DESC', { name }) }}
    </p>
    <ol class="text-sm list-decimal ps-5 text-n-slate-12">
      <li v-for="step in steps" :key="step" class="mb-1 break-words">
        {{ step }}
      </li>
    </ol>
    <Button
      slate
      type="button"
      class="mt-3"
      icon="i-lucide-copy"
      data-testid="copy_password_steps"
      :label="$t('AGENT_MGMT.EDIT.PASSWORD_RESET.LOGIN_STEPS.COPY')"
      @click.prevent="copySteps"
    />
  </div>
</template>
