<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';

// #4039: no alto da lista de comentários de quem veio de "Esperando você": o que houve com o comentário procurado
// (useComentarioProcurado) e a volta para quem ainda espera.
const props = defineProps({
  fase: { type: String, required: true },
  // 'instagram' ou 'facebook'.
  rede: { type: String, default: 'instagram' },
  noAnuncio: { type: Boolean, default: false },
});
const emit = defineEmits(['continuar', 'voltar']);

const KEY = 'META_ADS_COMMENTS_AI.FIND';
const NOMES = { instagram: 'Instagram', facebook: 'Facebook' };
const TEXTOS = {
  parou: () => `STOPPED_${props.noAnuncio ? 'AD' : 'POST'}`,
  falhou: () => 'FAILED',
  sumiu: () => 'GONE',
};
const comAviso = computed(() => props.fase in TEXTOS);
const podeContinuar = computed(() => ['parou', 'falhou'].includes(props.fase));

// A lista fica no fim da página: enquanto procura, a pessoa já vê que a busca está em andamento e, sem o comentário para onde ir, cai no
// aviso. O foco só vai para o aviso no fim: procurando, ele ainda muda.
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
    v-if="fase"
    ref="aviso"
    data-ia-find
    :data-fase="fase"
    role="status"
    tabindex="-1"
    class="outline-none flex flex-col items-start gap-2"
    :class="
      comAviso && 'rounded-xl bg-n-amber-2 p-4 ring-1 ring-inset ring-n-amber-6'
    "
  >
    <p
      v-if="fase === 'procurando'"
      class="m-0 flex min-h-11 items-center gap-2 text-sm text-n-slate-11"
    >
      <span class="i-lucide-loader-circle size-4 animate-spin" />
      {{ $t(`${KEY}.LOOKING`) }}
    </p>
    <p
      v-else-if="comAviso"
      class="m-0 text-pretty text-sm leading-6 text-n-slate-12"
    >
      {{
        $t(`${KEY}.${TEXTOS[fase]()}`, {
          rede: NOMES[rede] || NOMES.instagram,
        })
      }}
    </p>
    <Button
      v-if="podeContinuar"
      data-ia-find-more
      variant="faded"
      color="slate"
      icon="i-lucide-search"
      :label="$t(`${KEY}.KEEP`)"
      class="!min-h-11 w-full !rounded-xl sm:w-auto"
      @click="emit('continuar')"
    />
    <Button
      v-if="fase !== 'procurando'"
      data-ia-find-back
      :variant="fase === 'sumiu' ? 'faded' : 'link'"
      :color="fase === 'sumiu' ? 'slate' : 'blue'"
      icon="i-lucide-arrow-left"
      :label="$t(`${KEY}.BACK`)"
      class="!min-h-11 !rounded-xl"
      :class="fase === 'sumiu' && 'w-full sm:w-auto'"
      @click="emit('voltar')"
    />
  </div>
</template>
