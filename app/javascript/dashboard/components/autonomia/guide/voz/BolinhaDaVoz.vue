<script setup>
// A bolinha da barra (#4086): ondas quando ele fala, anel quando ouve, giro quando trabalha.
defineProps({
  ar: { type: String, required: true },
  icone: { type: String, default: '' },
  pequena: { type: Boolean, default: false },
});

// Escritos aqui, por inteiro: o Tailwind só acha as classes nos arquivos .vue desta pasta.
const ICONES = {
  mic: 'i-lucide-mic',
  'mic-off': 'i-lucide-mic-off',
  keyboard: 'i-lucide-keyboard',
  sparkles: 'i-lucide-sparkles',
};
const ONDAS = [
  { grande: 'h-2', pequena: 'h-1.5', atraso: '' },
  { grande: 'h-5', pequena: 'h-3', atraso: '[animation-delay:120ms]' },
  { grande: 'h-3.5', pequena: 'h-2.5', atraso: '[animation-delay:240ms]' },
  { grande: 'h-6', pequena: 'h-4', atraso: '[animation-delay:360ms]' },
];
</script>

<template>
  <span
    class="relative flex items-center justify-center rounded-full shrink-0 text-white"
    :class="[
      pequena ? 'size-8 gap-0.5' : 'size-12 gap-[3px]',
      ar === 'fala' || ar === 'ouve' ? 'bg-n-blue-9' : 'bg-white/15',
    ]"
    aria-hidden="true"
  >
    <template v-if="ar === 'fala'">
      <span
        v-for="onda in ONDAS"
        :key="onda.grande"
        class="rounded-sm bg-white motion-safe:animate-pulse"
        :class="[
          pequena ? `w-[3px] ${onda.pequena}` : `w-1 ${onda.grande}`,
          onda.atraso,
        ]"
      />
    </template>
    <span
      v-else
      :class="[ICONES[icone], pequena ? 'size-[1.125rem]' : 'size-6']"
    />
    <span
      v-if="ar === 'ouve'"
      class="absolute rounded-full border-n-blue-8 motion-safe:animate-pulse"
      :class="pequena ? '-inset-[3px] border-2' : '-inset-1.5 border-[3px]'"
    />
    <span
      v-else-if="ar === 'faz'"
      class="absolute rounded-full border-white/20 border-t-n-blue-8 border-r-n-blue-8 motion-safe:animate-spin"
      :class="pequena ? '-inset-[3px] border-2' : '-inset-1 border-4'"
    />
  </span>
</template>
