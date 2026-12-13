<script setup>
// #3614 — o logo do canal como na tela de Agentes: o logo colorido da marca (WhatsApp, Instagram, Gmail…) num quadrado
// neutro. Canal sem logo de marca (chat do site, API, SMS) leva o símbolo cinza no mesmo quadrado.
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';

defineProps({
  caixa: { type: Object, required: true },
  grande: { type: Boolean, default: false },
  // #3776: na faixa enxuta do topo do canal, um pouco menor no celular.
  pequeno: { type: Boolean, default: false },
  // No fundo escuro do topo da tela, o quadrado é branco para o logo aparecer.
  noEscuro: { type: Boolean, default: false },
  // #3649: o canal sem logo de marca (chat do site, SMS, ligações) pode trazer o próprio símbolo cinza.
  icone: { type: String, default: '' },
});
</script>

<template>
  <span
    class="grid shrink-0 place-items-center rounded-xl"
    :class="[
      { 'size-14': grande, 'size-10 sm:size-12': pequeno },
      grande || pequeno ? '' : 'size-12',
      noEscuro
        ? 'bg-white text-n-slate-11'
        : 'bg-n-alpha-2 text-n-slate-11 ring-1 ring-inset ring-n-weak',
    ]"
    aria-hidden="true"
  >
    <span
      v-if="icone"
      :class="[icone, grande ? 'size-8' : 'size-6']"
      data-icone-do-canal
    />
    <ChannelIcon
      v-else
      :inbox="caixa"
      use-brand-icon
      :class="grande ? 'size-8' : 'size-6'"
    />
  </span>
</template>
