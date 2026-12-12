<script setup>
// #3748 — o canal oficial com o celular conectado está em coexistência: o número também está no WhatsApp Business do
// celular da empresa, e o WhatsApp entrega a ligação que o cliente faz do celular dele só para lá (provado em 12/12;
// a que vem do WhatsApp do computador toca no painel também). O aviso diz isso sem toque nenhum, e o caminho para todas
// tocarem aqui fica com quem pode decidir, com o custo dito antes do botão.
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';

defineProps({
  podeMudar: { type: Boolean, default: false },
  // O canal, para o pedido à equipe.
  inbox: { type: Object, default: null },
});

const { t } = useI18n();
</script>

<template>
  <AvisoDaJornada
    data-ligacoes-so-no-celular
    tom="azul"
    icone="i-lucide-smartphone"
    :titulo="t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.AVISO_TITULO')"
    :texto="t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.AVISO_TEXTO')"
  >
    <p class="m-0 text-sm text-n-slate-11">
      {{
        podeMudar
          ? t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.CAMINHO')
          : t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.CAMINHO_SO_VER')
      }}
    </p>
    <template v-if="podeMudar" #rodape>
      <PedirAjudaAEquipe
        motivo="TODAS_NO_PAINEL"
        prefixo="LIGACAO_NO_PAINEL.CAIXA.AJUDA"
        :caixa="inbox"
        :rotulo="t('LIGACAO_NO_PAINEL.CAIXA.HIBRIDO.FALAR_COM_A_EQUIPE')"
        oficial
        discreto
      />
    </template>
  </AvisoDaJornada>
</template>
