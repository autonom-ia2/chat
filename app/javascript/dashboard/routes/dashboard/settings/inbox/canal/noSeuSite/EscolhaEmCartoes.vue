<script setup>
// #3669 — escolha de uma opção entre poucas, em cartões lado a lado (canto do botão, por onde mandar). Por baixo, um grupo
// de rádio do navegador, escondido: as setas trocam de opção e o leitor de tela diz "1 de 2". Cada cartão tem 48 px.
import { useId } from 'vue';

const props = defineProps({
  legenda: { type: String, required: true },
  opcoes: { type: Array, required: true }, // [{ valor, rotulo, apoio? }]
  travada: { type: Boolean, default: false },
});

// Travada, a escolha aparece como os outros campos travados da tela (fundo cinza), sem o azul de "toque aqui".
const visualDoCartao = escolhido => {
  if (props.travada)
    return escolhido
      ? 'cursor-default ring-2 ring-n-slate-8 bg-n-alpha-2'
      : 'cursor-default ring-1 ring-n-slate-6 bg-n-alpha-1';
  return escolhido
    ? 'cursor-pointer ring-2 ring-n-blue-9 bg-n-blue-2'
    : 'cursor-pointer ring-1 ring-n-slate-6 bg-n-solid-1 hover:ring-n-blue-8';
};

const escolhida = defineModel({ type: String, default: '' });
const nome = useId();
</script>

<template>
  <fieldset class="flex flex-col gap-2 p-0 m-0 border-0" data-escolha>
    <legend class="p-0 mb-2 text-sm font-semibold text-n-slate-12">
      {{ legenda }}
    </legend>
    <div class="grid gap-3 sm:grid-cols-2">
      <label
        v-for="opcao in opcoes"
        :key="opcao.valor"
        class="relative flex items-start gap-3 px-4 py-3 transition rounded-xl min-h-12 ring-inset has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
        :class="visualDoCartao(escolhida === opcao.valor)"
        :data-opcao="opcao.valor"
      >
        <input
          v-model="escolhida"
          type="radio"
          class="sr-only"
          :name="nome"
          :value="opcao.valor"
          :disabled="travada"
        />
        <span
          class="grid mt-0.5 rounded-full size-5 shrink-0 place-items-center ring-2 ring-inset"
          :class="
            escolhida === opcao.valor
              ? travada
                ? 'ring-n-slate-10'
                : 'ring-n-blue-9'
              : 'ring-n-slate-8'
          "
          aria-hidden="true"
        >
          <span
            v-if="escolhida === opcao.valor"
            class="rounded-full size-2.5"
            :class="travada ? 'bg-n-slate-10' : 'bg-n-blue-9'"
          />
        </span>
        <span class="flex flex-col gap-0.5 min-w-0">
          <span class="text-base font-semibold text-n-slate-12">
            {{ opcao.rotulo }}
          </span>
          <span v-if="opcao.apoio" class="text-sm text-n-slate-11">
            {{ opcao.apoio }}
          </span>
        </span>
      </label>
    </div>
  </fieldset>
</template>
