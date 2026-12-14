<script setup>
// #3614 — no topo escuro, o canal que mais precisa da pessoa: quem é, o que aconteceu e o botão que resolve. É a
// ação principal da tela quando algo parou.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import LogoDoCanal from './LogoDoCanal.vue';
import NumeroComBandeira from './NumeroComBandeira.vue';
import { useConsertoDoCanal } from './useConsertoDoCanal';
import { nomeEEndereco, tipoDoCanal } from './estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeConectar: { type: Boolean, default: false },
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
});

const { t } = useI18n();
const router = useRouter();
const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const { frase, conserto, resolver, abrindo } = useConsertoDoCanal(() => props);
</script>

<template>
  <div
    data-comece-por-aqui
    class="flex flex-col gap-4 p-4 rounded-2xl bg-white/[0.06] ring-1 ring-inset ring-white/15 sm:flex-row sm:items-center sm:p-5"
  >
    <div class="flex items-start flex-1 min-w-0 gap-4">
      <LogoDoCanal :caixa="caixa" no-escuro />
      <div class="flex flex-col min-w-0 gap-0.5">
        <span class="text-xs font-semibold text-n-blue-6 dark:text-n-blue-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.HEROI.COMECE') }}
        </span>
        <p class="m-0 text-base font-semibold text-white truncate">
          <bdi dir="auto"><NumeroComBandeira :texto="exibicao.nome" /></bdi>
        </p>
        <p class="m-0 text-sm text-white/60 truncate" data-comece-tipo>
          {{ tipo }}
        </p>
        <p class="m-0 text-sm text-white/75" data-comece-frase>{{ frase }}</p>
      </div>
    </div>
    <button
      v-if="conserto"
      type="button"
      data-comece-resolver
      :disabled="abrindo"
      :aria-busy="abrindo"
      class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi shrink-0 hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white disabled:cursor-wait disabled:opacity-80"
      @click="resolver(router)"
    >
      {{
        abrindo ? $t('CANAIS_DE_ATENDIMENTO.CANAL.ABRINDO') : conserto.rotulo
      }}
      <span
        :class="
          abrindo
            ? 'i-lucide-loader-circle animate-spin'
            : 'i-lucide-arrow-right rtl:rotate-180'
        "
        class="size-5"
        aria-hidden="true"
      />
    </button>
  </div>
</template>
