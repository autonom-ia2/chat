<script setup>
// #3669 (esboço 80) — "Não deu para salvar", no próprio cartão: o que a pessoa mudou continua na tela, e há dois
// caminhos, tentar de novo ou pedir ajuda à equipe com o canal e o que aconteceu já escritos.
import NextButton from 'dashboard/components-next/button/Button.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  caixa: { type: Object, required: true },
  tentando: { type: Boolean, default: false },
  // chave: nada mudou (a chave voltou); texto: o que a pessoa escreveu ficou na tela; meta: a Meta não aceitou;
  // ligar: a pesquisa não ligou, e o botão do próprio editor é o jeito de tentar de novo (sem um segundo botão azul).
  tipo: { type: String, default: 'texto' },
  // #3850: o que falhou, dito pelo cartão (o atalho que não gravou e como o horário ficou); sem ele, o texto do tipo.
  texto: { type: String, default: '' },
});

const emit = defineEmits(['tentar']);
</script>

<template>
  <div
    role="alert"
    data-erro-ao-salvar
    class="flex items-start gap-3 p-4 rounded-xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6"
  >
    <span
      class="grid shrink-0 rounded-lg size-8 place-items-center bg-n-solid-1 text-n-ruby-11"
      aria-hidden="true"
    >
      <span class="i-lucide-alert-circle size-4" />
    </span>
    <div class="flex flex-col min-w-0 gap-3">
      <div class="flex flex-col gap-0.5">
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{
            tipo === 'ligar'
              ? $t('HORARIO_DO_CANAL.PARTE.ERRO.TITULO_LIGAR')
              : $t('HORARIO_DO_CANAL.PARTE.ERRO.TITULO')
          }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          <template v-if="texto">{{ texto }}</template>
          <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
          <template v-else>
            {{ $t(`HORARIO_DO_CANAL.PARTE.ERRO.${tipo.toUpperCase()}`) }}
          </template>
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
        <NextButton
          v-if="tipo !== 'meta' && tipo !== 'ligar'"
          data-tentar
          :label="$t('HORARIO_DO_CANAL.PARTE.ERRO.TENTAR')"
          :is-loading="tentando"
          class="min-h-11"
          @click="emit('tentar')"
        />
        <PedirAjudaAEquipe
          motivo="HORARIO_NAO_SALVOU"
          :caixa="caixa"
          discreto
        />
      </div>
    </div>
  </div>
</template>
