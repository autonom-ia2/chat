<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import GuideResposta from './GuideResposta.vue';
import { useFraseDaEtapa } from './useFraseDaEtapa';
import { useTextoContinuo } from './useTextoContinuo';
import { textoProvisorio } from './textoProvisorio';

// #4083 — o lugar da resposta enquanto ela não está pronta: primeiro o que o
// Guia está fazendo, depois o texto surgindo, no mesmo cartão em que a resposta
// final fica. Sem as bolinhas de "digitando", que são de gente (#3184).
const props = defineProps({
  // { etapa, sobre, texto, feitos } do pedido, ou null antes do primeiro sinal.
  andamento: { type: Object, default: null },
});

// A caixa mudou de altura (outra frase, mais um item pronto, o texto chegando): quem
// cuida da rolagem é a conversa.
const emit = defineEmits(['cresceu']);

const frase = useFraseDaEtapa(() => props.andamento);
const mostrado = useTextoContinuo(() => props.andamento?.texto || '');
const texto = computed(() => textoProvisorio(mostrado.value));
// O que já ficou pronto na conta, do mais novo para o mais antigo (#4082).
const feitos = computed(() => props.andamento?.feitos?.ultimos || []);
const maisFeitos = computed(
  () => (props.andamento?.feitos?.total || 0) - feitos.value.length
);
watch([frase, texto, () => props.andamento?.feitos?.total], () =>
  emit('cresceu')
);

// O leitor de tela só fala o que muda numa área que já existe: a primeira frase
// entra um instante depois de a área nascer.
const INSTANTE_MS = 100;
const pronta = ref(false);
const falada = computed(() =>
  pronta.value && !texto.value ? frase.value : ''
);
let relogio = null;
onMounted(() => {
  relogio = setTimeout(() => {
    pronta.value = true;
  }, INSTANTE_MS);
});
onBeforeUnmount(() => clearTimeout(relogio));
</script>

<template>
  <div data-ao-vivo class="w-full">
    <!-- A etapa em voz alta: fica fora do texto, que o leitor de tela ouve uma
         vez só, inteiro, quando a resposta chega. -->
    <Teleport to="body">
      <p class="sr-only" role="status" data-etapa-falada>
        {{ falada }}
      </p>
    </Teleport>
    <GuideResposta
      v-if="texto"
      data-escrevendo
      :message="{ content: texto }"
      escrevendo
    />
    <div v-else class="flex items-start gap-2">
      <span
        aria-hidden="true"
        class="grid place-content-center size-7 mt-3 shrink-0 rounded-lg bg-n-blue-3 text-n-blue-11"
      >
        <span class="i-lucide-sparkles size-4" />
      </span>
      <div
        class="flex flex-col flex-1 gap-3 min-w-0 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3 text-n-slate-11"
      >
        <p
          data-etapa
          aria-hidden="true"
          class="flex items-start gap-2 mb-0 text-base leading-relaxed"
        >
          <span
            class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4 mt-[5px] shrink-0 text-n-blue-11"
          />
          <span class="min-w-0 break-words">{{ frase }}</span>
        </p>
        <div
          v-if="feitos.length"
          data-feitos
          class="flex flex-col gap-2 border-t border-n-weak pt-3"
        >
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ $t('AUTONOMIA_GUIDE.READY_SO_FAR') }}
          </p>
          <ul class="flex flex-col gap-3 p-0 mb-0 list-none">
            <li
              v-for="(feito, indice) in feitos"
              :key="`${indice}-${feito}`"
              class="flex items-start gap-2 text-sm text-n-slate-12"
            >
              <span
                aria-hidden="true"
                class="i-lucide-check size-4 mt-0.5 shrink-0 text-n-teal-11"
              />
              <span class="min-w-0 break-words">{{ feito }}</span>
            </li>
          </ul>
          <p v-if="maisFeitos > 0" class="mb-0 text-sm text-n-slate-11 ps-6">
            {{ $t('AUTONOMIA_GUIDE.READY_MORE', { count: maisFeitos }) }}
          </p>
          <p
            v-if="andamento.feitos.total > 1"
            class="mt-2 mb-0 text-sm text-n-slate-11"
          >
            {{ $t('AUTONOMIA_GUIDE.READY_CAN_CLOSE') }}
          </p>
        </div>
      </div>
    </div>
  </div>
</template>
