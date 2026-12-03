<script setup>
import NextButton from 'dashboard/components-next/button/Button.vue';
import InvitedEmail from './InvitedEmail.vue';

defineProps({
  email: { type: String, default: '' },
});

defineEmits(['signIn']);
</script>

<template>
  <div data-testid="existing_login">
    <h1
      tabindex="-1"
      class="text-2xl font-medium tracking-tight outline-none text-n-slate-12"
    >
      {{ $t('ACCEPT_INVITATION.EXISTING_LOGIN.TITLE') }}
    </h1>
    <InvitedEmail
      keypath="ACCEPT_INVITATION.EXISTING_LOGIN.DESCRIPTION"
      :email="email"
    />
    <div class="mt-4 text-n-slate-11">
      <p class="mb-0 text-base font-medium leading-6 text-n-slate-12">
        {{ $t('ACCEPT_INVITATION.HELP.FORGOT_PASSWORD') }}
      </p>
      <p class="mb-0 text-base leading-6">
        {{ $t('ACCEPT_INVITATION.HELP.FORGOT_PASSWORD_ANSWER') }}
      </p>
    </div>
    <NextButton
      lg
      type="button"
      data-testid="existing_login_sign_in"
      class="w-full mt-6"
      :label="$t('ACCEPT_INVITATION.HELP.SIGN_IN')"
      @click="$emit('signIn')"
    />
  </div>
</template>
