<script setup>
import { computed } from 'vue';
import { I18nT } from 'vue-i18n';

// Says the sentence with the invited e-mail when the Auth told us which one it is, and without it otherwise.
const props = defineProps({
  keypath: { type: String, required: true },
  email: { type: String, default: '' },
});

const message = computed(
  () => `${props.keypath}.${props.email ? 'WITH_EMAIL' : 'WITHOUT_EMAIL'}`
);
</script>

<template>
  <I18nT
    :keypath="message"
    tag="p"
    scope="global"
    class="mt-3 mb-0 text-base leading-6 text-n-slate-11"
  >
    <template #email>
      <span class="font-medium break-words text-n-slate-12">{{ email }}</span>
    </template>
  </I18nT>
</template>
