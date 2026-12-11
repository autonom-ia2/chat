<script setup>
// #3669 (tela 21) — o que saiu pelo celular nos últimos 7 dias. Só as linhas que têm número: nada de tabela de zeros.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import CartaoDaParte from '../CartaoDaParte.vue';
import { ROUTING_ORIGINS } from '../../../settingsPage/whatsappHybridState';

const props = defineProps({
  // stats.by_origin do servidor: { human: { sent, failed, uncertain, throttled, disconnected, fallback }, ... }
  porOrigem: { type: Object, default: () => ({}) },
});

const { t } = useI18n();
const somar = campos =>
  Object.values(props.porOrigem).reduce(
    (total, conta) =>
      total + campos.reduce((soma, campo) => soma + (conta?.[campo] || 0), 0),
    0
  );

const linhas = computed(() => {
  const origens = ROUTING_ORIGINS.map(origem => ({
    chave: origem.key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    titulo: t(
      `INBOX_MGMT.WHATSAPP_HYBRID.ROUTING.WHO.ORIGINS.${origem.key.toUpperCase()}.SHORT`
    ),
    total: props.porOrigem[origem.key]?.sent || 0,
  }));
  return [
    ...origens,
    {
      chave: 'nao-sairam',
      titulo: t('CANAL_24H.SETE_DIAS.NAO_SAIRAM'),
      texto: t('CANAL_24H.SETE_DIAS.NAO_SAIRAM_TEXTO'),
      total: somar(['failed', 'uncertain', 'disconnected']),
      alerta: true,
    },
    {
      chave: 'esperaram',
      titulo: t('CANAL_24H.SETE_DIAS.ESPERARAM'),
      texto: t('CANAL_24H.SETE_DIAS.ESPERARAM_TEXTO'),
      total: somar(['throttled']),
    },
    {
      chave: 'meta-recusou',
      titulo: t('CANAL_24H.SETE_DIAS.META_RECUSOU'),
      texto: t('CANAL_24H.SETE_DIAS.META_RECUSOU_TEXTO'),
      total: somar(['fallback']),
    },
  ].filter(linha => linha.total > 0);
});
</script>

<template>
  <CartaoDaParte
    data-sete-dias
    :titulo="t('CANAL_24H.SETE_DIAS.TITULO')"
    :apoio="t('CANAL_24H.SETE_DIAS.APOIO')"
  >
    <ul
      v-if="linhas.length"
      class="m-0 overflow-hidden list-none divide-y rounded-xl ring-1 ring-inset ring-n-weak divide-n-weak"
    >
      <li
        v-for="linha in linhas"
        :key="linha.chave"
        :data-linha="linha.chave"
        class="flex items-center justify-between gap-4 px-4 py-3 min-h-14"
      >
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-base text-n-slate-12">{{ linha.titulo }}</span>
          <span v-if="linha.texto" class="text-xs text-n-slate-11">
            {{ linha.texto }}
          </span>
        </span>
        <span
          class="text-base font-semibold tabular-nums shrink-0"
          :class="linha.alerta ? 'text-n-ruby-11' : 'text-n-slate-12'"
        >
          {{ linha.total }}
        </span>
      </li>
    </ul>
    <p v-else data-sete-dias-vazio class="m-0 text-sm text-n-slate-11">
      {{ t('CANAL_24H.SETE_DIAS.VAZIO') }}
    </p>
  </CartaoDaParte>
</template>
