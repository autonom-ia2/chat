<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from './AcaoDaCena.vue';
import LinkDaCena from './LinkDaCena.vue';
import OpcaoDaCena from './OpcaoDaCena.vue';
import PedirAoSuporte from './PedirAoSuporte.vue';

// O número do WhatsApp da empresa: a única coisa que falta para o código.
const props = defineProps({
  preparando: { type: Boolean, default: false },
  // O servidor recusou este número.
  recusado: { type: Boolean, default: false },
  // Já tentou de novo e o canal não foi criado.
  insistiu: { type: Boolean, default: false },
  // Já havia um número: quem tocou em Trocar sem querer volta.
  podeVoltar: { type: Boolean, default: false },
  noCelular: { type: Boolean, default: false },
});
const emit = defineEmits(['preparar', 'voltar', 'oficial']);
const telefone = defineModel({ type: String, default: '' });

const { t } = useI18n();
const daCena = chave => t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.${chave}`);
const texto = chave => daCena(`NUMERO.${chave}`);
const tentou = ref(false);

// O segundo toque de quem clicou duas vezes para chegar aqui cai nesta opção.
const DO_TOQUE_ANTERIOR = 400;
let chegou = 0;
onMounted(() => {
  chegou = Date.now();
});
const irParaOOficial = () => {
  if (Date.now() - chegou > DO_TOQUE_ANTERIOR) emit('oficial');
};

const preparar = () => {
  tentou.value = true;
  if (telefone.value && !props.preparando) emit('preparar');
};
</script>

<template>
  <div>
    <TituloDaCena>{{ texto('TITULO') }}</TituloDaCena>
    <form class="mt-6 md:mt-8 md:baixa:mt-4" @submit.prevent="preparar">
      <CampoDeTelefone
        v-model="telefone"
        grande
        :label="texto('CAMPO')"
        :rotulo-do-pais="texto('PAIS')"
        :erro="recusado || (tentou && !telefone) ? texto('CONFIRA') : ''"
      />
      <!-- O Enter do teclado também prepara. -->
      <button type="submit" class="hidden" tabindex="-1" aria-hidden="true" />
    </form>
    <AcaoDaCena>
      <Button
        lg
        class="!rounded-xl font-semibold"
        :label="texto('BOTAO')"
        :is-loading="preparando"
        @click="preparar"
      />
    </AcaoDaCena>
    <PedirAoSuporte
      v-if="insistiu"
      class="mt-3"
      motivo="NAO_CRIOU"
      :numero="telefone"
      :rotulo="texto('SUPORTE')"
    />
    <OpcaoDaCena
      baixa
      class="mt-6 max-md:baixa:mt-4"
      icone="i-lucide-badge-check"
      :titulo="daCena('OFICIAL.OPCAO')"
      :texto="daCena('OFICIAL.OPCAO_TEXTO')"
      @click="irParaOOficial"
    />
    <LinkDaCena
      v-if="podeVoltar"
      class="mt-3"
      :rotulo="daCena(noCelular ? 'VOLTAR_AO_CODIGO' : 'VOLTAR_AO_QR')"
      @click="emit('voltar')"
    />
  </div>
</template>
