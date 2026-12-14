<script setup>
// #3748 — o canal oficial com o celular conectado está em coexistência: o número também está no WhatsApp Business do
// celular da empresa, e o WhatsApp entrega a ligação que o cliente faz do celular dele só para lá (provado em 12/12;
// a que vem do WhatsApp do computador toca no painel também). A frente diz isso numa linha, sem toque nenhum; o porquê
// e o caminho para todas tocarem aqui ficam recolhidos (é o caso raro), com o custo dito antes do botão.
import { useI18n } from 'vue-i18n';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  podeMudar: { type: Boolean, default: false },
  // O canal, para o pedido à equipe.
  inbox: { type: Object, default: null },
});

const { t } = useI18n();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tx = chave => t(`LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.${chave}`);
</script>

<template>
  <div data-ligacoes-so-no-celular class="flex flex-col gap-1">
    <p class="flex items-start gap-2 m-0 text-sm text-n-slate-12">
      <span
        class="i-lucide-smartphone size-4 mt-0.5 shrink-0 text-n-slate-11"
        aria-hidden="true"
      />
      {{ tx('AVISO_TITULO') }}
    </p>
    <!-- O mesmo recolhido do "Por que isso aconteceu?" da parte (DepoisDe24Horas). -->
    <details data-por-que class="group">
      <summary
        class="flex items-center gap-1 text-sm font-semibold list-none cursor-pointer min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
      >
        {{ tx('POR_QUE') }}
        <span
          class="i-lucide-chevron-down size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none"
          aria-hidden="true"
        />
      </summary>
      <div class="flex flex-col gap-2 pt-1 pl-6 text-sm text-n-slate-11">
        <p class="m-0">{{ tx('AVISO_TEXTO') }}</p>
        <p class="m-0">
          {{ podeMudar ? tx('CAMINHO') : tx('CAMINHO_SO_VER') }}
        </p>
        <PedirAjudaAEquipe
          v-if="podeMudar"
          motivo="TODAS_NO_PAINEL"
          prefixo="LIGACAO_NO_PAINEL.CAIXA.AJUDA"
          :caixa="inbox"
          :rotulo="tx('FALAR_COM_A_EQUIPE')"
          oficial
          discreto
        />
      </div>
    </details>
  </div>
</template>
