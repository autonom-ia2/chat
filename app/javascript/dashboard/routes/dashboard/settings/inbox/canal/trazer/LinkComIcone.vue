<script setup>
// #4012 — a ação discreta dos cartões de Trazer conversas: ícone e texto azul, com 44 px de altura para o dedo.
defineProps({
  rotulo: { type: String, required: true },
  icone: { type: String, default: '' },
  // Com destino, é um link; sem ele, um botão.
  para: { type: Object, default: null },
  // Um arquivo para baixar: o endereço dele e o nome com que é salvo.
  href: { type: String, default: '' },
  baixar: { type: String, default: '' },
});
</script>

<template>
  <component
    :is="para ? 'router-link' : href ? 'a' : 'button'"
    :to="para || undefined"
    v-bind="href ? { href, download: baixar, target: '_blank' } : {}"
    :type="para || href ? undefined : 'button'"
    class="inline-flex items-center self-start gap-1.5 px-2 -mx-2 text-sm font-semibold text-start rounded-lg min-h-11 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-60"
  >
    <span
      v-if="icone"
      class="size-4 shrink-0"
      :class="icone"
      aria-hidden="true"
    />
    {{ rotulo }}
  </component>
</template>
