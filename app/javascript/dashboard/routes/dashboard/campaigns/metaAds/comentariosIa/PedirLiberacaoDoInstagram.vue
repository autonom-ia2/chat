<script setup>
// #3492: o que acompanha o pedido à nossa equipe (usePedidoDaLiberacao): a frase para copiar ou, com o e-mail do atendimento, o
// endereço escrito, com o Copiar. Muita gente no computador não tem aplicativo de e-mail: depois do toque, a caixa do endereço ganha
// destaque e o foco. `noAlto` (#4059): o botão do passo está no topo da tela, e aqui fica só o resto.
import { nextTick, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  // O que usePedidoDaLiberacao devolve, com os valores já lidos.
  pedido: { type: Object, required: true },
  noAlto: { type: Boolean, default: false },
});
const KEY = 'META_ADS_COMMENTS_AI.SCREEN.PEDIDO';

const raiz = ref(null);
watch(
  () => props.pedido.tocou,
  async tocou => {
    if (!tocou) return;
    await nextTick();
    raiz.value?.querySelector('[data-ia-pedido-copiar]')?.focus();
  }
);
</script>

<template>
  <div
    ref="raiz"
    data-ia-pedido
    :data-caso="pedido.caso"
    class="flex w-full flex-col items-start gap-3"
  >
    <template v-if="!pedido.endereco">
      <p v-if="!noAlto" class="m-0 text-base leading-6 text-n-slate-11">
        {{ $t(`${KEY}.SEM_EMAIL`) }}
      </p>
      <p
        data-ia-pedido-frase
        class="m-0 select-all break-words text-base font-medium leading-6 text-n-slate-12"
      >
        {{ pedido.frase }}
      </p>
    </template>
    <Button
      v-if="!noAlto"
      type="button"
      data-ia-pedido-botao
      color="slate"
      variant="faded"
      :icon="pedido.passo.icone"
      :label="pedido.passo.texto"
      class="!min-h-11 w-full !rounded-xl sm:w-auto"
      @click="pedido.passo.fazer"
    />
    <div
      v-if="pedido.endereco"
      data-ia-pedido-endereco
      :data-tocou="pedido.tocou || undefined"
      class="flex w-full flex-col gap-2"
    >
      <p
        class="m-0 text-base leading-6"
        :class="
          pedido.tocou ? 'font-medium text-n-amber-12' : 'text-n-slate-11'
        "
        aria-live="polite"
      >
        {{ $t(`${KEY}.${pedido.tocou ? 'DEPOIS_DO_TOQUE' : 'SE_NAO_ABRIR'}`) }}
      </p>
      <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
        <span
          data-ia-pedido-email
          class="select-all break-all text-base font-medium text-n-slate-12"
        >
          {{ pedido.endereco }}
        </span>
        <Button
          type="button"
          size="sm"
          data-ia-pedido-copiar
          color="slate"
          variant="faded"
          :icon="pedido.copiado ? 'i-lucide-check' : 'i-lucide-copy'"
          :label="$t(`${KEY}.${pedido.copiado ? 'COPIADO' : 'COPIAR'}`)"
          class="!min-h-11 !rounded-xl"
          @click="pedido.copiar"
        />
      </div>
    </div>
  </div>
</template>
