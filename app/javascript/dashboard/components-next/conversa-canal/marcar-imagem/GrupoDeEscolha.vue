<script setup>
// Escolha única em botões (ferramenta e cor) no padrão WAI-ARIA "radio group": o Tab
// entra uma vez e as setas trocam a escolha.
import { nextTick, ref } from 'vue';

const props = defineProps({
  modelValue: { type: String, required: true },
  rotulo: { type: String, required: true },
  // { valor, nome } e o que o slot precisar.
  opcoes: { type: Array, required: true },
  desligado: { type: Boolean, default: false },
});
const emit = defineEmits(['update:modelValue']);

const grupo = ref(null);
const PASSOS = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };

const andar = async evento => {
  const passo = PASSOS[evento.key];
  if (!passo) return;
  evento.preventDefault();
  const atual = props.opcoes.findIndex(
    ({ valor }) => valor === props.modelValue
  );
  const total = props.opcoes.length;
  const proxima = props.opcoes[(atual + passo + total) % total];
  emit('update:modelValue', proxima.valor);
  await nextTick();
  grupo.value?.querySelector('[aria-checked="true"]')?.focus();
};
</script>

<template>
  <div ref="grupo" role="radiogroup" :aria-label="rotulo" @keydown="andar">
    <button
      v-for="opcao in opcoes"
      :key="opcao.valor"
      type="button"
      role="radio"
      :aria-checked="opcao.valor === modelValue"
      :aria-label="opcao.nome"
      :title="opcao.nome"
      :tabindex="opcao.valor === modelValue ? 0 : -1"
      :disabled="desligado"
      :data-escolha="opcao.valor"
      class="p-0 rounded-lg outline-none focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-2 focus-visible:ring-offset-n-solid-1 disabled:opacity-50"
      @click="emit('update:modelValue', opcao.valor)"
    >
      <slot :opcao="opcao" :escolhida="opcao.valor === modelValue" />
    </button>
  </div>
</template>
