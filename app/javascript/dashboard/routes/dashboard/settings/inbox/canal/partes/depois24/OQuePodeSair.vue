<script setup>
// #3669 (tela 21) — o que pode sair pelo celular depois de 24 horas: as origens do servidor (disabled_origins). Marcar ou
// desmarcar salva na hora, com Desfazer.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import SecaoDoAjuste from './SecaoDoAjuste.vue';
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

// À vista só o uso recomendado; os outros tipos abrem numa linha, já com o que está marcado.
const recomendadas = ROUTING_ORIGINS.filter(origem => origem.recommended);
const outras = ROUTING_ORIGINS.filter(origem => !origem.recommended);
const outrasAbertas = ref(false);
const outrasMarcadas = computed(
  () => outras.filter(origem => marcadas.value.includes(origem.key)).length
);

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
  <SecaoDoAjuste
    data-o-que-sai
    :titulo="t('CANAL_24H.QUEM.TITULO')"
    :apoio="t('CANAL_24H.QUEM.APOIO')"
  >
    <!-- #3831: com nada marcado, a consequência fica no alto, e não num rodapé cinza. -->
    <p
      v-if="!marcadas.length"
      data-nenhuma
      role="status"
      class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 text-n-amber-11 ring-1 ring-inset ring-n-amber-6"
    >
      <span
        class="i-lucide-circle-alert size-4 mt-0.5 shrink-0"
        aria-hidden="true"
      />
      {{ t('CANAL_24H.QUEM.NENHUM') }}
    </p>
    <div class="flex flex-col gap-2">
      <CheckCard
        v-for="origem in recomendadas"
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
    <button
      type="button"
      data-mais-tipos
      class="flex items-center self-start gap-1 px-0 text-left text-sm font-semibold min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      :aria-expanded="outrasAbertas"
      aria-controls="d24-outros-tipos"
      @click="outrasAbertas = !outrasAbertas"
    >
      {{
        t('CANAL_24H.QUEM.MAIS_TIPOS', {
          n: outras.length,
          marcados: outrasMarcadas,
        })
      }}
      <span
        class="i-lucide-chevron-down size-4 transition-transform motion-reduce:transition-none"
        :class="outrasAbertas ? 'rotate-180' : ''"
        aria-hidden="true"
      />
    </button>
    <div
      v-show="outrasAbertas"
      id="d24-outros-tipos"
      class="flex flex-col gap-2"
    >
      <CheckCard
        v-for="origem in outras"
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
    <!-- Sem nada a dizer, a linha não ocupa o espaço entre as linhas da seção. -->
    <SituacaoDoSalvar
      :class="situacao ? '' : '-mt-4'"
      :situacao="situacao"
      :pode-desfazer="Array.isArray(anterior)"
      @desfazer="voltar"
      @tentar="tentar"
    />
  </SecaoDoAjuste>
</template>
