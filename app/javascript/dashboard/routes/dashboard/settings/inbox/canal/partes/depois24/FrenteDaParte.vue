<script setup>
// #3669 (régua de 11/12) — a frente de uma parte: ícone, título, o estado numa frase e a chave principal. Avisos que
// pedem um passo entram no slot; o "Ajustar" vai no pé (slot rodape). A mesma anatomia no celular e nas ligações.
import ChaveDaParte from '../ChaveDaParte.vue';
import { useSoPodeVerOCanal } from './soPodeVerOCanal';

const props = defineProps({
  id: { type: String, required: true },
  icone: { type: String, required: true },
  titulo: { type: String, required: true },
  texto: { type: String, default: '' },
  // #3774: uma linha de apoio abaixo do texto (o que acontece ao ligar), no mesmo lugar e no mesmo tom.
  apoio: { type: String, default: '' },
  // nome da chave para o leitor de tela, quando o título é o estado e não o nome da coisa
  rotulo: { type: String, default: '' },
  ligada: { type: Boolean, default: false },
  // o ícone acende quando a coisa está funcionando; vazio, segue a chave (pausada, a chave fica ligada e o ícone não)
  ativa: { type: Boolean, default: undefined },
  travada: { type: Boolean, default: false },
  semChave: { type: Boolean, default: false },
  // a palavra da chave travada, quando não é "Ligado/Desligado" (ChaveDaParte)
  palavra: { type: String, default: '' },
  // a palavra também no celular (ChaveDaParte); falso quando um aviso logo abaixo já explica a chave (#3761)
  palavraNoCelular: { type: Boolean, default: true },
  // a chave pediu e espera a resposta (ChaveDaParte)
  esperando: { type: Boolean, default: false },
  // atributo data-* da chave, para os testes e a vitrine
  marca: { type: String, default: '' },
});
const emit = defineEmits(['update:ligada']);
const marcaDaChave = props.marca ? { [`data-${props.marca}`]: '' } : {};
// Quem só pode ver lê a chave travada: cor sólida e a palavra "Ligada" ou "Desligada", em vez de uma chave apagada.
const soPodeVer = useSoPodeVerOCanal();
</script>

<template>
  <section
    class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
  >
    <span v-if="rotulo" :id="`${id}-rotulo`" class="sr-only">{{ rotulo }}</span>
    <!-- Em 390 o texto ocupa a largura toda, abaixo do título e da chave; a partir de sm, ícone | texto | chave. -->
    <div
      class="grid items-start grid-cols-[minmax(0,1fr)_auto] gap-x-4 gap-y-1 sm:grid-cols-[auto_minmax(0,1fr)_auto]"
    >
      <span
        class="hidden shrink-0 rounded-xl size-11 place-items-center sm:grid sm:row-span-2"
        :class="
          (ativa ?? ligada)
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-alpha-2 text-n-slate-11'
        "
        aria-hidden="true"
      >
        <span class="size-5" :class="icone" />
      </span>
      <h3
        :id="`${id}-titulo`"
        data-frente-titulo
        class="self-center m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ titulo }}
      </h3>
      <ChaveDaParte
        v-if="!semChave"
        v-bind="marcaDaChave"
        class="self-center -my-1.5"
        :ligada="ligada"
        :rotulo-id="rotulo ? `${id}-rotulo` : `${id}-titulo`"
        :texto-id="texto ? `${id}-texto` : ''"
        :travada="travada || soPodeVer"
        :palavra="palavra"
        :palavra-no-celular="palavraNoCelular"
        :esperando="esperando"
        @update:ligada="valor => emit('update:ligada', valor)"
      />
      <!-- role=status: a frase muda junto com a chave, e o leitor de tela anuncia o estado novo. -->
      <p
        v-if="texto"
        :id="`${id}-texto`"
        data-frente-texto
        role="status"
        class="m-0 text-sm col-span-full text-n-slate-11 sm:col-span-1 sm:col-start-2"
      >
        {{ texto }}
      </p>
      <p
        v-if="apoio"
        data-frente-apoio
        class="m-0 text-sm col-span-full text-n-slate-11 sm:col-span-1 sm:col-start-2"
      >
        {{ apoio }}
      </p>
    </div>
    <slot />
    <div v-if="$slots.rodape" class="pt-3 border-t border-n-weak">
      <slot name="rodape" />
    </div>
  </section>
</template>
