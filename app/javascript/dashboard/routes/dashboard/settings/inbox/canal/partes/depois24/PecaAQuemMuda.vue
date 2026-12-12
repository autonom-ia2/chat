<script setup>
// #3791 — onde o dono tem um botão de mudar (conectar, conectar de novo), quem só vê lê a quem pedir, pelo nome: o mesmo
// nome do aviso do cabeçalho da parte, que traz o "Escrever para…".
import { useQuemMudaOCanal } from './soPodeVerOCanal';

defineProps({
  // a chave em CANAL_24H.SO_VER, com o {nomes}
  chave: { type: String, required: true },
});
const nomes = useQuemMudaOCanal();
</script>

<template>
  <p
    data-peca-a-quem-muda
    class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
  >
    <span
      class="i-lucide-lock size-4 shrink-0 mt-0.5 text-n-slate-11"
      aria-hidden="true"
    />
    <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
    {{ $t(`CANAL_24H.SO_VER.${chave}`, { nomes }) }}
  </p>
</template>
