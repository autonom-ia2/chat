<script setup>
import { computed, watch } from 'vue';
import GuideResposta from './GuideResposta.vue';
import { useFraseDaEtapa } from './useFraseDaEtapa';
import { useTextoContinuo } from './useTextoContinuo';
import { textoProvisorio } from './textoProvisorio';

// #4083 — o lugar da resposta enquanto ela não está pronta: primeiro o que o
// Guia está fazendo, depois o texto surgindo, no mesmo cartão em que a resposta
// final fica. Sem as bolinhas de "digitando", que são de gente (#3184).
const props = defineProps({
  // { etapa, sobre, texto } do pedido, ou null antes do primeiro sinal.
  andamento: { type: Object, default: null },
});

// O texto na tela cresceu: quem cuida da rolagem é a conversa.
const emit = defineEmits(['cresceu']);

const frase = useFraseDaEtapa(() => props.andamento);
const mostrado = useTextoContinuo(() => props.andamento?.texto || '');
const texto = computed(() => textoProvisorio(mostrado.value));
watch(texto, () => emit('cresceu'));
</script>

<template>
  <div data-ao-vivo class="w-full">
    <!-- A etapa em voz alta: fica fora do texto, que o leitor de tela ouve uma
         vez só, inteiro, quando a resposta chega. -->
    <Teleport to="body">
      <p class="sr-only" role="status" data-etapa-falada>
        {{ texto ? '' : frase }}
      </p>
    </Teleport>
    <!-- A bolinha no fim da última letra: o Guia ainda está escrevendo. O espaço
         que não quebra a segura na mesma linha da palavra. -->
    <GuideResposta
      v-if="texto"
      data-escrevendo
      :message="{ content: texto }"
      class="[&_[data-trecho]:last-child>:last-child:not(ul):not(ol)]:after:content-['\00a0●'] [&_[data-trecho]:last-child>:last-child:not(ul):not(ol)]:after:text-n-brand [&_[data-trecho]:last-child>ul:last-child>li:last-child]:after:content-['\00a0●'] [&_[data-trecho]:last-child>ul:last-child>li:last-child]:after:text-n-brand [&_[data-trecho]:last-child>ol:last-child>li:last-child]:after:content-['\00a0●'] [&_[data-trecho]:last-child>ol:last-child>li:last-child]:after:text-n-brand"
    />
    <div v-else data-etapa aria-hidden="true" class="flex items-start gap-2">
      <span
        class="grid place-content-center size-7 mt-1 shrink-0 rounded-lg bg-n-blue-3 text-n-blue-11"
      >
        <span class="i-lucide-sparkles size-4" />
      </span>
      <p
        class="flex flex-1 items-center gap-2 mb-0 min-w-0 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3 text-base leading-relaxed text-n-slate-11"
      >
        <span
          class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4 shrink-0 text-n-blue-11"
        />
        {{ frase }}
      </p>
    </div>
  </div>
</template>
