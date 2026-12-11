<script setup>
// #3669 (tela 21) — o que pode sair pelo celular depois de 24 horas: as origens do servidor (disabled_origins). Marcar ou
// desmarcar salva na hora, com Desfazer.
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import CartaoDaParte from '../CartaoDaParte.vue';
import SituacaoDoSalvar from './SituacaoDoSalvar.vue';
import { useSalvarComDesfazer } from './useSalvarComDesfazer';
import {
  ROUTING_ORIGINS,
  enabledOriginsFor,
  disabledOriginsFor,
} from '../../../settingsPage/whatsappHybridState';

const props = defineProps({
  disabledOrigins: { type: Array, default: () => [] },
  // (configuracoes) => Promise<boolean>
  salvar: { type: Function, required: true },
});

const { t } = useI18n();
const marcadas = ref(enabledOriginsFor(props.disabledOrigins));
const { situacao, anterior, mudar, tentar, desfazer } = useSalvarComDesfazer(
  valor => props.salvar({ disabled_origins: disabledOriginsFor(valor) })
);

// O servidor é a fonte, menos enquanto a pessoa tem uma escolha sem salvar.
watch(
  () => props.disabledOrigins,
  valor => {
    if (!['salvando', 'erro'].includes(situacao.value)) {
      marcadas.value = enabledOriginsFor(valor);
    }
  }
);

const alternar = (chave, marcada) => {
  const antes = marcadas.value;
  marcadas.value = marcada
    ? [...antes, chave]
    : antes.filter(item => item !== chave);
  mudar(marcadas.value, antes);
};

const voltar = () => {
  marcadas.value = anterior.value;
  desfazer();
};

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const texto = (chave, campo) =>
  t(
    `INBOX_MGMT.WHATSAPP_HYBRID.ROUTING.WHO.ORIGINS.${chave.toUpperCase()}.${campo}`
  );
</script>

<template>
  <CartaoDaParte
    data-o-que-sai
    :titulo="t('CANAL_24H.QUEM.TITULO')"
    :apoio="t('CANAL_24H.QUEM.APOIO')"
  >
    <div class="flex flex-col gap-2">
      <CheckCard
        v-for="origem in ROUTING_ORIGINS"
        :key="origem.key"
        :data-origem="origem.key"
        :model-value="marcadas.includes(origem.key)"
        :title="texto(origem.key, 'SHORT')"
        :description="texto(origem.key, 'EXAMPLE')"
        :icon="origem.icon"
        @update:model-value="valor => alternar(origem.key, valor)"
      >
        <template v-if="origem.recommended || origem.risky" #selos>
          <span
            v-if="origem.recommended"
            class="px-2 py-0.5 text-xs font-semibold rounded-full bg-n-teal-3 text-n-teal-11"
          >
            {{ t('INBOX_MGMT.WHATSAPP_HYBRID.ROUTING.WHO.RECOMMENDED') }}
          </span>
          <span
            v-if="origem.risky"
            class="px-2 py-0.5 text-xs font-semibold rounded-full bg-n-amber-3 text-n-amber-11"
          >
            {{ t('INBOX_MGMT.WHATSAPP_HYBRID.ROUTING.WHO.RISK') }}
          </span>
        </template>
      </CheckCard>
    </div>
    <p v-if="!marcadas.length" data-nenhuma class="m-0 text-sm text-n-slate-11">
      {{ t('CANAL_24H.QUEM.NENHUM') }}
    </p>
    <SituacaoDoSalvar
      :situacao="situacao"
      :pode-desfazer="Array.isArray(anterior)"
      @desfazer="voltar"
      @tentar="tentar"
    />
  </CartaoDaParte>
</template>
