<script setup>
import { computed, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { textoDoDestaque } from './destaqueNoMenu';

// #3719 PR 4 — o cartão "Destaque no menu" (ver destaqueNoMenu.js). O título, o texto e o botão são os que o Rodrigo
// escreveu no aviso da plataforma; o botão leva à oferta do agente, e o X esconde só para esta pessoa.
const props = defineProps({
  destaque: { type: Object, required: true },
  destino: { type: [Object, String], required: true },
  tema: { type: Object, required: true },
});

const emit = defineEmits(['fechar', 'navegou']);

const { t } = useI18n();
const idDoTitulo = `destaque-${useId()}`;
const texto = computed(() => textoDoDestaque(props.destaque));
</script>

<template>
  <section
    data-destaque-no-menu
    :aria-labelledby="idDoTitulo"
    class="relative grid gap-2 mt-4 mx-0.5 me-2 p-3.5 rounded-2xl border"
    :class="tema.cartao"
  >
    <div class="flex items-start justify-between gap-2">
      <span
        class="rounded-full px-2 py-0.5 text-xs font-semibold leading-4"
        :class="tema.pilulaVerde"
      >
        {{ t('FORK_SIDEBAR.DESTAQUE.NOVO') }}
      </span>
      <button
        type="button"
        data-fechar-destaque
        class="grid -mt-2.5 -me-2.5 size-11 shrink-0 place-items-center rounded-xl transition-colors duration-150 motion-reduce:transition-none"
        :class="[tema.foco, tema.cartaoFechar]"
        :aria-label="t('FORK_SIDEBAR.DESTAQUE.FECHAR')"
        @click="emit('fechar', destaque.id)"
      >
        <span class="i-lucide-x size-4" aria-hidden="true" />
      </button>
    </div>
    <h2
      :id="idDoTitulo"
      class="m-0 -mt-1 text-[0.9375rem] font-semibold leading-5"
      :class="tema.cartaoTitulo"
    >
      {{ destaque.title }}
    </h2>
    <p
      v-if="texto"
      class="m-0 text-sm leading-5"
      :class="tema.cartaoTexto"
    >
      {{ texto }}
    </p>
    <RouterLink v-slot="{ href, navigate }" :to="destino" custom>
      <a
        :href="href"
        data-destaque-botao
        class="grid mt-1 px-3 text-[0.9375rem] font-semibold rounded-xl min-h-11 place-items-center transition-colors duration-150 motion-reduce:transition-none"
        :class="[tema.foco, tema.cartaoBotao]"
        @click="
          navigate($event);
          emit('navegou');
        "
      >
        {{ destaque.botao }}
      </a>
    </RouterLink>
  </section>
</template>
