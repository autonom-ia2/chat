<script setup>
import { computed, nextTick, onMounted, ref } from 'vue';
import { useNow } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import FormInput from 'v3/components/Form/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import InvitedEmail from './InvitedEmail.vue';
import {
  checkEmailProof,
  sendEmailCode,
  verifyEmailCode,
} from '../invitationApi';

const props = defineProps({
  token: { type: String, required: true },
  authApiBaseUrl: { type: String, required: true },
  email: { type: String, default: '' },
  // The person left to read the e-mail and came back: the code that is there still works.
  codePending: { type: Boolean, default: false },
  resendInSeconds: { type: Number, default: 0 },
});

const emit = defineEmits(['verified', 'existingLogin', 'refused']);

const CODE_LENGTH = 6;
const STEPS = {
  ASK: 'ask',
  CODE: 'code',
  EXPIRED: 'expired',
  ATTEMPTS: 'attempts',
};
const DEAD_CODE_STEPS = {
  EMAIL_CODE_EXPIRED: STEPS.EXPIRED,
  EMAIL_CODE_ATTEMPTS: STEPS.ATTEMPTS,
};
const REFUSED_INVITATION = ['INVITATION_NOT_FOUND', 'INVITATION_EXPIRED'];

const { t } = useI18n();
const now = useNow({ interval: 1000 });

const step = ref(props.codePending ? STEPS.CODE : STEPS.ASK);
const digits = ref('');
const sentAgain = ref(false);
const isSending = ref(false);
const isVerifying = ref(false);
const sendError = ref('');
const codeError = ref('');
const resendAt = ref(Date.now() + props.resendInSeconds * 1000);
const root = ref(null);

// Keeps a pasted "418 205" whole.
const code = computed({
  get: () => digits.value,
  set: value => {
    codeError.value = '';
    digits.value = [...String(value)]
      .filter(character => character >= '0' && character <= '9')
      .slice(0, CODE_LENGTH)
      .join('');
  },
});

const secondsToResend = computed(() =>
  Math.max(0, Math.ceil((resendAt.value - now.value.getTime()) / 1000))
);

const resendLabel = computed(() =>
  secondsToResend.value
    ? t('ACCEPT_INVITATION.EMAIL_CODE.RESEND_IN', {
        seconds: secondsToResend.value,
      })
    : t('ACCEPT_INVITATION.EMAIL_CODE.RESEND')
);

const canVerify = computed(
  () =>
    digits.value.length === CODE_LENGTH &&
    !isVerifying.value &&
    !isSending.value
);

const focusOn = selector =>
  nextTick(() => root.value?.querySelector(selector)?.focus());

// The model already dropped what is not a digit; the field only follows by itself when the model changes.
const showOnlyDigits = event => {
  event.target.value = digits.value;
};

const openCode = resendInSeconds => {
  resendAt.value = Date.now() + resendInSeconds * 1000;
  code.value = '';
  step.value = STEPS.CODE;
  focusOn('input');
};

// The answer got lost on the way, but the code may be in the mailbox already.
const openCodeThatWasSent = async () => {
  if (step.value === STEPS.CODE) return false;
  try {
    const { ok, payload } = await checkEmailProof(props.authApiBaseUrl, {
      token: props.token,
    });
    if (!ok || !payload.codePending) return false;
    openCode(payload.resendInSeconds);
    return true;
  } catch {
    return false;
  }
};

const leavesThisStep = errorCode => {
  if (errorCode === 'EXISTING_USER_LOGIN_REQUIRED') {
    emit('existingLogin');
    return true;
  }
  if (REFUSED_INVITATION.includes(errorCode)) {
    emit('refused', errorCode);
    return true;
  }
  return false;
};

const send = async () => {
  if (isSending.value || isVerifying.value) return;
  isSending.value = true;
  sendError.value = '';
  try {
    const response = await sendEmailCode(props.authApiBaseUrl, props.token);
    if (response.ok) {
      sentAgain.value = step.value !== STEPS.ASK;
      openCode(response.payload.resendInSeconds);
    } else if (!leavesThisStep(response.code)) {
      sendError.value =
        response.code === 'EMAIL_CODE_LIMIT'
          ? t('ACCEPT_INVITATION.EMAIL_CODE.LIMIT')
          : t('ACCEPT_INVITATION.EMAIL_CODE.SEND_ERROR');
    }
  } catch {
    if (!(await openCodeThatWasSent())) {
      sendError.value = t('ACCEPT_INVITATION.EMAIL_CODE.SEND_ERROR');
    }
  } finally {
    isSending.value = false;
  }
};

const verify = async () => {
  if (!canVerify.value) return;
  isVerifying.value = true;
  sendError.value = '';
  codeError.value = '';
  try {
    const response = await verifyEmailCode(props.authApiBaseUrl, {
      token: props.token,
      code: digits.value,
    });
    if (response.ok) {
      emit('verified', response.payload.emailProof);
    } else if (DEAD_CODE_STEPS[response.code]) {
      step.value = DEAD_CODE_STEPS[response.code];
      focusOn('h1');
    } else if (!leavesThisStep(response.code)) {
      codeError.value =
        response.code === 'EMAIL_CODE_INVALID'
          ? t('ACCEPT_INVITATION.EMAIL_CODE.WRONG')
          : t('ACCEPT_INVITATION.EMAIL_CODE.VERIFY_ERROR');
      focusOn('input');
    }
  } catch {
    codeError.value = t('ACCEPT_INVITATION.EMAIL_CODE.VERIFY_ERROR');
  } finally {
    isVerifying.value = false;
  }
};

