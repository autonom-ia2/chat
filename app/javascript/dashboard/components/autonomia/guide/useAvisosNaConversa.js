import { watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useUISettings } from 'dashboard/composables/useUISettings';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { useAvisosDoGuia } from './useAvisosDoGuia';

// O que aparece na conversa quando o painel abre: a conversa guardada ou, com
// aviso novo, a conversa com o aviso (#4084).
export function useAvisosNaConversa({
  embutido,
  showPanel,
  isSending,
  temMensagemPorSair,
  falhouAoAbrir,
  abrirConversa,
  reabrirConversaAtual,
}) {
  const route = useRoute();
  const router = useRouter();
  const { updateUISettings } = useUISettings();

  // #935 — com aviso novo, abrir o painel traz a conversa do servidor (o aviso é
  // um turno dela) e marca os avisos como vistos. Com o painel aberto, o aviso que
  // chega pelo ActionCable entra do mesmo jeito. Pergunta em curso não é cortada,
  // nem a que ainda espera a foto subir ou não foi enviada (#4083): o aviso espera
  // a próxima abertura.
  const { quantidade: avisosNovos, marcarVistos } = useAvisosDoGuia();
  const trazerAvisos = async () => {
    if (embutido || isSending.value || temMensagemPorSair()) return;
    await abrirConversa(
      () => AutonomiaGuideAPI.conversaAtual(),
      () => {
        falhouAoAbrir.value = true;
      }
    );
    marcarVistos();
  };

  // #861 — abrir o painel reabre a conversa guardada. Aqui embaixo, e não junto
  // do `watch` da Central: precisa de tudo o que a conversa usa já definido.
  watch(
    showPanel,
    aberto => {
      if (!aberto) return;
      if (avisosNovos.value > 0 && !embutido) trazerAvisos();
      else reabrirConversaAtual();
    },
    { immediate: true }
  );

  watch(avisosNovos, novos => {
    if (novos > 0 && showPanel.value) trazerAvisos();
  });

  // #944 — o link do push e do e-mail do aviso urgente (`?guia=aviso`) abre o
  // painel, que reabre a conversa do aviso. O parâmetro sai do endereço: recarregar
  // a página não abre o Guia de novo.
  watch(
    () => route?.query?.guia,
    guia => {
      if (embutido || !guia) return;
      updateUISettings({
        is_autonomia_guide_panel_open: true,
        is_autonomia_copilot_panel_open: false,
        is_contact_sidebar_open: false,
      });
      const query = Object.fromEntries(
        Object.entries(route.query).filter(([chave]) => chave !== 'guia')
      );
      router.replace({ query });
    },
    { immediate: true }
  );
}
