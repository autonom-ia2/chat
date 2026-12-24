<script setup>
import { useI18n } from 'vue-i18n';
import ActionButton from '../../public_booking_v2/components/ActionButton.vue';

// Uma tela de um passo só: o que aconteceu, em uma frase, e o botão que resolve. `falar` é a segunda saída, quando há.
defineProps({
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  texto: { type: String, default: '' },
  botao: { type: String, default: '' },
  iconeDoBotao: { type: String, default: '' },
  href: { type: String, default: '' },
  ocupado: { type: Boolean, default: false },
  falar: { type: String, default: '' },
});
defineEmits(['acao']);

const { t } = useI18n();
</script>

<template>
  <section
    data-recado
    class="flex flex-col items-center gap-6 rounded-2xl border border-solid border-bk-line bg-bk-card p-4 text-center shadow-sm md:p-6"
  >
    <span
      aria-hidden="true"
      class="flex size-14 items-center justify-center rounded-full bg-bk-inset text-[var(--brand)]"
    >
      <span class="size-7" :class="icone" />
    </span>
    <div class="flex flex-col gap-2">
      <h1
        class="m-0 text-balance text-2xl font-bold leading-tight text-bk-strong"
      >
        {{ titulo }}
      </h1>
      <p v-if="texto" class="m-0 text-balance text-base text-bk-medium">
        {{ texto }}
      </p>
    </div>
    <div v-if="botao || falar" class="flex w-full flex-col gap-3">
      <ActionButton
        v-if="botao"
        :href="href"
        :disabled="ocupado"
        @click="$emit('acao')"
      >
        <span
          v-if="iconeDoBotao"
          class="size-6"
          :class="iconeDoBotao"
          aria-hidden="true"
        />
        {{ botao }}
      </ActionButton>
      <ActionButton
        v-if="falar"
        :href="falar"
        variant="secondary"
        class="!py-2.5"
        external
      >
        <span class="i-ri-whatsapp-line size-6" aria-hidden="true" />
        {{ t('MEUS_SEGUROS.FALAR') }}
      </ActionButton>
    </div>
  </section>
</template>