onMounted(() => {
  if (step.value === STEPS.CODE) focusOn('input');
});
</script>

<template>
  <div ref="root" :data-testid="`email_code_${step}`">
    <template v-if="step === STEPS.ASK">
      <h1
        tabindex="-1"
        class="text-2xl font-medium tracking-tight outline-none text-n-slate-12"
      >
        {{ $t('ACCEPT_INVITATION.EMAIL_CODE.ASK.TITLE') }}
      </h1>
      <InvitedEmail
        keypath="ACCEPT_INVITATION.EMAIL_CODE.ASK.DESCRIPTION"
        :email="email"
      />
      <NextButton
        lg
        type="button"
        data-testid="email_code_send"
        class="w-full mt-6"
        :label="$t('ACCEPT_INVITATION.EMAIL_CODE.SEND')"
        :disabled="isSending"
        :is-loading="isSending"
        @click="send"
      />
      <p class="mt-4 mb-0 text-sm leading-6 text-n-slate-11">
        {{ $t('ACCEPT_INVITATION.EMAIL_CODE.ASK.WRONG_EMAIL') }}
      </p>
    </template>

    <form v-else-if="step === STEPS.CODE" novalidate @submit.prevent="verify">
      <h1
        tabindex="-1"
        class="text-2xl font-medium tracking-tight outline-none text-n-slate-12"
      >
        {{ $t('ACCEPT_INVITATION.EMAIL_CODE.CODE.TITLE') }}
      </h1>
      <InvitedEmail
        :keypath="
          sentAgain
            ? 'ACCEPT_INVITATION.EMAIL_CODE.CODE.SENT_AGAIN'
            : 'ACCEPT_INVITATION.EMAIL_CODE.CODE.DESCRIPTION'
        "
        :email="email"
        aria-live="polite"
      />
      <div class="mt-6">
        <FormInput
          id="email_code"
          v-model="code"
          name="email_code"
          inputmode="numeric"
          autocomplete="one-time-code"
          class="!mb-0 min-h-11 !text-xl tracking-widest"
          :label="$t('ACCEPT_INVITATION.EMAIL_CODE.CODE.LABEL')"
          :placeholder="$t('ACCEPT_INVITATION.EMAIL_CODE.CODE.PLACEHOLDER')"
          :has-error="Boolean(codeError)"
          :aria-invalid="Boolean(codeError)"
          aria-describedby="email_code_error"
          @input="showOnlyDigits"
        />
        <p
          v-if="codeError"
          id="email_code_error"
          role="alert"
          class="mt-1.5 mb-0 text-sm leading-tight text-n-ruby-11"
        >
          {{ codeError }}
        </p>
      </div>
      <NextButton
        lg
        type="submit"
        data-testid="email_code_verify"
        class="w-full mt-6"
        :label="$t('ACCEPT_INVITATION.EMAIL_CODE.VERIFY')"
        :disabled="!canVerify"
        :is-loading="isVerifying"
      />
      <NextButton
        lg
        ghost
        type="button"
        data-testid="email_code_resend"
        class="w-full mt-2"
        :label="resendLabel"
        :disabled="Boolean(secondsToResend) || isSending || isVerifying"
        :is-loading="isSending"
        @click="send"
      />
    </form>

    <template v-else>
      <h1
        tabindex="-1"
        class="text-2xl font-medium tracking-tight outline-none text-n-slate-12"
      >
        {{
          step === STEPS.EXPIRED
            ? $t('ACCEPT_INVITATION.EMAIL_CODE.EXPIRED.TITLE')
            : $t('ACCEPT_INVITATION.EMAIL_CODE.ATTEMPTS.TITLE')
        }}
      </h1>
      <p class="mt-3 mb-0 text-base leading-6 text-n-slate-11">
        {{
          step === STEPS.EXPIRED
            ? $t('ACCEPT_INVITATION.EMAIL_CODE.EXPIRED.DESCRIPTION')
            : $t('ACCEPT_INVITATION.EMAIL_CODE.ATTEMPTS.DESCRIPTION')
        }}
      </p>
      <NextButton
        lg
        type="button"
        data-testid="email_code_send"
        class="w-full mt-6"
        :label="$t('ACCEPT_INVITATION.EMAIL_CODE.RESEND')"
        :disabled="isSending"
        :is-loading="isSending"
        @click="send"
      />
    </template>

    <p
      v-if="sendError"
      role="alert"
      data-testid="email_code_send_error"
      class="mt-4 mb-0 text-sm leading-6 text-n-ruby-11"
    >
      {{ sendError }}
    </p>
  </div>
</template>
