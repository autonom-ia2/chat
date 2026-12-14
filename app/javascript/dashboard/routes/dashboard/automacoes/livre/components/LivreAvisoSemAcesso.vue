<script setup>
// #3477 — quem ligou a automação não pode ver um valor protegido que uma
// condição usa (os Anúncios da Meta, os valores de venda): a condição dá "não"
// e, no "Só se" do gatilho, a automação nem começa, sem deixar nada no
// histórico. Diz isso aqui e o único caminho: quem tem a permissão liga a
// automação de novo.
defineProps({
  // ['anuncio_de_origem', 'valor_de_venda'], do servidor (SemAcessoAoValor).
  tipos: { type: Array, required: true },
});

const P = 'AUTOMACAO_LIVRE.SEM_ACESSO';
</script>

<template>
  <div
    data-aviso-sem-acesso
    role="status"
    class="flex flex-col gap-2 p-4 text-[0.9375rem] rounded-2xl bg-n-amber-3 text-n-amber-12"
  >
    <p class="flex items-center gap-2 mb-0 font-semibold">
      <span class="i-lucide-eye-off size-5 shrink-0" aria-hidden="true" />
      {{ $t(`${P}.TITULO`) }}
    </p>
    <p v-for="tipo in tipos" :key="tipo" class="mb-0">
      {{ $t(`${P}.${tipo.toUpperCase()}`) }}
    </p>
    <p class="mb-0 font-semibold">{{ $t(`${P}.O_QUE_FAZER`) }}</p>
  </div>
</template>
