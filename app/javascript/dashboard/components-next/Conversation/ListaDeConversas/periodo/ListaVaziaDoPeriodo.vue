<script setup>
// #3901 — a lista vazia com o filtro "Última mensagem" ligado. Nunca é beco sem saída:
// se outra aba tem conversa no período, o botão principal leva até ela; o link volta para
// qualquer dia. Sem nada em aba nenhuma: só o botão de qualquer dia. Se a lista não carregou,
// não diz que está vazia: diz que não carregou e oferece "Tentar de novo".
import { useI18n } from 'vue-i18n';

defineProps({
  titulo: { type: String, required: true },
  // { aba: 'unassigned' | 'all', nome: 'Para pegar', n, periodo: 'de hoje' } ou null.
  destino: { type: Object, default: null },
  falhou: { type: Boolean, default: false },
  // #3943: quantos grupos desta aba estão escondidos no período.
  gruposEscondidos: { type: Number, default: 0 },
});
const emit = defineEmits(['irPara', 'qualquerDia', 'tentar', 'mostrarGrupos']);
const { t } = useI18n();
</script>

<template>
  <div
    data-lista-vazia-do-periodo
    class="flex flex-col items-center gap-3 px-8 py-10 text-center"
  >
    <span
      class="flex items-center justify-center rounded-full size-14"
      :class="
        falhou ? 'bg-n-amber-3 text-n-amber-11' : 'bg-n-blue-3 text-n-blue-11'
      "
      aria-hidden="true"
    >
      <span
        class="size-6"
        :class="falhou ? 'i-lucide-wifi-off' : 'i-lucide-calendar'"
      />
    </span>
    <h2 class="m-0 text-base font-semibold text-balance text-n-slate-12">
      {{ titulo }}
    </h2>
    <button
      v-if="falhou"
      type="button"
      data-tentar-de-novo
      class="w-full px-4 text-sm font-semibold text-white border-0 rounded-lg max-w-72 min-h-11 bg-n-brand hover:bg-n-brand/90"
      @click="emit('tentar')"
    >
      {{ t('LISTA_DE_CONVERSAS.PERIODO.TENTAR_DE_NOVO') }}
    </button>
    <div v-else class="flex flex-col w-full gap-1 max-w-72">
      <button
        v-if="destino"
        type="button"
        data-ir-para-aba
        class="px-4 text-sm font-semibold text-white border-0 rounded-lg min-h-11 bg-n-brand hover:bg-n-brand/90"
        @click="emit('irPara', destino.aba)"
      >
        {{
          t(
            'LISTA_DE_CONVERSAS.PERIODO.VER_NA_ABA',
            { n: destino.n, aba: destino.nome, periodo: destino.periodo },
            destino.n
          )
        }}
      </button>
      <button
        type="button"
        data-qualquer-dia
        class="px-4 text-sm font-medium border-0 rounded-lg min-h-11"
        :class="
          destino
            ? 'bg-transparent text-n-blue-11 underline underline-offset-4'
            : 'bg-n-brand text-white font-semibold hover:bg-n-brand/90'
        "
        @click="emit('qualquerDia')"
      >
        {{ t('LISTA_DE_CONVERSAS.PERIODO.VER_QUALQUER_DIA') }}
      </button>
      <button
        v-if="gruposEscondidos"
        type="button"
        data-ver-grupos
        class="px-4 text-sm font-medium underline bg-transparent border-0 rounded-lg min-h-11 text-n-blue-11 underline-offset-4"
        @click="emit('mostrarGrupos')"
      >
        {{
          t(
            'LISTA_DE_CONVERSAS.GRUPOS.VER',
            { n: gruposEscondidos },
            gruposEscondidos
          )
        }}
      </button>
    </div>
  </div>
</template>
