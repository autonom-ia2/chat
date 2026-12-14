<script setup>
// #3793 PR 5 — "Quem administra o Google / a Microsoft da empresa?": a própria pessoa (faz agora, com o passo a passo) ou
// outra (vai o pedido pronto). Duas opções grandes, de tocar com o dedo.
defineProps({
  pergunta: { type: String, required: true },
  // [{ valor, titulo, texto }]
  opcoes: { type: Array, required: true },
});
const escolha = defineModel({ type: String, default: '' });
</script>

<template>
  <fieldset data-escolha-de-quem class="flex flex-col gap-3 p-0 m-0 border-0">
    <legend class="mb-3 text-base font-semibold text-n-slate-12">
      {{ pergunta }}
    </legend>
    <label
      v-for="opcao in opcoes"
      :key="opcao.valor"
      :data-quem="opcao.valor"
      class="flex items-start gap-3 px-4 py-3 cursor-pointer min-h-14 rounded-2xl ring-1 ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
      :class="
        escolha === opcao.valor
          ? 'bg-n-blue-2 ring-n-blue-7'
          : 'bg-n-alpha-1 ring-n-weak hover:bg-n-alpha-2'
      "
    >
      <input
        v-model="escolha"
        type="radio"
        name="quem-administra"
        :value="opcao.valor"
        class="mt-1 size-4 accent-n-blue-9"
      />
      <span class="flex flex-col">
        <span class="text-base font-semibold text-n-slate-12">
          {{ opcao.titulo }}
        </span>
        <span class="text-sm text-n-slate-11">{{ opcao.texto }}</span>
      </span>
    </label>
  </fieldset>
</template>
