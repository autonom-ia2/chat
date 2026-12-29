<script setup>
import { useRouter } from 'vue-router';
const props = defineProps({
  backUrl: {
    type: [String, Object],
    default: '',
  },
  buttonLabel: {
    type: String,
    default: '',
  },
  compact: {
    type: Boolean,
    default: false,
  },
  // #4260: no topo da conversa, no celular, só a seta: a palavra tomava o lugar do nome do contato.
  soSetaNoCelular: {
    type: Boolean,
    default: false,
  },
});

const router = useRouter();
const goBack = () => {
  if (props.backUrl !== '') {
    router.push(props.backUrl);
  } else {
    router.go(-1);
  }
};

const buttonStyleClass = props.compact ? 'text-sm' : 'text-base';
</script>

<template>
  <button
    class="flex items-center p-0 font-normal cursor-pointer text-n-slate-11"
    :class="[
      buttonStyleClass,
      { 'justify-center flex-shrink-0 size-11 md:size-auto': soSetaNoCelular },
    ]"
    :aria-label="soSetaNoCelular ? buttonLabel : undefined"
    @click.capture="goBack"
  >
    <template v-if="soSetaNoCelular">
      <i class="i-lucide-arrow-left text-xl md:hidden" />
      <i class="hidden i-lucide-chevron-left -ml-1 text-lg md:block" />
      <span class="hidden md:inline">{{ $t('GENERAL_SETTINGS.BACK') }}</span>
    </template>
    <template v-else>
      <i class="i-lucide-chevron-left -ml-1 text-lg" />
      {{ buttonLabel || $t('GENERAL_SETTINGS.BACK') }}
    </template>
  </button>
</template>
