<script setup>
// #3614 — o topo escuro da tela, no desenho da casa (Agentes, Automações, Início): o nome da tela pequeno, a situação
// dos canais numa frase grande, uma linha de apoio e a ação. O canal que mais precisa da pessoa entra num cartão
// "Comece por aqui" logo abaixo, com o botão que resolve.
defineProps({
  frase: { type: String, required: true },
});
</script>

<template>
  <section
    data-heroi
    class="relative px-6 py-8 overflow-hidden text-white shadow-xl rounded-3xl bg-n-heroi ring-1 ring-inset ring-white/10 dark:bg-n-heroi-escuro md:px-10 md:py-10"
  >
    <span
      aria-hidden="true"
      class="absolute rounded-full pointer-events-none -end-16 -top-24 size-80 border-[3rem] border-n-blue-9 opacity-15"
    />
    <span
      aria-hidden="true"
      class="absolute rounded-full pointer-events-none end-32 -bottom-36 size-56 border-[2rem] border-n-blue-7 opacity-10"
    />
    <div class="relative flex flex-col gap-6">
      <div
        class="flex flex-wrap items-start justify-between gap-5 lg:flex-nowrap"
      >
        <div class="flex flex-col max-w-3xl gap-3 min-w-0">
          <span
            class="inline-flex items-center gap-2 text-sm font-semibold text-n-blue-6 dark:text-n-blue-11"
          >
            <span class="i-lucide-messages-square size-4" aria-hidden="true" />
            {{ $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
          </span>
          <h1
            data-titulo-da-tela
            tabindex="-1"
            class="m-0 text-3xl font-bold leading-tight tracking-tight text-white outline-none md:text-[2.5rem] text-balance"
          >
            {{ frase }}
          </h1>
          <div
            v-if="$slots.apoio"
            class="flex flex-col gap-1 text-white/75 [&>p]:m-0 [&>p]:text-base [&>p]:leading-relaxed md:[&>p]:text-lg"
            data-heroi-apoio
          >
            <slot name="apoio" />
          </div>
        </div>
        <div
          v-if="$slots.acao"
          class="flex flex-wrap gap-3 shrink-0"
          data-heroi-acao
        >
          <slot name="acao" />
        </div>
      </div>
      <slot name="destaque" />
    </div>
  </section>
</template>
