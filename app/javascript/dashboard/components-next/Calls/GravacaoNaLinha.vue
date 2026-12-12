<script setup>
// O que a página Ligações mostra embaixo de uma ligação gravada do WhatsApp (#3508): o
// resumo em uma linha com o caminho para a conversa (onde está o texto de tudo o que foi
// dito), ou o que está acontecendo com a gravação. Os problemas da chave da OpenAI não
// aparecem aqui: a faixa do topo da página cuida deles, uma vez só.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { VOICE_CALL_DIRECTION } from 'dashboard/components-next/message/constants';
import {
  gravacaoDaLigacao,
  linhaDaGravacao,
} from 'dashboard/components-next/conversa-canal/ligacao/ligacao';
import { useResumoPedido } from 'dashboard/components-next/conversa-canal/ligacao/useResumoPedido';

const props = defineProps({
  call: { type: Object, required: true },
});

const { t } = useI18n();
const route = useRoute();
const globalConfig = useMapGetter('globalConfig/get');

const {
  pedido,
  pedindo,
  pedidoFalhou,
  pedir: tentarDeNovo,
} = useResumoPedido(
  () => props.call.id,
  computed(() => gravacaoDaLigacao(props.call))
);

const linha = computed(() => {
  const atual = linhaDaGravacao(props.call);
  if (pedido.value && atual) return { tipo: 'fazendo' };
  return atual;
});

const marca = computed(() => globalConfig.value?.installationName || '');

const TEXTOS_SEM_AUDIO = {
  a_caminho: 'LIGACAO_NO_PAINEL.GRAVACAO.A_CAMINHO_CURTO',
  atrasada: 'LIGACAO_NO_PAINEL.GRAVACAO.ATRASADA_CURTO',
  nao_gravada: 'LIGACAO_NO_PAINEL.GRAVACAO.NAO_GRAVADA_CURTO',
};

const textoSemAudio = computed(() => {
  const chave = TEXTOS_SEM_AUDIO[linha.value?.tipo];
  if (!chave) return '';
  const avisada =
    linha.value.avisada && marca.value && chave !== TEXTOS_SEM_AUDIO.a_caminho;
  return t(avisada ? `${chave}_AVISADA` : chave, { marca: marca.value });
});

// #3606: a ligação da agente de IA sem a gravação guardada.
const TEXTO_DA_IA = computed(() => ({
  ia_ao_vivo: t('LIGACAO_NO_PAINEL.PAGINA.IA_NA_LIGACAO_AGORA', {
    nome: linha.value?.nome || '',
  }),
  ia_fazendo: t('LIGACAO_NO_PAINEL.PAGINA.RESUMO_EM_INSTANTES'),
  ia_na_conversa: t('LIGACAO_NO_PAINEL.PAGINA.DITO_NA_CONVERSA'),
}));
const ICONE_DA_IA = {
  ia_ao_vivo: 'i-lucide-phone-call',
  ia_fazendo: 'i-lucide-sparkles',
  ia_na_conversa: 'i-lucide-message-circle',
};

const naConversa = computed(() => ({
  name: 'inbox_conversation',
  params: {
    accountId: route.params.accountId,
    conversation_id: props.call.conversation?.displayId,
  },
  query: props.call.messageId ? { messageId: props.call.messageId } : {},
}));
// #3748 (B2): na ligação feita pela empresa, o resumo diz o motivo de ter ligado, não um pedido do cliente.
const rotuloDoResumo = computed(() =>
  props.call.direction === VOICE_CALL_DIRECTION.OUTBOUND
    ? t('LIGACAO_NO_PAINEL.GRAVACAO.MOTIVO')
    : t('LIGACAO_NO_PAINEL.GRAVACAO.QUIS')
);
</script>

