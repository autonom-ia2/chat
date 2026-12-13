<script setup>
// #3669 — a chave de ligar e desligar das partes do canal: 44 px para o dedo, o nome vem de quem a usa (aria-labelledby).
import { computed } from 'vue';
const props = defineProps({
  ligada: { type: Boolean, default: false },
  rotuloId: { type: String, required: true },
  textoId: { type: String, default: '' },
  travada: { type: Boolean, default: false },
  // Travada, a palavra "Ligado/Desligado" aparece também no celular. Falso quando a tela já a põe numa linha própria
  // no celular (Quem atende), para ela não aparecer duas vezes.
  palavraNoCelular: { type: Boolean, default: true },
  // Travada, a palavra no lugar de "Ligado/Desligado", quando o estado é outro (as ligações pausadas, #3791).
  palavra: { type: String, default: '' },
  // #3774: a chave pediu e espera a resposta (as ligações do WhatsApp oficial): cor da marca apagada e o pino girando.
  esperando: { type: Boolean, default: false },
});
const emit = defineEmits(['update:ligada']);

// Travada (só ver) sem transparência: a cor sólida mantém o contraste AA que o esboço pede. Dentro de um fieldset travado
// (telas de sempre), o botão fica disabled: o disabled:opacity-100 anula o opacity-50 global.
const cor = computed(() => {
  if (props.esperando) return 'bg-n-brand/60 ring-n-brand/60';
  if (!props.ligada) return 'bg-n-slate-5 ring-n-slate-7';
  return props.travada
    ? 'bg-n-slate-10 ring-n-slate-10'
    : 'bg-n-brand ring-n-brand';
});

const alternar = () => {
  if (!props.travada) emit('update:ligada', !props.ligada);
};
</script>

<template>
  <button
    type="button"
    role="switch"
    :aria-checked="ligada"
    :aria-labelledby="rotuloId"
    :aria-describedby="textoId || undefined"
    :aria-disabled="travada || undefined"
    class="inline-flex items-center gap-2 shrink-0 rounded-full min-h-11 min-w-11 disabled:opacity-100 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
    :class="travada ? 'cursor-not-allowed' : 'cursor-pointer'"
    @click="alternar"
  >
    <span
      class="relative flex items-center h-7 transition-colors rounded-full w-12 ring-1 ring-inset"
      :class="cor"
      aria-hidden="true"
    >
      <span
        class="absolute grid bg-white rounded-full shadow size-5 place-items-center transition-transform ltr:left-1 rtl:right-1"
        :class="ligada ? 'ltr:translate-x-5 rtl:-translate-x-5' : ''"
      >
        <span
          v-if="esperando"
          data-chave-esperando
          class="i-lucide-loader-circle animate-spin size-3.5 text-n-brand"
        />
      </span>
    </span>
    <!-- Travada, a cor não muda com o estado: a palavra diz se está ligada (quem lê a tela ouve o aria-checked). Também no
         celular: chave cinza sem a palavra parece desligada (diretor de arte, #3771). Esperando, a chave azul girando já diz que
         está em andamento, e a palavra só espremia o título no celular (#3774). -->
    <span
      v-if="travada && !esperando"
      data-estado-da-chave
      class="order-first text-sm font-medium text-n-slate-11"
      :class="palavraNoCelular ? '' : 'hidden sm:inline'"
      aria-hidden="true"
    >
      {{
        palavra ||
        (ligada
          ? $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.LIGADA')
          : $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.DESLIGADA'))
      }}
    </span>
  </button>
</template>
