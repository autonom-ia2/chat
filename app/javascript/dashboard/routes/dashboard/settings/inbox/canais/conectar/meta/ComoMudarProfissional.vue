<script setup>
// #3911 — "Como mudar para profissional": nasce fechado, e aberto mostra os três toques no aplicativo do Instagram. O
// Instagram só libera as mensagens de perfil profissional (de empresa ou de criador).
import { ref, useId } from 'vue';
import { I18nT } from 'vue-i18n';

const aberto = ref(false);
const id = useId();
</script>

<template>
  <div data-como-mudar class="flex flex-col gap-3">
    <button
      type="button"
      data-abrir-como-mudar
      :aria-expanded="aberto"
      :aria-controls="id"
      class="inline-flex items-center self-start gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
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
        class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-decimal ps-6 text-n-slate-12"
      >
        <li>{{ $t('CONECTAR_META.INSTAGRAM.COMO.FOTO') }}</li>
        <li>
          <I18nT keypath="CONECTAR_META.INSTAGRAM.COMO.MENU" tag="span">
            <template #lugar>
              <strong class="font-semibold">
                {{ $t('CONECTAR_META.INSTAGRAM.COMO.MENU_LUGAR') }}
              </strong>
            </template>
          </I18nT>
        </li>
        <li>
          <I18nT keypath="CONECTAR_META.INSTAGRAM.COMO.MUDAR" tag="span">
            <template #lugar>
              <strong class="font-semibold">
                {{ $t('CONECTAR_META.INSTAGRAM.COMO.MUDAR_LUGAR') }}
              </strong>
            </template>
          </I18nT>
        </li>
      </ol>
    </div>
  </div>
</template>
