<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { iconeDoTipo } from '../../carteira/tiposDeSeguro';
import { useIdioma } from '../../ficha/idioma';
import { oportunidadeDe } from '../../fonte/gruposDeOportunidade';

// #4144 — "Ofereça mais um seguro", na aba Seguros: um cartão por oportunidade,
// com quantas pessoas são. Tocar abre a lista só com elas, de onde saem a
// campanha e os cards. Só aparece oportunidade com gente; sem nenhuma, a peça
// não existe. No celular os cartões rolam de lado, para a lista de seguros
// continuar perto.
const props = defineProps({
  // [{ id, pessoas }], na ordem do servidor (resumo da carteira).
  oportunidades: { type: Array, default: () => [] },
});
const emit = defineEmits(['ver']);

const { t } = useI18n();
const idioma = useIdioma();

const cartoes = computed(() =>
  props.oportunidades
    .map(({ id, pessoas }) => ({ ...oportunidadeDe(id), id, pessoas }))
    .filter(({ cartao, pessoas }) => cartao && pessoas > 0)
    .map(({ id, cartao, falta, pessoas }) => ({
      id,
      icone: iconeDoTipo(falta),
      numero: pessoas.toLocaleString(idioma.value),
      quem: t('RELACIONAMENTOS_OPORTUNIDADES.CLIENTES', pessoas),
      texto: t(cartao, pessoas),
    }))
);
</script>

<template>
  <section
    v-if="cartoes.length"
    data-carteira="oportunidades"
    aria-labelledby="oportunidades-titulo"
    class="flex flex-col min-w-0 gap-3"
  >
    <h2
      id="oportunidades-titulo"
      class="m-0 text-lg font-semibold tracking-tight text-n-slate-12"
    >
      {{ t('RELACIONAMENTOS_OPORTUNIDADES.TITULO') }}
    </h2>
    <ul
      class="flex gap-4 p-0 px-5 pb-1 m-0 -mx-5 overflow-x-auto list-none snap-x scroll-px-5 [scrollbar-width:none] md:p-0 md:m-0 md:grid md:grid-cols-[repeat(auto-fill,minmax(12rem,1fr))] md:overflow-visible"
    >
      <li
        v-for="cartao in cartoes"
        :key="cartao.id"
        class="w-56 snap-start shrink-0 md:w-auto md:min-w-0"
      >
        <button
          type="button"
          :data-oportunidade="cartao.id"
          class="relative flex flex-col items-start w-full h-full gap-1 p-4 transition-shadow rounded-2xl text-start bg-n-solid-1 ring-1 ring-inset ring-n-weak hover:shadow-md hover:ring-n-slate-6 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
          @click="emit('ver', cartao.id)"
        >
          <span class="flex items-center justify-between w-full gap-2">
            <span class="text-base whitespace-nowrap text-n-slate-11">
              <strong
                class="text-2xl font-bold leading-none tabular-nums text-n-slate-12"
                >{{ cartao.numero }}</strong
              >
              {{ cartao.quem }}
            </span>
            <span
              aria-hidden="true"
              class="size-5 shrink-0 text-n-blue-11"
              :class="cartao.icone"
            />
          </span>
          <span class="text-sm leading-snug text-n-slate-12">
            {{ cartao.texto }}
          </span>
          <span
            class="inline-flex items-center gap-2 pt-1 mt-auto text-sm font-medium text-n-blue-11"
          >
            {{ t('RELACIONAMENTOS_OPORTUNIDADES.VER_CLIENTES') }}
            <span
              aria-hidden="true"
              class="i-lucide-arrow-right size-4 rtl:rotate-180"
            />
          </span>
        </button>
      </li>
    </ul>
  </section>
</template>
