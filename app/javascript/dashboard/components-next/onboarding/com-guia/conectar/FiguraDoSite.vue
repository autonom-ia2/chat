<script setup>
// O desenho de um site de fora, com o botão que a pessoa vai tocar lá.
defineProps({
  endereco: { type: String, required: true },
  botao: { type: String, required: true },
  descricao: { type: String, required: true },
});
</script>

<template>
  <div
    role="img"
    :aria-label="descricao"
    class="overflow-hidden rounded-xl border border-n-weak bg-n-solid-1 dark:border-n-strong dark:bg-n-solid-2"
  >
    <p
      class="mb-0 flex h-8 items-center gap-1 bg-n-slate-3 px-3 text-[0.8125rem] text-n-slate-11 max-md:baixa:hidden"
    >
      <span
        v-for="ponto in 3"
        :key="ponto"
        class="size-2 rounded-full bg-n-slate-6"
      />
      <span class="ms-2">{{ endereco }}</span>
    </p>
    <div class="grid justify-items-start gap-3 p-4 pb-8 md:p-6 md:pb-8">
      <span class="h-2 w-[70%] rounded bg-n-slate-3 max-md:baixa:hidden" />
      <span class="h-2 w-1/2 rounded bg-n-slate-3 max-md:hidden" />
      <span
        class="relative mt-1 rounded-lg bg-[#1c2024] px-4 py-2 text-[0.9375rem] font-medium text-white outline outline-[3px] outline-offset-2 outline-[#ff7a4d]"
      >
        {{ botao }}
        <svg
          width="26"
          height="30"
          viewBox="0 0 26 30"
          class="absolute -bottom-5 -right-4"
        >
          <path
            d="M3 2 L23 17 L13.5 18.5 L9 27.5 Z"
            class="fill-[#ff7a4d] stroke-white"
            stroke-width="2.5"
            stroke-linejoin="round"
          />
        </svg>
      </span>
    </div>
  </div>
</template>
