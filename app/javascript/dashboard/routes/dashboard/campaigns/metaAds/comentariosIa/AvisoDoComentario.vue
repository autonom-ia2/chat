<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';

// #4039: para quem veio de "Esperando você": o que houve com o comentário procurado (useComentarioProcurado) e o próximo passo. Um botão
// cheio só: continuar a procura, ou a volta para quem ainda espera, quando ali não há mais o que fazer.
const props = defineProps({
  fase: { type: String, required: true },
  // 'instagram' ou 'facebook'.
  rede: { type: String, default: 'instagram' },
  noAnuncio: { type: Boolean, default: false },
  // O comentário achado já não espera resposta.
  resolvido: { type: Boolean, default: false },
});
const emit = defineEmits(['continuar', 'voltar', 'verTodos']);

const KEY = 'META_ADS_COMMENTS_AI.FIND';
const NOMES = { instagram: 'Instagram', facebook: 'Facebook' };
const TEXTOS = {
  parou: () => `STOPPED_${props.noAnuncio ? 'AD' : 'POST'}`,
  falhou: () => 'FAILED',
  sumiu: () => 'GONE',
};
const comAviso = computed(() => props.fase in TEXTOS);
const podeContinuar = computed(() => ['parou', 'falhou'].includes(props.fase));
const semMaisNada = computed(
  () => props.fase === 'sumiu' || (props.fase === 'achou' && props.resolvido)
);

// Enquanto procura, a pessoa já vê que a busca está em andamento e, sem o comentário para onde ir, cai no aviso. O foco só vai para o aviso no
// fim: procurando, ele ainda muda.
const aviso = ref(null);
watch(
  () => props.fase,
  async fase => {
    if (fase !== 'procurando' && !comAviso.value) return;
    await nextTick();
    aviso.value?.scrollIntoView({ block: 'center' });
    if (comAviso.value) aviso.value?.focus({ preventScroll: true });
  },
  { immediate: true }
);
</script>

<template>
  <div
    ref="aviso"
    data-ia-find
    :data-fase="fase"
    tabindex="-1"
    class="outline-none flex flex-col items-start gap-3"
    :class="{
      'rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6': comAviso,
      'sr-only': !fase,
    }"
  >
    <!-- Sempre na página: o leitor de tela só avisa do texto que muda num lugar que já existia. -->
    <div role="status" :class="fase === 'achou' && 'sr-only'">
      <p
        v-if="fase === 'procurando'"
        class="m-0 flex min-h-11 items-center gap-2 text-base text-n-slate-12"
      >
        <span
          class="i-lucide-loader-circle size-5 animate-spin text-n-blue-11"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.LOOKING`) }}
      </p>
      <p
        v-else-if="comAviso"
        class="m-0 text-pretty text-base leading-6 text-n-slate-12"
      >
        {{
          $t(`${KEY}.${TEXTOS[fase]()}`, {
            rede: NOMES[rede] || NOMES.instagram,
          })
        }}
      </p>
    </div>
    <div
      v-if="fase && fase !== 'procurando'"
      class="flex w-full flex-col items-start gap-x-5 gap-y-1 sm:flex-row sm:flex-wrap sm:items-center"
    >
      <Button
        v-if="podeContinuar"
        data-ia-find-more
        :icon="fase === 'falhou' ? 'i-lucide-refresh-cw' : 'i-lucide-search'"
        :label="$t(`${KEY}.${fase === 'falhou' ? 'RETRY' : 'KEEP'}`)"
        class="!min-h-11 w-full !rounded-xl sm:w-auto"
        @click="emit('continuar')"
      />
      <Button
        data-ia-find-back
        :variant="semMaisNada ? 'solid' : 'link'"
        icon="i-lucide-arrow-left"
        :label="$t(`${KEY}.BACK`)"
        class="!min-h-11 !rounded-xl"
        :class="semMaisNada && 'w-full sm:w-auto'"
        @click="emit('voltar')"
      />
      <!-- Sem leitura, a lista inteira cairia no mesmo erro. -->
      <Button
        v-if="fase !== 'falhou'"
        data-ia-find-all
        variant="link"
        icon="i-lucide-messages-square"
        :label="$t(`${KEY}.ALL`)"
        class="!min-h-11 !rounded-xl"
        @click="emit('verTodos')"
      />
    </div>
  </div>
</template>
