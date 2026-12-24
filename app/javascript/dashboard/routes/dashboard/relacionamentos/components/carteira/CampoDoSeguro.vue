<script setup>
import { computed } from 'vue';

// #2897 — um campo de texto (ou de data) do formulário do seguro: rótulo, o
// campo e, quando falta algo, o aviso logo embaixo. O aviso é um
// `role="alert"` com id; o campo aponta para ele (`aria-describedby`) e fica
// marcado como inválido. O id do campo vem de quem usa, que leva o foco até
// ele. A letra é a do campo da casa (components-next/input/Input.vue); a altura
// sobe para 44 px, o menor alvo de toque.
// #4126 — `grande`: a mesma cara do ChoiceSelect `variante="campo"`, para os
// dois ficarem iguais lado a lado (letra 16: o iPhone não aproxima a tela).
const props = defineProps({
  id: { type: String, required: true },
  rotulo: { type: String, required: true },
  falta: { type: String, default: '' },
  grande: { type: Boolean, default: false },
});

defineOptions({ inheritAttrs: false });

const texto = defineModel({ type: String, default: '' });

const COMUM = {
  campo:
    'px-3 text-sm rounded-lg outline-1 outline-offset-[-1px] bg-n-alpha-black2 focus:outline-n-brand',
  certo: 'outline-n-weak hover:outline-n-slate-6',
  falta: 'outline-n-ruby-8 hover:outline-n-ruby-9',
};
const GRANDE = {
  campo:
    'px-3 scroll-my-4 text-base rounded-xl outline-offset-[-1px] bg-n-solid-1 dark:[color-scheme:dark]',
  certo: 'outline-1 outline-n-slate-7 focus:outline-n-brand',
  falta: 'outline-2 outline-n-ruby-9 focus:outline-n-ruby-9',
};
const cara = computed(() => (props.grande ? GRANDE : COMUM));
</script>

<template>
  <div class="flex flex-col min-w-0" :class="grande ? 'gap-2' : 'gap-1.5'">
    <label :for="id" class="text-sm font-medium text-n-slate-12">
      {{ rotulo }}
    </label>
    <input
      :id="id"
      v-bind="$attrs"
      v-model="texto"
      :aria-invalid="falta ? 'true' : undefined"
      :aria-describedby="falta ? `${id}-falta` : undefined"
      class="block w-full h-11 border-0 reset-base outline text-n-slate-12 placeholder:text-n-slate-10"
      :class="[cara.campo, falta ? cara.falta : cara.certo]"
    />
    <p
      v-if="falta"
      :id="`${id}-falta`"
      role="alert"
      data-carteira="falta"
      class="m-0 text-sm break-words text-n-ruby-11"
      :class="{ '-mt-1': grande }"
    >
      {{ falta }}
    </p>
  </div>
</template>
