// #3651 — a jornada de conectar o WhatsApp do celular, depois da escolha do canal: Conectar (o número e o QR Code),
// Quem atende e Pronto. A flag conectar_whatsapp_novo decide entre ela e as telas de sempre (o formulário com o trilho
// de quatro passos e a aba Conexão). Lê a conta pelo número da rota: no F5, antes de a conta chegar, dá falso.
import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export const ROTAS = {
  CONECTAR: 'settings_inboxes_conectar',
  QUEM: 'settings_inboxes_quem_atende',
  PRONTO: 'settings_inboxes_pronto',
};
const DA_JORNADA = Object.values(ROTAS);

// As telas que trazem o próprio topo (o herói com os três passos), sem o cabeçalho e o trilho antigos em volta.
export const ehRotaDaJornada = rota =>
  DA_JORNADA.includes(rota.name) ||
  (rota.name === 'settings_inboxes_page_channel' &&
    rota.params.sub_page === 'whatsapp_api');

export const useConectarWhatsappNovo = () => {
  const route = useRoute();
  const ligadaNaConta = useMapGetter('accounts/isFeatureEnabledonAccount');
  return computed(
    () =>
      !!ligadaNaConta.value(
        Number(route.params.accountId),
        FEATURE_FLAGS.CONECTAR_WHATSAPP_NOVO
      )
  );
};

// O endereço de um passo da jornada: leva o canal e a escolha da IA de uma tela para a outra. O painel não lê do canal
// se quem responde é um agente de IA, então a escolha feita no começo segue no endereço.
export const rotaDoPasso = (rota, nome, inboxId = rota.params.inbox_id) => ({
  name: nome,
  params: { accountId: rota.params.accountId, inbox_id: inboxId },
  query: rota.query.ia === '1' ? { ia: '1' } : {},
});
