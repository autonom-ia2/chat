<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Button from 'dashboard/components-next/button/Button.vue';
import { linkDoWhatsapp } from 'dashboard/routes/dashboard/settings/inbox/canal/noSeuSite/codigoDoSite';
import BalaoDaConversa from '../com-guia/BalaoDaConversa.vue';
import AcaoDaCena from '../com-guia/conectar/AcaoDaCena.vue';
import EsperaDaCena from '../com-guia/conectar/EsperaDaCena.vue';
import LinkDaCena from '../com-guia/conectar/LinkDaCena.vue';
import TituloDaCena from '../com-guia/TituloDaCena.vue';

// Falta alguém colocá-la para atender, ou conectar o WhatsApp: o pedido vai
// escrito, com o link que abre a tela certa para quem recebe.
const props = defineProps({
  semWhatsapp: { type: Boolean, default: false },
  // O primeiro nome de quem resolve; vazio: quem a convidou.
  quem: { type: String, default: '' },
  // O único canal da conta.
  caixa: { type: Number, default: null },
  eu: { type: String, required: true },
  pediu: { type: Boolean, default: false },
});
const emit = defineEmits(['pediu', 'depois']);

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.COLEGA.LIBERAR.${chave}`, dados || {});

const destino = () => {
  if (props.semWhatsapp) return accountScopedRoute('settings_inbox_new');
  if (!props.caixa) return accountScopedRoute('settings_inbox_list');
  return accountScopedRoute('settings_inbox_show', {
    inboxId: props.caixa,
    tab: isCloudFeatureEnabled(FEATURE_FLAGS.CANAL_CONECTADO_NOVO)
      ? 'quem-atende'
      : 'collaborators',
  });
};
const titulo = computed(() => {
  if (props.semWhatsapp) return texto('TITULO_SEM_WHATSAPP');
  return props.quem
    ? texto('TITULO', { quem: props.quem })
    : texto('TITULO_SEM_NOME');
});
const pedido = link => {
  const chave = props.semWhatsapp ? 'PEDIDO_SEM_WHATSAPP' : 'PEDIDO';
  return texto(props.quem ? chave : `${chave}_SEM_NOME`, {
    quem: props.quem,
    link,
  });
};
// Na tela, só o site: o endereço inteiro vai na mensagem.
const site = window.location.host;

const pedir = () => {
  const link = window.location.origin + router.resolve(destino()).href;
  window.open(linkDoWhatsapp(pedido(link)), '_blank', 'noopener');
  emit('pediu');
};
</script>

<template>
  <div>
    <TituloDaCena>{{ titulo }}</TituloDaCena>
    <div class="mt-6 flex flex-col max-md:baixa:mt-4">
      <BalaoDaConversa :quem="eu" :texto="pedido(site)" do-agente />
    </div>
    <EsperaDaCena
      v-if="pediu"
      class="mt-4"
      :texto="texto('ESPERA', { quem: quem || texto('QUEM_CONVIDOU') })"
    />
    <AcaoDaCena>
      <Button
        lg
        class="!rounded-xl font-semibold"
        icon="i-lucide-send"
        :variant="pediu ? 'outline' : 'solid'"
        :label="texto(pediu ? 'BOTAO_DE_NOVO' : 'BOTAO')"
        @click="pedir"
      />
    </AcaoDaCena>
    <LinkDaCena
      class="mt-3"
      :rotulo="texto('DEPOIS')"
      @click="emit('depois')"
    />
  </div>
</template>