<template>
  <!-- Raiz sempre presente (vue/no-root-v-if): o que some é o conteúdo. -->
  <div class="contents">
    <div
      v-if="linha"
      class="flex items-start gap-2 pb-3 -mt-1.5 lg:ps-[34px] text-body-main"
      data-gravacao-na-linha
    >
      <template v-if="textoSemAudio">
        <Icon
          :icon="
            linha.tipo === 'nao_gravada'
              ? 'i-lucide-file-x-2'
              : 'i-lucide-audio-lines'
          "
          class="size-4 mt-0.5 shrink-0 text-n-slate-10"
        />
        <span class="text-n-slate-11" role="status">{{ textoSemAudio }}</span>
      </template>

      <template v-else-if="linha.tipo === 'pronto'">
        <Icon
          icon="i-lucide-sparkles"
          class="size-4 mt-0.5 shrink-0 text-n-teal-11"
        />
        <span
          class="min-w-0 flex-1 max-w-prose text-n-slate-12"
          data-resumo-na-linha
        >
          <b class="font-medium">{{ rotuloDoResumo }}</b>
          {{ linha.quis }}
          <template v-if="linha.combinado">
            <span aria-hidden="true" class="before:content-['·']" />
            <b class="font-medium">{{
              t('LIGACAO_NO_PAINEL.GRAVACAO.COMBINADO')
            }}</b>
            {{ linha.combinado }}
          </template>
          <RouterLink
            :to="naConversa"
            class="inline-flex items-center min-h-11 -my-3 ms-1 font-medium text-n-blue-11"
            data-ver-na-conversa
          >
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.VER_NA_CONVERSA') }}
          </RouterLink>
        </span>
      </template>

      <!-- #3606: a ligação da agente de IA sem a gravação guardada: o resumo em instantes, ou o caminho para a conversa. -->
      <template v-else-if="linha.tipo.startsWith('ia_')">
        <Icon
          :icon="ICONE_DA_IA[linha.tipo]"
          class="size-4 mt-0.5 shrink-0 text-n-teal-11"
        />
        <span
          class="min-w-0 flex-1 max-w-prose text-n-slate-11"
          role="status"
          data-ligacao-da-ia-na-linha
        >
          {{ TEXTO_DA_IA[linha.tipo] }}
          <RouterLink
            :to="naConversa"
            class="inline-flex items-center min-h-11 -my-3 ms-1 font-medium text-n-blue-11"
          >
            {{
              linha.tipo === 'ia_ao_vivo'
                ? t('LIGACAO_NO_PAINEL.CARTAO.ACOMPANHAR_NA_CONVERSA')
                : t('LIGACAO_NO_PAINEL.GRAVACAO.VER_NA_CONVERSA')
            }}
          </RouterLink>
        </span>
      </template>

      <template v-else>
        <Icon
          icon="i-lucide-sparkles"
          class="size-4 mt-0.5 shrink-0 text-n-teal-11"
        />
        <span class="min-w-0 flex-1 text-n-slate-11" role="status">
          <template v-if="linha.tipo === 'fazendo'">
            {{ t('LIGACAO_NO_PAINEL.GRAVACAO.FAZENDO') }}
          </template>
          <template v-else>
            <template v-if="pedidoFalhou">
              {{ t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_FALHOU') }}
            </template>
            <template v-else-if="linha.tipo === 'sem_resumo'">
              {{ t('LIGACAO_NO_PAINEL.GRAVACAO.SEM_RESUMO_CURTO') }}
            </template>
            <template v-else>
              {{ t('LIGACAO_NO_PAINEL.GRAVACAO.NAO_DEU') }}
            </template>
            <button
              type="button"
              class="inline-flex items-center min-h-11 -my-3 ms-1 px-0 bg-transparent font-medium text-n-blue-11"
              :disabled="pedindo"
              data-tentar-de-novo
              @click="tentarDeNovo"
            >
              {{
                linha.tipo === 'sem_resumo'
                  ? t('LIGACAO_NO_PAINEL.GRAVACAO.RESUMIR')
                  : t('LIGACAO_NO_PAINEL.GRAVACAO.TENTAR_DE_NOVO')
              }}
            </button>
          </template>
        </span>
      </template>
    </div>
  </div>
</template>
