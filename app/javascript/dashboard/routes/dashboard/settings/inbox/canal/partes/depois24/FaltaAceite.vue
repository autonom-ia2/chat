<script setup>
// #3669 (tela 38) — o celular conectou, mas o aceite do risco não ficou gravado (o servidor ainda não grava o aceite junto
// com o pedido de conectar, #3690). Ninguém é respondido pelo celular até a pessoa confirmar aqui.
import { ref } from 'vue';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import AvisoDaJornada from '../../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import PecaAQuemMuda from './PecaAQuemMuda.vue';
import { useSoPodeVerOCanal } from './soPodeVerOCanal';

defineProps({
  caixa: { type: Object, default: null },
  ocupado: { type: Boolean, default: false },
  naoSalvou: { type: Boolean, default: false },
});
const emit = defineEmits(['confirmar']);
// Quem só vê (#3791) não confirma o aceite: lê a quem pedir, com o caminho para pedir, sem a caixa de marcar e sem o
// botão.
const soPodeVer = useSoPodeVerOCanal();

const aceito = ref(false);
const semMarcar = ref(false);

const confirmar = () => {
  if (!aceito.value) {
    semMarcar.value = true;
    return;
  }
  semMarcar.value = false;
  emit('confirmar');
};
</script>

<template>
  <AvisoDaJornada
    data-falta-aceite-card
    tom="ambar"
    icone="i-lucide-list-checks"
    :titulo="$t('CANAL_24H.FALTA_ACEITE.TITULO')"
    :texto="
      soPodeVer
        ? $t('CANAL_24H.SO_VER.FALTA_ACEITE_TEXTO')
        : $t('CANAL_24H.FALTA_ACEITE.TEXTO')
    "
  >
    <PecaAQuemMuda v-if="soPodeVer" chave="FALTA_ACEITE" :caixa="caixa" />
    <CheckCard
      v-else
      v-model="aceito"
      data-aceite
      :title="$t('CANAL_24H.ACEITE_TITULO')"
      :description="$t('CANAL_24H.ACEITE')"
      @update:model-value="valor => valor && (semMarcar = false)"
    />
    <p
      v-if="!soPodeVer && (semMarcar || naoSalvou)"
      role="alert"
      class="m-0 text-sm font-semibold text-n-amber-11"
    >
      {{
        semMarcar
          ? $t('CANAL_24H.FALTA_ACEITE.SEM_MARCAR')
          : $t('CANAL_24H.FALTA_ACEITE.NAO_SALVOU')
      }}
    </p>
    <template v-if="!soPodeVer" #acoes>
      <BotaoDaJornada
        data-comecar
        icone="i-lucide-play"
        :rotulo="$t('CANAL_24H.FALTA_ACEITE.BOTAO')"
        :carregando="ocupado"
        @click="confirmar"
      />
    </template>
  </AvisoDaJornada>
</template>
