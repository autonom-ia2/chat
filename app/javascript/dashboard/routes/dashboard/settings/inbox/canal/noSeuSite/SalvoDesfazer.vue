<script setup>
// #3669 — a linha de baixo de um cartão que salva na hora: "Salvando…", "Salvo · Desfazer", "Desfeito" ou o erro, com o
// que fazer. O leitor de tela ouve a mudança sem a pessoa sair do lugar.
import { inject, onBeforeUnmount, watch } from 'vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

const props = defineProps({
  // '' | 'salvando' | 'salvo' | 'desfeito' | 'erro'
  estado: { type: String, default: '' },
  podeDesfazer: { type: Boolean, default: false },
  // O que a pessoa mudou ("Mandar emojis"), para o erro dizer o que não salvou.
  oQue: { type: String, default: '' },
  // Quantas vezes seguidas não salvou: da segunda em diante, aparece quem ajuda.
  falhas: { type: Number, default: 0 },
  // O canal, para o pedido de ajuda já ir com ele.
  inbox: { type: Object, default: null },
  // O que dizer no lugar de "Salvo", quando o cartão tem o que contar ("O chat do site já mostra o novo título").
  textoSalvo: { type: String, default: '' },
  // O erro dito com o sentido da ação ("Não deu para desligar… continua ligado"), e o botão que diz o que vai tentar.
  textoDoErro: { type: String, default: '' },
  rotuloTentar: { type: String, default: '' },
});

defineEmits(['desfazer', 'tentarDeNovo']);

// Conta à parte que este erro está à vista, para a tela ter um só botão azul de cada vez.
const avisar = inject('avisarErroDeSalvar', null);
const eu = Symbol('salvoDesfazer');
watch(
  () => props.estado === 'erro',
  comErro => avisar?.(eu, comErro),
  { immediate: true }
);
onBeforeUnmount(() => avisar?.(eu, false));
</script>

<template>
  <div
    role="status"
    aria-live="polite"
    class="flex flex-wrap items-center text-sm gap-x-3 gap-y-1 min-h-11"
    data-salvo-desfazer
    :data-estado="estado || undefined"
  >
    <template v-if="estado === 'salvando'">
      <span
        class="i-lucide-loader-circle animate-spin motion-reduce:animate-none size-4 text-n-slate-11"
        aria-hidden="true"
      />
      <span class="text-n-slate-11">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SALVANDO') }}
      </span>
    </template>
    <template v-else-if="estado === 'salvo' || estado === 'desfeito'">
      <span
        class="inline-flex items-center gap-1.5 font-semibold text-n-teal-11"
      >
        <span class="i-lucide-check size-4" aria-hidden="true" />
        {{
          estado === 'salvo'
            ? textoSalvo || $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.SALVO')
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.DESFEITO')
        }}
      </span>
      <button
        v-if="estado === 'salvo' && podeDesfazer"
        type="button"
        data-desfazer
        class="px-1 -mx-1 font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="$emit('desfazer')"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.DESFAZER') }}
      </button>
    </template>
    <div
      v-else-if="estado === 'erro'"
      class="flex flex-col items-start w-full gap-3 p-4 rounded-xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-5"
      data-erro-de-salvar
    >
      <p class="flex items-start gap-2 m-0 text-base text-n-slate-12">
        <span
          class="i-lucide-circle-alert size-5 shrink-0 mt-0.5 text-n-ruby-11"
          aria-hidden="true"
        />
        {{
          textoDoErro ||
          (oQue
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.NAO_SALVOU_O_QUE', { oQue })
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.NAO_SALVOU'))
        }}
      </p>
      <div class="flex flex-wrap items-center gap-3">
        <BotaoDaJornada
          :rotulo="
            rotuloTentar ||
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.TENTAR_DE_NOVO')
          "
          icone="i-lucide-rotate-cw"
          data-tentar-de-novo
          @click="$emit('tentarDeNovo')"
        />
        <PedirAjudaAEquipe
          v-if="falhas >= 2"
          discreto
          motivo="NAO_SALVA_SITE"
          :caixa="inbox"
        />
      </div>
    </div>
  </div>
</template>
