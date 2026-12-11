<script setup>
// #3649 — depois de "Pedir ajuda" / "Pedir para liberar": o e-mail pronto pode não abrir (quem usa o Gmail só no navegador
// não tem programa de e-mail). A frase diz o que fazer e o botão copia o endereço, para a pessoa não ter de redigitá-lo.
import { onBeforeUnmount, ref } from 'vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

const props = defineProps({
  endereco: { type: String, required: true },
  noEscuro: { type: Boolean, default: false },
});

// '' | 'COPIADO' | 'NAO_COPIOU' (navegador que bloqueia a cópia: o endereço está escrito na frase acima).
const resultado = ref('');
let volta;
let saiu = false;
const copiar = async () => {
  let copiou = true;
  try {
    await copyTextToClipboard(props.endereco);
  } catch {
    copiou = false;
  }
  // A cópia é assíncrona: se a pessoa saiu da tela no meio, não há o que atualizar.
  if (saiu) return;
  resultado.value = copiou ? 'COPIADO' : 'NAO_COPIOU';
  clearTimeout(volta);
  volta = setTimeout(() => {
    resultado.value = '';
  }, 3000);
};
onBeforeUnmount(() => {
  saiu = true;
  clearTimeout(volta);
});
</script>

<template>
  <div class="flex flex-col items-start gap-2" data-endereco-da-ajuda>
    <p
      class="m-0 text-sm"
      :class="noEscuro ? 'text-white' : 'text-n-slate-12'"
      role="status"
    >
      {{
        $t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.AJUDA.SE_NAO_ABRIR', { endereco })
      }}
    </p>
    <button
      type="button"
      data-copiar-endereco
      class="inline-flex items-center gap-2 px-3 text-sm font-semibold transition min-h-11 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2"
      :class="
        noEscuro
          ? 'text-white ring-1 ring-inset ring-white/30 hover:bg-white/10 focus-visible:outline-white'
          : 'text-n-blue-11 ring-1 ring-inset ring-n-blue-7 hover:bg-n-alpha-2 focus-visible:outline-n-blue-11'
      "
      @click="copiar"
    >
      <span
        :class="resultado === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
        class="size-4"
        aria-hidden="true"
      />
      <span aria-live="polite">
        {{
          $t(`CANAIS_DE_ATENDIMENTO.NOVO_CANAL.AJUDA.${resultado || 'COPIAR'}`)
        }}
      </span>
    </button>
  </div>
</template>
