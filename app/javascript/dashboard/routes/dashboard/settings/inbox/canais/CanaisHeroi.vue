<script setup>
// #3614 — o topo escuro da tela, no desenho da casa (Agentes, Automações, Início): o nome da tela pequeno, a situação
// dos canais numa frase grande, uma linha de apoio e a ação. O canal que mais precisa da pessoa entra num cartão
// "Comece por aqui" logo abaixo, com o botão que resolve.
defineProps({
  frase: { type: String, required: true },
  // #3649: o nome pequeno em cima da frase. Na lista é "Canais de atendimento"; em Adicionar canal, o nome dessa tela.
  // #3651: nas telas de conectar, o tipo do canal (WhatsApp do celular), com o logo dele no slot `logo`.
  rotulo: { type: String, default: '' },
  // #3651: nas telas de conectar, o topo ocupa menos altura no celular: o que a pessoa tem de fazer fica mais perto.
  compacto: { type: Boolean, default: false },
  // #3850: no celular, a ação fica no canto de cima (o atalho "Conversas" do canal com problema): o rótulo de cima
  // quebra a linha antes de chegar nela.
  cantoReservado: { type: Boolean, default: false },
});
</script>

<template>
  <section
    data-heroi
    class="relative overflow-hidden text-white shadow-xl rounded-3xl bg-n-heroi ring-1 ring-inset ring-white/10 dark:bg-n-heroi-escuro md:px-10 md:py-10"
    :class="compacto ? 'px-5 py-5' : 'px-6 py-8'"
  >
    <span
      aria-hidden="true"
      class="absolute rounded-full pointer-events-none -end-16 -top-24 size-80 border-[3rem] border-n-blue-9 opacity-15"
    />
    <span
      aria-hidden="true"
      class="absolute rounded-full pointer-events-none end-32 -bottom-36 size-56 border-[2rem] border-n-blue-7 opacity-10"
    />
    <!-- No celular, a ação (Adicionar canal) vem depois do destaque: o conserto é o primeiro botão. -->
    <div
      class="relative flex flex-col"
      :class="compacto ? 'gap-4 md:gap-6' : 'gap-6'"
    >
      <div class="contents lg:flex lg:items-start lg:justify-between lg:gap-5">
        <div
          class="flex flex-col order-1 max-w-3xl gap-3 min-w-0 lg:order-none"
        >
          <!-- #3651: nas telas de conectar, o logo do canal vem no lugar do símbolo, junto do nome dele. -->
          <span
            class="inline-flex items-center text-sm font-semibold text-n-blue-6 dark:text-n-blue-11"
            :class="[
              $slots.logo ? 'gap-3' : 'gap-2',
              { 'pe-40 sm:pe-0': cantoReservado },
            ]"
          >
            <slot name="logo">
              <span
                class="i-lucide-messages-square size-4"
                aria-hidden="true"
              />
            </slot>
            {{ rotulo || $t('CANAIS_DE_ATENDIMENTO.TITULO') }}
          </span>
          <h1
            data-titulo-da-tela
            tabindex="-1"
            class="m-0 font-bold leading-tight tracking-tight text-white outline-none md:text-[2.5rem] text-balance"
            :class="
              compacto
                ? 'text-2xl sm:text-3xl md:leading-[2.75rem]'
                : 'text-3xl'
            "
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
          class="flex flex-wrap order-3 gap-3 shrink-0 lg:order-none"
          data-heroi-acao
        >
          <slot name="acao" />
        </div>
      </div>
      <div v-if="$slots.destaque" class="order-2 lg:order-none">
        <slot name="destaque" />
      </div>
    </div>
  </section>
</template>
