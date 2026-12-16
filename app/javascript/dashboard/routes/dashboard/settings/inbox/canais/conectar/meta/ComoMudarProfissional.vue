<script setup>
// #3911 — "Como mudar para profissional": nasce fechado, e aberto mostra os três toques no aplicativo do Instagram. O
// Instagram só libera as mensagens de perfil profissional (de empresa ou de criador).
import { ref, useId } from 'vue';
import { I18nT } from 'vue-i18n';

const aberto = ref(false);
const id = useId();
// Os mesmos círculos numerados dos passos do começo: um jeito só de numerar na tela.
const PASSOS = [
  { chave: 'FOTO' },
  { chave: 'MENU', lugar: 'MENU_LUGAR' },
  { chave: 'MUDAR', lugar: 'MUDAR_LUGAR' },
];
</script>

<template>
  <div data-como-mudar class="flex flex-col gap-3">
    <button
      type="button"
      data-abrir-como-mudar
      :aria-expanded="aberto"
      :aria-controls="id"
      class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold text-start underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      @click="aberto = !aberto"
    >
      {{ $t('CONECTAR_META.INSTAGRAM.COMO.BOTAO') }}
      <span
        class="size-5"
        :class="aberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        aria-hidden="true"
      />
    </button>
    <div v-if="aberto" :id="id" class="flex flex-col gap-3">
      <p class="m-0 text-base leading-relaxed text-n-slate-12">
        {{ $t('CONECTAR_META.INSTAGRAM.COMO.GRATIS') }}
      </p>
      <ol
        class="flex flex-col gap-3 p-0 m-0 text-base leading-relaxed list-none text-n-slate-12"
      >
        <li
          v-for="(passo, indice) in PASSOS"
          :key="passo.chave"
          class="flex items-start gap-3"
        >
          <span
            class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-alpha-2 text-n-slate-12 ring-1 ring-inset ring-n-slate-6"
            aria-hidden="true"
          >
            {{ indice + 1 }}
          </span>
          <span class="pt-0.5">
            <I18nT
              :keypath="`CONECTAR_META.INSTAGRAM.COMO.${passo.chave}`"
              tag="span"
            >
              <template v-if="passo.lugar" #lugar>
                <strong class="font-semibold">
                  {{ $t(`CONECTAR_META.INSTAGRAM.COMO.${passo.lugar}`) }}
                </strong>
              </template>
            </I18nT>
          </span>
        </li>
      </ol>
    </div>
  </div>
</template>
