<script setup>
// #3614 — o ícone colorido do canal: o logo da marca quando existe; senão o desenho do canal sobre a cor do tipo.
import { computed, toRef } from 'vue';
import ChannelIcon from 'next/icon/ChannelIcon.vue';
import { useChannelBrandIcon } from 'next/icon/provider';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const props = defineProps({
  caixa: { type: Object, required: true },
});

const logo = useChannelBrandIcon(toRef(props, 'caixa'));
const temLogo = computed(() => Boolean(logo.value));

const TOM_POR_CANAL = {
  [INBOX_TYPES.EMAIL]: 'bg-n-blue-3 text-n-blue-11',
  [INBOX_TYPES.WEB]: 'bg-n-iris-3 text-n-iris-11',
  [INBOX_TYPES.API]: 'bg-n-slate-3 text-n-slate-11',
  [INBOX_TYPES.TWILIO]: 'bg-n-ruby-3 text-n-ruby-11',
  [INBOX_TYPES.SMS]: 'bg-n-teal-3 text-n-teal-11',
};
const tom = computed(() =>
  temLogo.value
    ? 'bg-n-solid-1 border border-n-weak'
    : TOM_POR_CANAL[props.caixa.channel_type] || 'bg-n-slate-3 text-n-slate-11'
);
</script>

<template>
  <span
    class="grid size-11 shrink-0 place-items-center rounded-xl"
    :class="tom"
    aria-hidden="true"
  >
    <ChannelIcon :inbox="caixa" use-brand-icon class="size-6" />
  </span>
</template>
