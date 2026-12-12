<script setup>
import { nextTick, ref } from 'vue';

// #1181 — cartões-rádio do módulo (padrão WAI-ARIA radio group): role=radio, alvo de 44 px, um só
// item no Tab (o marcado, ou o primeiro disponível) e setas que andam e marcam, pulando opção
// desabilitada. Opção desabilitada fica visível e anunciada (aria-disabled), com o motivo no texto.
// opcoes: [{ valor, titulo, texto?, etiqueta?, desabilitada?, ambar? }]
// Slot `depois-{valor}` (#1720): o que vem logo abaixo de uma opção (ex.: a lista de canais do "Sim").
// `etiqueta` (#1369): selo curto ao lado do título, como o tipo de canal da caixa.
const props = defineProps({
  rotulo: { type: String, required: true },
  opcoes: { type: Array, required: true },
  modelValue: { type: [String, Number], default: null },
});

const emit = defineEmits(['update:modelValue']);

const botoes = ref([]);

// Opção âmbar (caixa com outro agente): fundo e borda âmbar quando não marcada. Antes o fundo
// âmbar disputava com bg-n-solid-1 na mesma lista de classes e perdia. O título fica slate-12:
// âmbar 11 sobre âmbar 2 dá 4,45:1, abaixo do AA para texto de 14 px.
const classeDaOpcao = opcao => {
  // Marcada e desabilitada (o gravado que não vale mais): a marca fica, em cinza, para não parecer escolhível.
  if (opcao.valor === props.modelValue && opcao.desabilitada) {
    return 'ring-2 ring-n-slate-8 bg-n-slate-3';
  }
  if (opcao.valor === props.modelValue) {
    return 'ring-2 ring-n-blue-11 bg-n-blue-2';
  }
  // Sem transparência: o texto de quem não pode ser escolhida costuma dizer o caminho, e precisa ser lido (#3785).
  // Fundo slate-3, bolinha cheia e apagada, título slate-11 e cadeado: lida sozinha como "não dá", também no toque.
  if (opcao.desabilitada) return 'ring-n-slate-5 bg-n-slate-3';
  if (opcao.ambar) return 'ring-n-amber-6 bg-n-amber-2 hover:bg-n-amber-3';
  return 'ring-n-slate-7 bg-n-solid-1 hover:bg-n-slate-2';
};

const classeDaBolinha = opcao => {
  if (opcao.desabilitada) {
    return opcao.valor === props.modelValue
      ? 'ring-n-slate-9'
      : 'ring-n-slate-7 bg-n-slate-4';
  }
  return opcao.valor === props.modelValue ? 'ring-n-blue-11' : 'ring-n-slate-8';
};

const corDoTitulo = opcao =>
  opcao.desabilitada ? 'text-n-slate-11' : 'text-n-slate-12';

const disponiveis = () => props.opcoes.filter(opcao => !opcao.desabilitada);

const comFoco = opcao => {
  const marcada = props.opcoes.find(
    item => item.valor === props.modelValue && !item.desabilitada
  );
  return (marcada || disponiveis()[0])?.valor === opcao.valor;
};

const escolher = opcao => {
  if (opcao.desabilitada || opcao.valor === props.modelValue) return;
  emit('update:modelValue', opcao.valor);
};

const mover = async (evento, opcao, passo) => {
  evento.preventDefault();
  const lista = disponiveis();
  if (!lista.length) return;
  const atual = lista.findIndex(item => item.valor === opcao.valor);
  const proxima = lista[(atual + passo + lista.length) % lista.length];
  escolher(proxima);
  await nextTick();
  const indice = props.opcoes.indexOf(proxima);
  botoes.value[indice]?.focus();
};

const aoTeclar = (evento, opcao) => {
  if (evento.key === 'ArrowDown' || evento.key === 'ArrowRight') {
    mover(evento, opcao, 1);
  } else if (evento.key === 'ArrowUp' || evento.key === 'ArrowLeft') {
    mover(evento, opcao, -1);
  } else if (evento.key === ' ') {
    evento.preventDefault();
    escolher(opcao);
  }
};
</script>

<template>
  <div role="radiogroup" :aria-label="rotulo" class="flex flex-col gap-2">
    <template v-for="opcao in opcoes" :key="opcao.valor">
      <button
        ref="botoes"
        type="button"
        role="radio"
        :aria-checked="opcao.valor === modelValue ? 'true' : 'false'"
        :aria-disabled="opcao.desabilitada ? 'true' : undefined"
        :tabindex="comFoco(opcao) ? '0' : '-1'"
        class="flex items-start w-full gap-3 px-4 py-3 text-start transition rounded-xl min-h-11 ring-1 ring-inset focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        :class="[
          classeDaOpcao(opcao),
          opcao.desabilitada ? 'cursor-not-allowed' : '',
        ]"
        @click="escolher(opcao)"
        @keydown="aoTeclar($event, opcao)"
      >
        <span
          aria-hidden="true"
          class="grid mt-0.5 rounded-full place-items-center size-5 shrink-0 ring-2 ring-inset"
          :class="classeDaBolinha(opcao)"
        >
          <span
            v-if="opcao.valor === modelValue"
            class="rounded-full size-2.5"
            :class="opcao.desabilitada ? 'bg-n-slate-9' : 'bg-n-blue-11'"
          />
        </span>
        <span class="flex flex-col gap-0.5 grow">
          <span class="flex flex-wrap items-center gap-x-2 gap-y-1">
            <span class="text-sm font-medium" :class="corDoTitulo(opcao)">
              {{ opcao.titulo }}
            </span>
            <span
              v-if="opcao.desabilitada"
              data-cadeado
              class="i-lucide-lock size-4 shrink-0 text-n-slate-10"
              aria-hidden="true"
            />
            <span
              v-if="opcao.etiqueta"
              data-etiqueta
              class="inline-flex items-center px-2 py-0.5 text-xs font-medium rounded-full text-n-slate-12"
              :class="opcao.desabilitada ? 'bg-n-slate-5' : 'bg-n-slate-3'"
            >
              {{ opcao.etiqueta }}
            </span>
          </span>
          <span v-if="opcao.texto" class="text-sm text-n-slate-11">{{
            opcao.texto
          }}</span>
        </span>
      </button>
      <slot :name="`depois-${opcao.valor}`" />
    </template>
  </div>
</template>
